"""ESP32 pump mutations must be POST-only and token-authenticated.

Locks in the hardened firmware contract: without AGRIMIND_ESP32_TOKEN the
bridge refuses to actuate (fail-closed), and with it every mutation carries
X-Node-Token. No request may ever use GET for a relay change.
"""
from __future__ import annotations

import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import esp32_bridge
from esp32_bridge import LaptopESP32Bridge


class _Response:
    def __init__(self, payload, status=200):
        self._payload = json.dumps(payload).encode("utf-8")
        self.status = status

    def read(self, _limit=-1):
        return self._payload

    def __enter__(self):
        return self

    def __exit__(self, *_exc):
        return False


class RecordingOpener:
    def __init__(self, payload=None):
        self.payload = payload if payload is not None else {"pump": "on", "state": True}
        self.calls: list[tuple[str, str, dict]] = []

    def open(self, request, timeout=None):
        self.calls.append((request.get_method(), request.full_url, dict(request.headers)))
        return _Response(self.payload)


def _bridge(tmp: str) -> LaptopESP32Bridge:
    with patch.dict(os.environ, {"AGRIMIND_ESP32_URL": "http://node.local"}, clear=False):
        return LaptopESP32Bridge(config_path=Path(tmp) / "esp32.json", start_thread=False)


class TokenGateTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

    def test_missing_token_refuses_actuation_without_any_network_call(self):
        bridge = _bridge(self.tmp.name)
        opener = RecordingOpener()
        env = {k: v for k, v in os.environ.items() if k != "AGRIMIND_ESP32_TOKEN"}
        with patch.dict(os.environ, env, clear=True), patch.object(esp32_bridge, "_DIRECT_OPENER", opener):
            accepted, _state, reason = bridge.send_pump_action("start")
        self.assertFalse(accepted)
        self.assertEqual(reason, "esp32_token_not_configured")
        self.assertEqual(opener.calls, [])

    def test_mutation_is_post_with_node_token(self):
        bridge = _bridge(self.tmp.name)
        opener = RecordingOpener(payload={"pump": "on", "state": True})
        with patch.dict(os.environ, {"AGRIMIND_ESP32_TOKEN": "node-secret"}, clear=False), \
                patch.object(esp32_bridge, "_DIRECT_OPENER", opener):
            accepted, state, reason = bridge.send_pump_action("start")
        self.assertTrue(accepted)
        self.assertEqual(state, "on")
        self.assertEqual(reason, "pump_started")
        self.assertEqual(len(opener.calls), 1)
        method, url, headers = opener.calls[0]
        self.assertEqual(method, "POST")
        self.assertEqual(url, "http://node.local/pump/on")
        # urllib capitalizes header names; compare case-insensitively.
        normalized = {k.lower(): v for k, v in headers.items()}
        self.assertEqual(normalized.get("x-node-token"), "node-secret")

    def test_stop_is_also_post_and_authenticated(self):
        bridge = _bridge(self.tmp.name)
        opener = RecordingOpener(payload={"pump": "off", "state": False})
        with patch.dict(os.environ, {"AGRIMIND_ESP32_TOKEN": "node-secret"}, clear=False), \
                patch.object(esp32_bridge, "_DIRECT_OPENER", opener):
            accepted, state, reason = bridge.send_pump_action("stop")
        self.assertTrue(accepted)
        self.assertEqual(state, "off")
        self.assertEqual(reason, "pump_stopped")
        method, url, headers = opener.calls[0]
        self.assertEqual(method, "POST")
        self.assertEqual(url, "http://node.local/pump/off")
        self.assertEqual({k.lower(): v for k, v in headers.items()}.get("x-node-token"), "node-secret")

    def test_toggle_fallback_never_uses_get(self):
        bridge = _bridge(self.tmp.name)

        class ToggleOpener(RecordingOpener):
            def open(self, request, timeout=None):
                self.calls.append((request.get_method(), request.full_url, dict(request.headers)))
                if request.full_url.endswith("/status"):
                    return _Response({"state": False})
                if request.full_url.endswith("/toggle"):
                    return _Response({"state": True})
                raise OSError("primary endpoint unavailable")

        opener = ToggleOpener()
        with patch.dict(os.environ, {"AGRIMIND_ESP32_TOKEN": "node-secret"}, clear=False), \
                patch.object(esp32_bridge, "_DIRECT_OPENER", opener):
            accepted, state, _reason = bridge.send_pump_action("start")
        self.assertTrue(accepted)
        self.assertEqual(state, "on")
        toggle_calls = [c for c in opener.calls if c[1].endswith("/toggle")]
        self.assertEqual(len(toggle_calls), 1)
        method, _url, headers = toggle_calls[0]
        self.assertEqual(method, "POST")
        self.assertEqual({k.lower(): v for k, v in headers.items()}.get("x-node-token"), "node-secret")
        self.assertTrue(all(m == "GET" for m, u, _h in opener.calls if u.endswith("/status")))


if __name__ == "__main__":
    unittest.main()
