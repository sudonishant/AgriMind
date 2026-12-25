"""Unit and integration tests for AgriMind Laptop Edge Hub."""
from __future__ import annotations

import base64
import http.client
import json
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

HUB_DIR = Path(__file__).resolve().parent
if str(HUB_DIR) not in sys.path:
    sys.path.insert(0, str(HUB_DIR))

from esp32_bridge import LaptopESP32Bridge  # noqa: E402
from laptop_audio import LAPTOP_SPEAKER_MAC, LaptopAudioManager  # noqa: E402
from laptop_server import build_laptop_server  # noqa: E402
from openrouter_ai import OpenRouterPool  # noqa: E402
from whatsapp_bot import WhatsAppController  # noqa: E402

try:  # Optional vision stack: skip rather than error when it is not installed.
    import cv2  # noqa: F401
    import numpy  # noqa: F401
    HAS_VISION = True
except Exception:  # pragma: no cover
    HAS_VISION = False

requires_vision = unittest.skipUnless(
    HAS_VISION, "OpenCV/NumPy not installed (pip install -r laptop_hub/requirements.txt)"
)


class FakeAudioManager(LaptopAudioManager):
    """Test double simulating PipeWire speaker without spawning real audio."""

    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        self.played: list[tuple[str, str]] = []
        self.talk_chunks: list[bytes] = []
        self.stopped = 0

    def _pipewire_sink_name(self):
        return "Laptop Test Speaker"

    def controller_status(self):
        return {"address": LAPTOP_SPEAKER_MAC, "powered": True, "mode": "test"}

    def paired_devices(self):
        return [
            {
                "mac": LAPTOP_SPEAKER_MAC,
                "name": "Laptop Test Speaker",
                "paired": True,
                "connected": True,
                "audio_sink": True,
            }
        ]

    def stop_playback(self):
        self.stopped += 1

    def play_test(self, address, sound_id, voice_id=None, blocking=False):
        self.played.append((address, sound_id))
        return {"ok": True, "mac": address, "sound_id": sound_id}

    def play_talk_bytes(self, audio_bytes, content_type="audio/wav", address=None):
        self.talk_chunks.append(bytes(audio_bytes))
        return {"ok": True, "mac": LAPTOP_SPEAKER_MAC, "bytes": len(audio_bytes)}


class FakeESP32Bridge(LaptopESP32Bridge):
    """Test double simulating live ESP32 responses without network I/O."""

    def __init__(self, tmpdir: Path):
        super().__init__(config_path=tmpdir / "esp32.json", start_thread=False)
        self.pump_calls: list[str] = []

    def send_pump_action(self, command: str):
        self.pump_calls.append(command)
        state = "on" if command == "start" else "off"
        self.set_pump_state(state, True)
        return True, state, f"pump_{'started' if state == 'on' else 'stopped'}"


class LaptopHubTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmpdir = tempfile.TemporaryDirectory()
        tmp = Path(cls.tmpdir.name)
        cls.fake_jpeg = b"\xff\xd8\xff\xe0test-laptop-frame\xff\xd9"
        cls.audio = FakeAudioManager()
        cls.esp32 = FakeESP32Bridge(tmp)
        cls.whatsapp = WhatsAppController(config_path=tmp / "wa.json")
        cls.server = build_laptop_server(
            "127.0.0.1",
            0,
            token="secret-unit-token",
            device_id="laptop-unit-01",
            frame_reader=lambda: cls.fake_jpeg,
            audio_manager=cls.audio,
            esp32_bridge=cls.esp32,
            whatsapp=cls.whatsapp,
            enable_camera=False,
            enable_watch_loops=False,
            history_dir=tmp / "history",
            tunnel_url_getter=lambda: "https://demo-unit.trycloudflare.com",
        )
        cls.server.RequestHandlerClass.state.openrouter = OpenRouterPool(secrets_file=tmp / "ai_secrets.json")
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.port = cls.server.server_address[1]

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join(timeout=2)
        cls.tmpdir.cleanup()

    def request(self, method: str, path: str, body=None, token="secret-unit-token"):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        headers = {"Authorization": f"Bearer {token}"} if token is not None else {}
        raw_body = None
        if body is not None:
            raw_body = json.dumps(body).encode("utf-8")
            headers["Content-Type"] = "application/json"
            headers["Content-Length"] = str(len(raw_body))
        try:
            conn.request(method, path, raw_body, headers)
            resp = conn.getresponse()
            raw = resp.read()
            return resp.status, dict(resp.getheaders()), raw
        finally:
            conn.close()

    def test_auth_enforced_and_no_backdoor_token(self):
        status, _, raw = self.request("GET", "/api/status", token=None)
        self.assertEqual(status, 401)
        legacy_tok = "3RhmDj7pMAdSRyeFiwquF6EfFp1-h-8wf0pa49LOr-XyED0nzHPCuukSRck7nTOA"
        status_legacy, _, _ = self.request("GET", "/api/status", token=legacy_tok)
        self.assertEqual(status_legacy, 401)

    def test_dashboard_and_logo_served_without_leaking_token(self):
        status, _, raw = self.request("GET", "/", token=None)
        self.assertEqual(status, 200)
        html = raw.decode("utf-8")
        self.assertIn("AgriMind AI", html)
        self.assertIn("Prem Soumya", html)
        self.assertIn("Akhilesh Kumar", html)
        self.assertIn("Lav Kumar", html)
        self.assertIn("Rishav Rajnish", html)
        self.assertNotIn("ST7735", html)
        self.assertNotIn("Raspberry Pi", html)
        self.assertIn("https://demo-unit.trycloudflare.com", html)
        self.assertNotIn("secret-unit-token", html)

        status_ai, _, raw_ai = self.request("GET", "/ai", token=None)
        self.assertEqual(status_ai, 200)
        self.assertNotIn("secret-unit-token", raw_ai.decode("utf-8"))

        status_logo, headers_logo, raw_logo = self.request("GET", "/assets/agrimind_logo.png", token=None)
        self.assertEqual(status_logo, 200)
        self.assertTrue(raw_logo.startswith(b"\x89PNG"))
        self.assertEqual(headers_logo.get("Content-Type"), "image/png")

    def test_status_contract_fail_closed_when_esp32_offline(self):
        status, _, raw = self.request("GET", "/api/status")
        self.assertEqual(status, 200)
        data = json.loads(raw)
        self.assertEqual(data["service"], "agrimind-pi")
        self.assertEqual(data["contract_version"], 1)
        self.assertEqual(data["device_id"], "laptop-unit-01")
        self.assertEqual(data["sensors"]["esp32_soil_moisture"]["state"], "unavailable")

    def test_camera_frame_and_bluetooth_routes(self):
        status, headers, raw = self.request("GET", "/api/camera/frame")
        self.assertEqual(status, 200)
        self.assertEqual(headers.get("Content-Type"), "image/jpeg")
        self.assertEqual(raw, self.fake_jpeg)

        status_bt, _, raw_bt = self.request("GET", "/api/bluetooth/status")
        self.assertEqual(status_bt, 200)
        bt = json.loads(raw_bt)
        self.assertTrue(bt["audio"]["playback_available"])
        self.assertEqual(bt["paired_devices"][0]["mac"], LAPTOP_SPEAKER_MAC)

        status_play, _, raw_play = self.request(
            "POST", "/api/bluetooth/test-play", body={"sound_id": "voice_tiger_roar"}
        )
        self.assertEqual(status_play, 200)
        self.assertTrue(json.loads(raw_play)["ok"])
        self.assertEqual(self.audio.played[-1], (LAPTOP_SPEAKER_MAC, "voice_tiger_roar"))

        status_stop, _, _ = self.request("POST", "/api/bluetooth/stop", body={})
        self.assertEqual(status_stop, 200)
        self.assertGreaterEqual(self.audio.stopped, 1)

    def test_pump_command_and_esp32_config(self):
        status_cfg, _, raw_cfg = self.request(
            "POST", "/api/esp32/config", body={"esp32_url": "10.58.106.50"}
        )
        self.assertEqual(status_cfg, 200)
        self.assertEqual(json.loads(raw_cfg)["esp32_url"], "http://10.58.106.50")

        status_pump, _, raw_pump = self.request(
            "POST", "/api/pump/command", body={"command": "start", "request_id": "req-1"}
        )
        self.assertEqual(status_pump, 200)
        body = json.loads(raw_pump)
        self.assertTrue(body["accepted"])
        self.assertEqual(body["state"], "on")

    @requires_vision
    def test_offline_yolox_detection_endpoint_without_gemini_key(self):
        import cv2
        import numpy as np

        blank = np.zeros((240, 320, 3), dtype=np.uint8)
        ok, enc = cv2.imencode(".jpg", blank)
        self.assertTrue(ok)
        b64 = base64.b64encode(bytes(enc)).decode("ascii")
        with patch.dict("os.environ", {"GEMINI_API_KEY": "", "OPENROUTER_API_KEYS": "", "OPENROUTER_API_KEY": ""}, clear=False):
            status, _, raw = self.request(
                "POST", "/api/ai/detect-frame", body={"image_base64": b64, "auto_deter": False}
            )
        self.assertEqual(status, 200)
        data = json.loads(raw)
        self.assertTrue(data["ok"])
        self.assertEqual(data["mode"], "local_yolox_leaf_cv")
        self.assertFalse(data["has_threat"])
        self.assertIn("leaf_analysis", data)
        self.assertIn("siren_gate", data)

    def test_esp32_payload_parsing_variants(self):
        soil, pump = LaptopESP32Bridge.parse_esp32_status({"state": True})
        self.assertEqual(pump, "on")
        self.assertEqual(soil["state"], "unavailable")

        soil2, pump2 = LaptopESP32Bridge.parse_esp32_status(
            {"soil_raw": 1800, "soil_percent": 75, "pump": "off"}
        )
        self.assertEqual(pump2, "off")
        self.assertEqual(soil2["state"], "fresh")
        self.assertEqual(soil2["estimated_percent"], 75)

    def test_sound_pack_resolution(self):
        mgr = LaptopAudioManager()
        resolved = mgr._resolve_pack_file("voice_tiger_roar")
        self.assertIsNotNone(resolved)
        self.assertTrue(resolved.is_file())

    def test_cors_and_annotated_camera_route(self):
        status_opt, headers_opt, _ = self.request("OPTIONS", "/api/status", token=None)
        self.assertEqual(status_opt, 204)
        self.assertIsNone(headers_opt.get("Access-Control-Allow-Origin"))
        self.assertIn("Authorization", headers_opt.get("Access-Control-Allow-Headers", ""))

        import os
        with patch.dict(os.environ, {"AGRIMIND_CORS_ORIGIN": "https://agrimind.neeshant.in"}):
            st_cors, hdr_cors, _ = self.request("OPTIONS", "/api/status", token=None)
            self.assertEqual(st_cors, 204)
            self.assertEqual(hdr_cors.get("Access-Control-Allow-Origin"), "https://agrimind.neeshant.in")

        status_ann, headers_ann, raw_ann = self.request("GET", "/api/camera/annotated-frame")
        self.assertEqual(status_ann, 200)
        self.assertEqual(headers_ann.get("Content-Type"), "image/jpeg")
        self.assertEqual(raw_ann, self.fake_jpeg)

    def test_whatsapp_commands_and_webhooks(self):
        # 1. Direct authenticated command execution
        st, _, raw = self.request("POST", "/api/whatsapp/command", body={"text": "status"})
        self.assertEqual(st, 200)
        data = json.loads(raw)
        self.assertEqual(data["action"], "status")
        self.assertIn("AgriMind Live Farm Report", data["reply"])

        st_on, _, raw_on = self.request("POST", "/api/whatsapp/command", body={"text": "motor chalu karo"})
        self.assertEqual(st_on, 200)
        self.assertIn("Pump STARTED", json.loads(raw_on)["reply"])

        # 2. Config update + persistence
        st_cfg, _, raw_cfg = self.request(
            "POST",
            "/api/whatsapp/config",
            body={"owner_phone": "+919800000001", "auto_alert_enabled": True},
        )
        self.assertEqual(st_cfg, 200)
        self.assertTrue(json.loads(raw_cfg)["auto_alert_enabled"])

        # 3. Twilio webhook form post -> TwiML XML, only when correctly signed.
        import base64
        import hashlib
        import hmac as hmac_mod
        import http.client
        import os
        import urllib.parse

        params = {"From": "whatsapp:+919800000001", "Body": "pump off"}
        form = urllib.parse.urlencode(params).encode("utf-8")
        path = "/api/whatsapp/webhook"
        signed_url = f"http://127.0.0.1:{self.port}{path}"
        auth_token = "twilio-test-auth-token"

        def twilio_signature(url):
            payload = url + "".join(f"{k}{params[k]}" for k in sorted(params))
            digest = hmac_mod.new(auth_token.encode(), payload.encode(), hashlib.sha1).digest()
            return base64.b64encode(digest).decode()

        def post_form(headers):
            conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
            try:
                conn.request("POST", path, form, headers)
                resp = conn.getresponse()
                return resp.status, resp.read().decode("utf-8")
            finally:
                conn.close()

        base_headers = {
            "Content-Type": "application/x-www-form-urlencoded",
            "Content-Length": str(len(form)),
        }
        allow_env = {
            "WHATSAPP_TWILIO_AUTH_TOKEN": auth_token,
            "WHATSAPP_ALLOWED_PHONES": "+919800000001",
        }

        # Unconfigured webhook must fail closed, not execute the command.
        with patch.dict(os.environ, {"WHATSAPP_TWILIO_AUTH_TOKEN": ""}, clear=False):
            status_none, body_none = post_form(base_headers)
            self.assertEqual(status_none, 503)
            self.assertIn("twilio_webhook_not_configured", body_none)

        # Configured but unsigned/forged requests are rejected.
        with patch.dict(os.environ, allow_env, clear=False):
            status_unsigned, body_unsigned = post_form(base_headers)
            self.assertEqual(status_unsigned, 401)
            self.assertIn("invalid_twilio_signature", body_unsigned)

            signed_headers = dict(base_headers, **{"X-Twilio-Signature": twilio_signature(signed_url)})
            status_ok, xml_body = post_form(signed_headers)
            self.assertEqual(status_ok, 200)
            self.assertIn("<Message>", xml_body)
            self.assertIn("Pump STOPPED", xml_body)

            # A sender outside the allowlist is refused even with a valid signature.
            stranger = {"From": "whatsapp:+919000000009", "Body": "pump on"}
            payload = signed_url + "".join(f"{k}{stranger[k]}" for k in sorted(stranger))
            stranger_sig = base64.b64encode(
                hmac_mod.new(auth_token.encode(), payload.encode(), hashlib.sha1).digest()
            ).decode()
            stranger_form = urllib.parse.urlencode(stranger).encode("utf-8")
            conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
            try:
                conn.request("POST", path, stranger_form, {
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Content-Length": str(len(stranger_form)),
                    "X-Twilio-Signature": stranger_sig,
                })
                resp = conn.getresponse()
                self.assertEqual(resp.status, 403)
                resp.read()
            finally:
                conn.close()

        # 4. Meta webhook challenge
        with patch.dict("os.environ", {"WHATSAPP_VERIFY_TOKEN": "verify-123"}, clear=False):
            st_ch, _, raw_ch = self.request(
                "GET",
                "/api/whatsapp/webhook?hub.mode=subscribe&hub.verify_token=verify-123&hub.challenge=998877",
                token=None,
            )
            self.assertEqual(st_ch, 200)
            self.assertEqual(raw_ch.decode("utf-8"), "998877")

    @requires_vision
    def test_siren_70_to_80_gate_and_leaf_health(self):
        import numpy as np
        from vision_engine import ThreatConfirmationGate, analyze_leaf_health

        gate = ThreatConfirmationGate(min_confidence=0.72, instant_confidence=0.80, confirm_hits=2)
        # 55% should not trigger siren
        r1 = gate.evaluate([{"label": "cow", "kind": "animal", "is_threat": True, "confidence": 0.55}], now=10.0)
        self.assertFalse(r1["confirmed_siren"])
        self.assertEqual(r1["status"], "below_siren_threshold")

        # 74% hit #1 -> confirming; hit #2 -> confirmed_siren
        r2 = gate.evaluate([{"label": "cow", "kind": "animal", "is_threat": True, "confidence": 0.74}], now=11.0)
        self.assertFalse(r2["confirmed_siren"])
        self.assertEqual(r2["status"], "confirming")
        r3 = gate.evaluate([{"label": "cow", "kind": "animal", "is_threat": True, "confidence": 0.74}], now=12.0)
        self.assertTrue(r3["confirmed_siren"])

        # 82% -> immediate confirmed_siren
        r4 = gate.evaluate([{"label": "person", "kind": "human", "is_threat": True, "confidence": 0.82}], now=15.0)
        self.assertTrue(r4["confirmed_siren"])

        # Pure vibrant green leaf image in BGR -> healthy
        green_bgr = np.zeros((180, 240, 3), dtype=np.uint8)
        green_bgr[:, :] = (40, 175, 40)
        res_healthy = analyze_leaf_health(green_bgr)
        self.assertTrue(res_healthy["leaf_detected"])
        self.assertGreaterEqual(res_healthy["health_score"], 85)
        self.assertEqual(res_healthy["status"], "healthy")

    def test_openrouter_key_failover_and_ai_config_endpoints(self):
        from openrouter_ai import OpenRouterPool

        with tempfile.TemporaryDirectory() as tmp:
            pool = OpenRouterPool(secrets_file=Path(tmp) / "secrets.json")
            calls: list[tuple[str, str]] = []

            def fake_post(api_key, model, messages, **kwargs):
                calls.append((api_key, model))
                if api_key == "dummy-k1":
                    return 429, '{"error":"rate limit"}', "HTTP 429"
                return 200, json.dumps({"choices": [{"message": {"content": "Patte swasth hain!"}}]}), ""

            with patch.dict("os.environ", {"OPENROUTER_API_KEYS": "dummy-k1,dummy-k2"}, clear=False):
                pool._post_completion = fake_post
                out = pool.chat("Leaf kaisi hai?")
                pub = pool.get_public_status()
            self.assertTrue(out["ok"])
            self.assertEqual(out["reply"], "Patte swasth hain!")
            self.assertEqual(len(calls), 2)
            # Ensure masked previews never expose full key
            self.assertEqual(pub["key_count"], 2)
            self.assertNotIn("dummy-k1", json.dumps(pub))

        st_ai, _, raw_ai = self.request("POST", "/api/ai/config", body={"siren_min_confidence": 0.75})
        self.assertEqual(st_ai, 200)
        self.assertAlmostEqual(json.loads(raw_ai)["siren_min_confidence"], 0.75, places=2)

        st_chat, _, raw_chat = self.request("POST", "/api/ai/chat", body={"prompt": "status batao"})
        self.assertEqual(st_chat, 200)
        self.assertEqual(json.loads(raw_chat)["mode"], "command")

    def test_species_deterrents_nms_live_talk_and_rich_events(self):
        from vision_engine import _suppress_overlapping_classes

        # 1. Cross-class NMS suppresses weaker overlapping 'cat' when 'dog' has higher confidence
        suppressed = _suppress_overlapping_classes([
            {"label": "cat", "kind": "animal", "is_threat": True, "confidence": 0.45, "bbox": [10, 10, 110, 110]},
            {"label": "dog", "kind": "animal", "is_threat": True, "confidence": 0.78, "bbox": [12, 12, 108, 108]},
        ])
        self.assertEqual(len(suppressed), 1)
        self.assertEqual(suppressed[0]["label"], "dog")

        # 2. WhatsApp 'cracker' triggers real firecracker sound & records rich event with action_taken + reason
        st_w, _, raw_w = self.request("POST", "/api/whatsapp/command", body={"text": "cracker"})
        self.assertEqual(st_w, 200)
        self.assertEqual(json.loads(raw_w)["action"], "sound_voice_firecracker")

        # 3. Live Phone/Web Mic WAV upload hits /api/audio/talk & logs rich action_taken
        import http.client
        wav_dummy = b"RIFF" + (100).to_bytes(4, "little") + b"WAVEfmt " + b"\x00" * 100
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        try:
            conn.request(
                "POST",
                "/api/audio/talk",
                wav_dummy,
                {
                    "Authorization": "Bearer secret-unit-token",
                    "Content-Type": "audio/wav",
                    "Content-Length": str(len(wav_dummy)),
                },
            )
            resp = conn.getresponse()
            body = json.loads(resp.read().decode("utf-8"))
            self.assertEqual(resp.status, 200)
            self.assertTrue(body["ok"])
        finally:
            conn.close()

        st_ev, _, raw_ev = self.request("GET", "/api/events?limit=10")
        self.assertEqual(st_ev, 200)
        evs = json.loads(raw_ev)["events"]
        self.assertTrue(any(e.get("event") == "live_voice_broadcast" and e.get("action_taken") for e in evs))


if __name__ == "__main__":
    unittest.main(verbosity=2)
