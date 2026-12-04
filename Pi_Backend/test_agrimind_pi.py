import http.client
import datetime as dt
import json
import tempfile
import threading
import unittest
from unittest.mock import patch

from agrimind_pi import (
    CAMERA_MAX_FRAME_BYTES,
    MAX_BODY_BYTES,
    build_server,
    parse_soil_dashboard_payload,
    read_camera_frame,
    read_soil_dashboard,
    unavailable_soil_reading,
)
from safety_history import SafetyHistoryStore


class FakeFrameReader:
    def __init__(self, frame):
        self.frame = frame
        self.calls = 0

    def __call__(self):
        self.calls += 1
        return self.frame


class FakeSoilReader:
    def __init__(self, value):
        self.value = value
        self.calls = 0

    def __call__(self):
        self.calls += 1
        return self.value


class ApiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.frame = b"\xff\xd8fake-jpeg\xff\xd9"
        cls.frame_reader = FakeFrameReader(cls.frame)
        cls.soil_reader = FakeSoilReader(unavailable_soil_reading("no_sensor_sample"))
        cls.server = build_server(
            "127.0.0.1", 0, token="test-token", device_id="pi-test",
            frame_reader=cls.frame_reader, soil_reader=cls.soil_reader,
        )
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.port = cls.server.server_address[1]

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join(timeout=2)

    def request(self, method, path, body=None, token="test-token"):
        status, headers, raw = self.raw_request(method, path, body, token)
        return status, json.loads(raw)

    def raw_request(self, method, path, body=None, token="test-token"):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=2)
        headers = {"Authorization": f"Bearer {token}"} if token is not None else {}
        if body is not None:
            raw_body = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
            headers["Content-Length"] = str(len(raw_body))
        else:
            raw_body = None
        conn.request(method, path, raw_body, headers)
        response = conn.getresponse()
        raw = response.read()
        headers = dict(response.getheaders())
        conn.close()
        return response.status, headers, raw

    def test_authentication_is_required_for_every_api_route(self):
        before = self.soil_reader.calls
        status, body = self.request("GET", "/api/status", token=None)
        self.assertEqual(status, 401)
        self.assertEqual(body, {"error": "unauthorized"})
        self.assertEqual(self.soil_reader.calls, before)
        status, _ = self.request("GET", "/api/nope", token="wrong")
        self.assertEqual(status, 401)

    def test_camera_auth_rejects_before_capture(self):
        before = self.frame_reader.calls
        status, body = self.request("GET", "/api/camera/frame", token=None)
        self.assertEqual(status, 401)
        self.assertEqual(body, {"error": "unauthorized"})
        status, body = self.request("GET", "/api/camera/frame", token="wrong")
        self.assertEqual(status, 401)
        self.assertEqual(body, {"error": "unauthorized"})
        self.assertEqual(self.frame_reader.calls, before)

    def test_authorized_camera_frame_returns_jpeg_and_is_cached(self):
        status, headers, raw = self.raw_request("GET", "/api/camera/frame")
        self.assertEqual(status, 200)
        self.assertEqual(raw, self.frame)
        self.assertEqual(headers["Content-Type"], "image/jpeg")
        self.assertEqual(headers["Cache-Control"], "no-store")
        self.assertEqual(headers["X-Content-Type-Options"], "nosniff")
        self.assertEqual(self.frame_reader.calls, 1)
        status, _, raw = self.raw_request("GET", "/api/camera/frame")
        self.assertEqual(status, 200)
        self.assertEqual(raw, self.frame)
        self.assertEqual(self.frame_reader.calls, 1)

    def test_camera_query_and_unknown_paths_do_not_capture(self):
        before = self.frame_reader.calls
        status, body = self.request("GET", "/api/camera/frame?x=1")
        self.assertEqual(status, 404)
        self.assertEqual(body, {"error": "not found"})
        status, body = self.request("GET", "/api/camera/nope")
        self.assertEqual(status, 404)
        self.assertEqual(body, {"error": "not found"})
        self.assertEqual(self.frame_reader.calls, before)

    def test_invalid_or_oversize_capture_is_safe_503(self):
        bad_reader = FakeFrameReader(b"not-jpeg")
        server = build_server("127.0.0.1", 0, token="test-token", device_id="pi-test", frame_reader=bad_reader)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        port = server.server_address[1]
        try:
            conn = http.client.HTTPConnection("127.0.0.1", port, timeout=2)
            conn.request("GET", "/api/camera/frame", headers={"Authorization": "Bearer test-token"})
            response = conn.getresponse()
            self.assertEqual(response.status, 503)
            self.assertEqual(json.loads(response.read()), {"error": "camera frame unavailable"})
            conn.close()
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=2)

        oversized = FakeFrameReader(
            b"\xff\xd8" + b"x" * (CAMERA_MAX_FRAME_BYTES + 1) + b"\xff\xd9"
        )
        server = build_server(
            "127.0.0.1", 0, token="test-token", device_id="pi-test", frame_reader=oversized
        )
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        port = server.server_address[1]
        try:
            conn = http.client.HTTPConnection("127.0.0.1", port, timeout=2)
            conn.request(
                "GET",
                "/api/camera/frame",
                headers={"Authorization": "Bearer test-token"},
            )
            response = conn.getresponse()
            self.assertEqual(response.status, 503)
            self.assertEqual(
                json.loads(response.read()), {"error": "camera frame unavailable"}
            )
            conn.close()
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=2)

    def test_capture_uses_stdout_and_does_not_set_camera_mode(self):
        frame = b"\xff\xd8fake-jpeg\xff\xd9"
        capture_output = frame + b"\x00" * 9

        def fake_run(command, *, stdout, **kwargs):
            stdout.write(capture_output)

        with patch("agrimind_pi.subprocess.run", side_effect=fake_run) as run:
            self.assertEqual(read_camera_frame(), frame)

        command = run.call_args.args[0]
        self.assertIn("--device=/dev/video0", command)
        self.assertIn("--stream-count=1", command)
        self.assertIn("--stream-skip=1", command)
        self.assertIn("--stream-to=-", command)
        self.assertFalse(any(arg.startswith("--set-") for arg in command))

    def test_status_is_fail_closed_and_has_no_sensor_fabrication(self):
        status, body = self.request("GET", "/api/status")
        self.assertEqual(status, 200)
        self.assertEqual(body["service"], "agrimind-pi")
        self.assertEqual(body["contract_version"], 1)
        self.assertTrue(body["timestamp"].endswith("Z"))
        self.assertFalse(body["hardware"]["pump_output_verified"])
        self.assertEqual(body["pump"], {"state": "unknown", "state_known": False})
        self.assertTrue(body["safety"]["latched"])
        self.assertFalse(body["safety"]["interlocks_ok"])
        soil = body["sensors"]["esp32_soil_moisture"]
        self.assertEqual(soil["state"], "unavailable")
        self.assertIsNone(soil["raw_adc"])
        self.assertIsNone(soil["estimated_percent"])
        self.assertFalse(body["camera"]["connected"])
        self.assertFalse(body["camera"]["detection_available"])

    def test_authenticated_status_includes_soil_reading_without_touching_safety(self):
        sample = {
            "state": "fresh", "raw_adc": 1905, "estimated_percent": 71,
            "category": "wet", "updated_at": "2026-11-17T12:03:08+05:30",
            "age_seconds": 2,
            "calibration": {"wet_adc": 1050, "dry_adc": 4095},
            "source": "pi-local-esp32-dashboard",
        }
        self.soil_reader.value = sample
        status, body = self.request("GET", "/api/status")
        self.assertEqual(status, 200)
        self.assertEqual(body["sensors"]["esp32_soil_moisture"], sample)
        self.assertTrue(body["safety"]["latched"])
        self.assertFalse(body["safety"]["interlocks_ok"])
        self.assertFalse(body["hardware"]["pump_output_verified"])
        self.soil_reader.value = unavailable_soil_reading("no_sensor_sample")

    def test_soil_parser_applies_dashboard_calibration_and_freshness(self):
        zone = dt.timezone(dt.timedelta(hours=5, minutes=30))
        now = dt.datetime(2026, 11, 17, 12, 3, 10, tzinfo=zone)
        payload = {"connected": True, "raw": 1905, "last_updated": "12:03:08"}
        reading = parse_soil_dashboard_payload(payload, now=now)
        self.assertEqual(reading["state"], "fresh")
        self.assertEqual(reading["age_seconds"], 2)
        self.assertEqual(reading["estimated_percent"], 71)
        self.assertEqual(reading["category"], "wet")
        self.assertEqual(reading["calibration"], {"wet_adc": 1050, "dry_adc": 4095})

        old = parse_soil_dashboard_payload(
            payload, now=dt.datetime(2026, 11, 17, 12, 4, 0, tzinfo=zone)
        )
        self.assertEqual(old["state"], "stale")
        self.assertEqual(old["estimated_percent"], 71)

    def test_soil_parser_marks_missing_or_invalid_data_unavailable(self):
        zone = dt.timezone(dt.timedelta(hours=5, minutes=30))
        now = dt.datetime(2026, 11, 17, 12, 3, 10, tzinfo=zone)
        for payload in (
            {"connected": False, "raw": 4095, "last_updated": "12:03:08"},
            {"connected": True, "raw": 4095, "last_updated": "Never"},
            {"connected": True, "raw": 4096, "last_updated": "12:03:08"},
        ):
            reading = parse_soil_dashboard_payload(payload, now=now)
            self.assertEqual(reading["state"], "unavailable")
            self.assertIsNone(reading["estimated_percent"])

    def test_soil_reader_uses_only_loopback_dashboard_http(self):
        now = dt.datetime.now().astimezone().strftime("%H:%M:%S")
        dashboard = {"connected": True, "raw": 1905, "last_updated": now}

        class FakeResponse:
            status = 200

            def read(self, limit):
                self.limit = limit
                return json.dumps(dashboard).encode()

        class FakeConnection:
            def __init__(self):
                self.calls = []
                self.response = FakeResponse()

            def request(self, method, path, headers):
                self.calls.append((method, path, headers))

            def getresponse(self):
                return self.response

            def close(self):
                pass

        fake = FakeConnection()
        with patch("agrimind_pi.http.client.HTTPConnection", return_value=fake) as factory:
            with patch("agrimind_pi.os.open") as open_file:
                reading = read_soil_dashboard()
        factory.assert_called_once_with("127.0.0.1", 5000, timeout=0.75)
        self.assertEqual(fake.calls[0][0:2], ("GET", "/api/data"))
        self.assertEqual(fake.calls[0][2]["Connection"], "close")
        self.assertGreater(fake.response.limit, 16 * 1024)
        open_file.assert_not_called()
        self.assertEqual(reading["state"], "fresh")
        self.assertEqual(reading["estimated_percent"], 71)

    def test_start_and_stop_are_always_rejected_and_duplicate_is_deterministic(self):
        start = {"command": "start", "request_id": "req-start"}
        status, first = self.request("POST", "/api/pump/command", start)
        self.assertEqual(status, 200)
        self.assertEqual(first["accepted"], False)
        self.assertIn("hardware_not_configured", first["reason"])
        status, duplicate = self.request("POST", "/api/pump/command", start)
        self.assertEqual(status, 200)
        self.assertEqual(duplicate, first)
        status, stop = self.request("POST", "/api/pump/command", {"command": "stop", "request_id": "req-stop"})
        self.assertEqual(status, 200)
        self.assertFalse(stop["accepted"])
        self.assertIn("no_hardware_adapter", stop["reason"])

    def test_validation_and_body_limit(self):
        status, _ = self.request("POST", "/api/pump/command", {"command": "start", "request_id": "bad id"})
        self.assertEqual(status, 400)
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=2)
        conn.request("POST", "/api/pump/command", b"x" * (MAX_BODY_BYTES + 1), {"Authorization": "Bearer test-token", "Content-Length": str(MAX_BODY_BYTES + 1)})
        response = conn.getresponse()
        self.assertEqual(response.status, 413)
        response.read()
        conn.close()

    def test_events_are_bounded_shape_and_do_not_include_token(self):
        self.request("POST", "/api/pump/command", {"command": "start", "request_id": "event-check"})
        status, body = self.request("GET", "/api/events")
        self.assertEqual(status, 200)
        self.assertTrue(body["events"])
        encoded = json.dumps(body)
        self.assertNotIn("test-token", encoded)
        self.assertEqual(body["events"][0]["request_id"], "event-check")


class SafetyHistoryApiTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.store = SafetyHistoryStore(self.temp.name + "/safety", max_storage_bytes=4096, min_free_bytes=0)
        self.server = build_server(
            "127.0.0.1", 0, token="test-token", device_id="pi-test",
            capture_store=self.store,
        )
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.port = self.server.server_address[1]

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=2)
        self.temp.cleanup()

    def request(self, method, path, body=None, token="test-token"):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=2)
        headers = {"Authorization": f"Bearer {token}"} if token is not None else {}
        raw_body = None
        if body is not None:
            raw_body = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
            headers["Content-Length"] = str(len(raw_body))
        conn.request(method, path, raw_body, headers)
        response = conn.getresponse()
        raw = response.read()
        result = response.status, dict(response.getheaders()), raw
        conn.close()
        return result

    def test_safety_history_list_image_and_manual_delete_are_authenticated_and_local(self):
        image = b"\xff\xd8\xfflocal-capture\xff\xd9"
        capture_id = self.store.add_capture(
            "2026-11-11T10:00:00Z",
            [{"label": "person", "kind": "human", "confidence": 0.9}],
            image,
        )
        status, body, raw = self.request("GET", "/api/safety/history", token=None)
        self.assertEqual(status, 401)
        self.assertEqual(json.loads(raw), {"error": "unauthorized"})

        status, headers, raw = self.request("GET", "/api/safety/history?limit=10")
        self.assertEqual(status, 200)
        self.assertEqual(headers["Cache-Control"], "no-store")
        listing = json.loads(raw)
        self.assertEqual(listing["source"], "pi-local")
        self.assertEqual(listing["captures"][0]["capture_id"], capture_id)
        self.assertNotIn("image_base64", raw.decode())
        self.assertNotIn("/var/lib", raw.decode())

        status, headers, raw = self.request("GET", f"/api/safety/history/{capture_id}/image")
        self.assertEqual(status, 200)
        self.assertEqual(headers["Content-Type"], "image/jpeg")
        self.assertEqual(headers["Cache-Control"], "no-store")
        self.assertEqual(raw, image)

        status, _, raw = self.request("DELETE", f"/api/safety/history/{capture_id}")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(raw), {"deleted": True, "capture_id": capture_id})
        self.assertIsNone(self.store.image(capture_id))

    def test_safety_history_unknown_capture_is_not_found(self):
        status, _, raw = self.request("GET", "/api/safety/history/00000000-0000-0000-0000-000000000001/image")
        self.assertEqual(status, 404)
        status, _, raw = self.request("DELETE", "/api/safety/history/00000000-0000-0000-0000-000000000001")
        self.assertEqual(status, 404)


class FakeBluetoothManager:
    def __init__(self, scan_error=None):
        self.calls = []
        self.play_calls = []
        self.scan_error = scan_error

    def controller_status(self):
        self.calls.append("status")
        return {"address": "AA:BB:CC:DD:EE:FF", "powered": True}

    def paired_devices(self):
        self.calls.append("paired")
        return [{"mac": "AA:BB:CC:DD:EE:FF", "name": "Test speaker", "audio_sink": True, "paired": True, "connected": True}]

    def available_sounds(self):
        self.calls.append("sounds")
        return {"playback_available": True, "reason": None, "choices": [
            {"id": "soft_chime", "label": "Soft chime", "kind": "tone"},
            {"id": "voice_en", "label": "English voice", "kind": "voice", "voice_id": "en"},
        ]}

    def scan(self, duration_seconds=6):
        self.calls.append(("scan", duration_seconds))
        if self.scan_error is not None:
            raise self.scan_error
        return []

    def pair(self, address):
        self.calls.append(("pair", address))
        return {"ok": True, "mac": address, "paired": True}

    def connect(self, address):
        self.calls.append(("connect", address))
        return {"ok": True, "mac": address, "connected": True}

    def disconnect(self, address):
        self.calls.append(("disconnect", address))
        return {"ok": True, "mac": address, "connected": False}

    def play_test(self, address, sound_id, voice_id=None, blocking=False):
        self.play_calls.append((address, sound_id, voice_id))
        return {"ok": True, "played": True, "sound_id": sound_id}


class BluetoothApiTests(unittest.TestCase):
    def setUp(self):
        self.bluetooth = FakeBluetoothManager()
        self.server = build_server(
            "127.0.0.1", 0, token="test-token", device_id="pi-test",
            bluetooth_manager=self.bluetooth,
        )
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.port = self.server.server_address[1]

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=2)

    def request(self, method, path, body=None, token="test-token"):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=2)
        headers = {"Authorization": f"Bearer {token}"} if token is not None else {}
        raw_body = None
        if body is not None:
            raw_body = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
            headers["Content-Length"] = str(len(raw_body))
        conn.request(method, path, raw_body, headers)
        response = conn.getresponse()
        raw = response.read()
        result = response.status, json.loads(raw) if response.headers.get("Content-Type", "").startswith("application/json") else raw
        conn.close()
        return result

    def test_only_explicit_authenticated_test_play_invokes_audio(self):
        status, payload = self.request("GET", "/api/bluetooth/status")
        self.assertEqual(status, 200)
        self.assertEqual(payload["audio"]["choices"][0]["id"], "soft_chime")
        self.assertEqual(self.bluetooth.play_calls, [])

        self.assertEqual(self.request("POST", "/api/bluetooth/scan", {"duration_seconds": 6})[0], 200)
        for action in ("pair", "connect", "disconnect"):
            self.assertEqual(self.request("POST", f"/api/bluetooth/{action}", {"address": "AA:BB:CC:DD:EE:FF"})[0], 200)
        self.assertEqual(self.bluetooth.play_calls, [])

        status, _ = self.request("POST", "/api/bluetooth/test-play", {
            "address": "AA:BB:CC:DD:EE:FF", "sound_id": "voice_en", "voice_id": "en",
        })
        self.assertEqual(status, 200)
        self.assertEqual(self.bluetooth.play_calls, [("AA:BB:CC:DD:EE:FF", "voice_en", "en")])
        status, payload = self.request("POST", "/api/bluetooth/test-play", {
            "address": "AA:BB:CC:DD:EE:FF", "sound_id": "soft_chime",
        }, token=None)
        self.assertEqual(status, 401)
        self.assertEqual(len(self.bluetooth.play_calls), 1)

    def test_status_reads_do_not_play_audio_and_pump_remains_fail_closed(self):
        status, payload = self.request("GET", "/api/bluetooth/status")
        self.assertEqual(status, 200)
        self.assertEqual(payload["audio"]["choices"][0]["id"], "soft_chime")
        self.assertEqual(self.bluetooth.play_calls, [])
        status, pump = self.request("POST", "/api/pump/command", {"command": "start", "request_id": "bt-pump"})
        self.assertEqual(status, 200)
        self.assertFalse(pump["accepted"])

    def test_scan_empty_success_and_scan_failure_have_different_api_semantics(self):
        status, payload = self.request("POST", "/api/bluetooth/scan", {"duration_seconds": 6})
        self.assertEqual(status, 200)
        self.assertEqual(payload["devices"], [])

        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=2)
        self.bluetooth = FakeBluetoothManager(RuntimeError("command_timeout; secret command output"))
        self.server = build_server(
            "127.0.0.1", 0, token="test-token", device_id="pi-test",
            bluetooth_manager=self.bluetooth,
        )
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.port = self.server.server_address[1]
        status, payload = self.request("POST", "/api/bluetooth/scan", {"duration_seconds": 6})
        self.assertEqual(status, 503)
        self.assertEqual(payload, {
            "error": "bluetooth_scan_unavailable",
            "reason": "bluetooth_command_failed",
        })
        self.assertNotIn("secret", json.dumps(payload))


if __name__ == "__main__":
    unittest.main()
