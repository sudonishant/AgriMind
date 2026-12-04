"""Regression tests for the Pi backend's authentication and fail-closed contract.

These lock in the fixes for issues that were previously exploitable:
* a hardcoded secondary ("legacy") token accepted on every deployment,
* the same token embedded in the unauthenticated /ai HTML page,
* status reporting a verified pump/interlock with no hardware present,
* pump commands blocking on hardcoded developer LAN addresses.
"""
from __future__ import annotations

import http.client
import json
import os
import threading
import unittest
from unittest.mock import patch

from agrimind_pi import ESP32FieldNode, build_server, normalize_esp32_url

LEGACY_BACKDOOR_TOKEN = "3RhmDj7pMAdSRyeFiwquF6EfFp1-h-8wf0pa49LOr-XyED0nzHPCuukSRck7nTOA"


class _FakeResponse:
    def __init__(self, payload):
        self._payload = json.dumps(payload).encode("utf-8")

    def read(self, _limit=-1):
        return self._payload

    def __enter__(self):
        return self

    def __exit__(self, *_exc):
        return False


class FakeOpener:
    """Records requests so tests can assert method, path, and auth headers."""

    def __init__(self, payload=None, error=None):
        self.payload = payload if payload is not None else {"pump": "off", "soil_raw": 2000, "soil_percent": 60}
        self.error = error
        self.calls: list[tuple[str, str, dict]] = []

    def open(self, request, timeout=None):
        self.calls.append((request.get_method(), request.full_url, dict(request.headers)))
        if self.error is not None:
            raise self.error
        return _FakeResponse(self.payload)


class AuthenticationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = build_server(
            "127.0.0.1", 0, token="owner-token", device_id="pi-sec",
            enable_watch_loops=False,
        )
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.port = cls.server.server_address[1]

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join(timeout=2)

    def _get(self, path, token=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        try:
            headers = {"Authorization": f"Bearer {token}"} if token else {}
            conn.request("GET", path, headers=headers)
            resp = conn.getresponse()
            return resp.status, resp.read()
        finally:
            conn.close()

    def test_legacy_backdoor_token_is_rejected(self):
        status, _ = self._get("/api/status", token=LEGACY_BACKDOOR_TOKEN)
        self.assertEqual(status, 401)

    def test_owner_token_still_works(self):
        status, raw = self._get("/api/status", token="owner-token")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(raw)["service"], "agrimind-pi")

    def test_scanner_page_is_served_without_any_credential(self):
        status, raw = self._get("/ai")
        self.assertEqual(status, 200)
        html = raw.decode("utf-8")
        self.assertNotIn(LEGACY_BACKDOOR_TOKEN, html)
        self.assertNotIn("owner-token", html)
        # The operator supplies their own token, stored only in their browser.
        self.assertIn("localStorage", html)
        self.assertIn("tokenInput", html)


class FailClosedStatusTests(unittest.TestCase):
    def test_unconfigured_node_reports_unknown_pump_and_latched_safety(self):
        node = ESP32FieldNode(base_url="", start_watchdog=False)
        self.assertFalse(node.configured)
        state, known = node.get_pump_info()
        self.assertEqual(state, "off")
        self.assertFalse(known)
        accepted, _state, reason = node.send_pump_action("start")
        self.assertFalse(accepted)
        self.assertEqual(reason, "hardware_not_configured")

    def test_only_the_configured_origin_is_contacted(self):
        opener = FakeOpener(payload={"pump": "on", "soil_raw": 1800, "soil_percent": 70})
        node = ESP32FieldNode(base_url="http://agrimind.local", opener=opener, start_watchdog=False)
        node.poll_once()
        self.assertEqual(len(opener.calls), 1)
        method, url, _headers = opener.calls[0]
        self.assertEqual(method, "GET")
        self.assertEqual(url, "http://agrimind.local/status")
        reading = node.get_soil_reading()
        self.assertEqual(reading["state"], "fresh")
        self.assertEqual(reading["estimated_percent"], 70)
        self.assertEqual(node.get_pump_info(), ("on", True))

    def test_unreachable_node_clears_verification_instead_of_guessing(self):
        opener = FakeOpener(error=OSError("unreachable"))
        node = ESP32FieldNode(base_url="http://agrimind.local", opener=opener, start_watchdog=False)
        node.poll_once()
        self.assertEqual(node.get_soil_reading()["state"], "unavailable")
        self.assertFalse(node.get_pump_info()[1])


class NodeTokenGateTests(unittest.TestCase):
    def test_configured_node_without_token_refuses_actuation(self):
        opener = FakeOpener()
        node = ESP32FieldNode(base_url="http://node.local", opener=opener, start_watchdog=False)
        env = {k: v for k, v in os.environ.items() if k != "AGRIMIND_ESP32_TOKEN"}
        with patch.dict(os.environ, env, clear=True):
            accepted, _state, reason = node.send_pump_action("start")
        self.assertFalse(accepted)
        self.assertEqual(reason, "esp32_token_not_configured")
        self.assertEqual(opener.calls, [])

    def test_mutation_is_post_with_node_token_and_read_back(self):
        opener = FakeOpener(payload={"pump": "on", "soil_raw": 1800, "soil_percent": 70})
        node = ESP32FieldNode(base_url="http://node.local", opener=opener, start_watchdog=False)
        with patch.dict(os.environ, {"AGRIMIND_ESP32_TOKEN": "node-secret"}):
            accepted, state, reason = node.send_pump_action("start")
        self.assertTrue(accepted)
        self.assertEqual(state, "on")
        self.assertEqual(reason, "pump_started")
        method, url, headers = opener.calls[0]
        self.assertEqual(method, "POST")
        self.assertEqual(url, "http://node.local/pump/on")
        self.assertEqual({k.lower(): v for k, v in headers.items()}.get("x-node-token"), "node-secret")
        self.assertEqual(node.get_pump_info(), ("on", True))

    def test_read_back_mismatch_is_not_acknowledged(self):
        # Firmware reports the relay still OFF after a start request.
        opener = FakeOpener(payload={"pump": "off"})
        node = ESP32FieldNode(base_url="http://node.local", opener=opener, start_watchdog=False)
        with patch.dict(os.environ, {"AGRIMIND_ESP32_TOKEN": "node-secret"}):
            accepted, state, reason = node.send_pump_action("start")
        self.assertFalse(accepted)
        self.assertEqual(state, "off")
        self.assertEqual(reason, "pump_state_mismatch")


class UrlNormalizationTests(unittest.TestCase):
    def test_accepts_host_and_full_url(self):
        self.assertEqual(normalize_esp32_url("agrimind.local"), "http://agrimind.local")
        self.assertEqual(normalize_esp32_url("http://192.168.1.50:80/"), "http://192.168.1.50:80")
        self.assertEqual(normalize_esp32_url("https://node.example.com"), "https://node.example.com")

    def test_rejects_empty_credentials_and_non_http_schemes(self):
        for value in ("", "   ", "ftp://node", "http://user:pass@node", "http://node?x=1"):
            self.assertEqual(normalize_esp32_url(value), "")


if __name__ == "__main__":
    unittest.main()
