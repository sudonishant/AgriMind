import os
import sys
import tempfile
import unittest

TEST_DB = tempfile.NamedTemporaryFile(prefix="agrimind-test-", suffix=".sqlite", delete=False).name
os.environ["AGRIMIND_API_TOKEN"] = "test-secret-token"
os.environ["AGRIMIND_DB_PATH"] = TEST_DB
os.environ["AGRIMIND_MODE"] = "simulation"
for key in ("OPENROUTER_API_KEY", "WEATHER_API_KEY"):
    os.environ.pop(key, None)
sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))

from fastapi.testclient import TestClient
import engine
import main


class BackendRegressionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client_context = TestClient(main.app)
        cls.client = cls.client_context.__enter__()

    @classmethod
    def tearDownClass(cls):
        cls.client_context.__exit__(None, None, None)
        try:
            os.unlink(TEST_DB)
        except OSError:
            pass

    def setUp(self):
        with main.state_lock:
            main.state.update({
                "is_pump_running": False, "is_autopilot": False,
                "has_tripped": False, "active_fault": "NONE", "trip_latched_at": None,
                "crop_name": "Wheat", "crop_stage": "Flowering / Mid", "field_area_acres": 2.0,
                "soil_moisture_15cm": 24.0, "soil_moisture_30cm": 32.0,
                "rain_probability_72h": 28, "rain_forecast_mm": 14.0,
                "flow_rate_lpm": 180.0, "pressure_bar": 2.8, "motor_current_a": 14.2,
                "supply_voltage_v": 415.0, "litres_pumped_today": 0.0, "kwh_used_today": 0.0,
                "telemetry_source": "synthetic_demo", "telemetry_updated_at": None,
                "safety_snapshot_updated_at": None,
            })

    @property
    def auth(self):
        return {"X-API-Key": "test-secret-token"}

    def test_status_and_history_require_credentials(self):
        public_health = self.client.get("/")
        self.assertEqual(public_health.status_code, 200)
        self.assertEqual(public_health.json()["service"], "AgriMind API")
        self.assertEqual(public_health.json()["status"], "online")
        self.assertIsInstance(public_health.json()["version"], str)
        self.assertIn(public_health.json()["mode"], ("simulation", "hardware"))
        self.assertIsInstance(public_health.json()["simulated"], bool)
        self.assertEqual(self.client.get("/api/status").status_code, 401)
        self.assertEqual(self.client.get("/api/decisions").status_code, 401)
        self.assertEqual(self.client.get("/api/export-csv").status_code, 401)
        response = self.client.get("/api/status", headers=self.auth)
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["simulated"])
        self.assertEqual(self.client.get("/api/pi/discovery", headers=self.auth).status_code, 200)

    def test_bad_token_rejected_and_missing_server_credential_fails_closed(self):
        self.assertEqual(self.client.post("/api/pump/toggle", headers={"X-API-Key": "bad"}, json={"is_running": True}).status_code, 401)
        saved = os.environ.pop("AGRIMIND_API_TOKEN")
        try:
            response = self.client.post("/api/pump/toggle", json={"is_running": True})
            self.assertEqual(response.status_code, 503)
            self.assertFalse(main.state["is_pump_running"])
        finally:
            os.environ["AGRIMIND_API_TOKEN"] = saved

    def test_telemetry_ranges_and_unknown_fields_rejected(self):
        invalid = self.client.post("/api/telemetry", headers=self.auth, json={"soil_moisture_15cm": 120})
        self.assertEqual(invalid.status_code, 422)
        extra = self.client.post("/api/telemetry", headers=self.auth, json={"relay": True})
        self.assertEqual(extra.status_code, 422)
        valid = self.client.post("/api/telemetry", headers=self.auth, json={"soil_moisture_15cm": 30.0})
        self.assertEqual(valid.status_code, 200)
        self.assertTrue(valid.json()["simulated"])

    def test_trip_latches_and_reset_requires_safe_signal_and_keeps_pump_off(self):
        trip = self.client.post("/api/pump/fault-test", headers=self.auth, json={"fault_type": "DRY_RUN"})
        self.assertEqual(trip.status_code, 200)
        self.assertIsNone(trip.json()["trip_time_seconds"])
        on = self.client.post("/api/pump/toggle", headers=self.auth, json={"is_running": True})
        self.assertEqual(on.status_code, 409)
        unsafe_reset = self.client.post("/api/pump/reset-fault", headers=self.auth)
        self.assertEqual(unsafe_reset.status_code, 409)
        telemetry = self.client.post("/api/telemetry", headers=self.auth, json={
            "flow_rate_lpm": 180.0, "pressure_bar": 2.8, "motor_current_a": 14.2, "supply_voltage_v": 415.0,
        })
        self.assertEqual(telemetry.status_code, 200)
        reset = self.client.post("/api/pump/reset-fault", headers=self.auth)
        self.assertEqual(reset.status_code, 200)
        self.assertFalse(reset.json()["is_pump_running"])
        self.assertFalse(self.client.get("/api/status", headers=self.auth).json()["pump"]["has_tripped"])

    def test_old_pre_trip_safety_snapshot_cannot_reset(self):
        safe = {"flow_rate_lpm": 180.0, "pressure_bar": 2.8,
                "motor_current_a": 14.2, "supply_voltage_v": 415.0}
        self.assertEqual(self.client.post("/api/telemetry", headers=self.auth, json=safe).status_code, 200)
        self.assertEqual(self.client.post("/api/pump/fault-test", headers=self.auth,
                                          json={"fault_type": "DRY_RUN"}).status_code, 200)
        response = self.client.post("/api/pump/reset-fault", headers=self.auth)
        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["detail"]["code"], "FRESH_SAFETY_TELEMETRY_REQUIRED")

    def test_stale_complete_post_trip_safety_snapshot_cannot_reset(self):
        from datetime import datetime, timedelta, timezone
        self.assertEqual(self.client.post("/api/pump/fault-test", headers=self.auth,
                                          json={"fault_type": "DRY_RUN"}).status_code, 200)
        safe = {"flow_rate_lpm": 180.0, "pressure_bar": 2.8,
                "motor_current_a": 14.2, "supply_voltage_v": 415.0}
        self.assertEqual(self.client.post("/api/telemetry", headers=self.auth, json=safe).status_code, 200)
        main.state["safety_snapshot_updated_at"] = (datetime.now(timezone.utc) - timedelta(seconds=10)).isoformat()
        response = self.client.post("/api/pump/reset-fault", headers=self.auth)
        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["detail"]["code"], "FRESH_SAFETY_TELEMETRY_REQUIRED")

    def test_partial_telemetry_does_not_refresh_stale_safety_snapshot(self):
        from datetime import datetime, timedelta, timezone
        self.assertEqual(self.client.post("/api/pump/fault-test", headers=self.auth,
                                          json={"fault_type": "DRY_RUN"}).status_code, 200)
        safe = {"flow_rate_lpm": 180.0, "pressure_bar": 2.8,
                "motor_current_a": 14.2, "supply_voltage_v": 415.0}
        self.assertEqual(self.client.post("/api/telemetry", headers=self.auth, json=safe).status_code, 200)
        stale_snapshot_at = (datetime.now(timezone.utc) - timedelta(seconds=10)).isoformat()
        main.state["safety_snapshot_updated_at"] = stale_snapshot_at
        for partial in ({"soil_moisture_15cm": 31.0}, {"motor_current_a": 14.3}):
            self.assertEqual(self.client.post("/api/telemetry", headers=self.auth, json=partial).status_code, 200)
            self.assertEqual(main.state["safety_snapshot_updated_at"], stale_snapshot_at)
        response = self.client.post("/api/pump/reset-fault", headers=self.auth)
        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["detail"]["code"], "FRESH_SAFETY_TELEMETRY_REQUIRED")

    def test_irrigation_volume_and_runtime_are_unit_consistent(self):
        result = engine.calculate_fao56(24.0, 24.0, area_acres=1.0, pump_discharge_lpm=60.0)
        self.assertEqual(result["status"], "IRRIGATE")
        expected_litres = result["net_depth_mm"] * 4046.8564224 / result["application_efficiency"]
        self.assertAlmostEqual(result["target_litres"], expected_litres, delta=1)
        self.assertGreaterEqual(result["duration_minutes"] * 60.0, result["target_litres"])
        with self.assertRaises(ValueError):
            engine.calculate_fao56(24, 24, area_acres=0)

    def test_no_canned_diagnosis_or_fabricated_provider_success(self):
        chat = self.client.post("/api/ai/chat", headers=self.auth,
                                json={"prompt": "hello", "context": "", "language": "en"})
        self.assertEqual(chat.status_code, 503)
        self.assertEqual(chat.json()["detail"]["code"], "SERVICE_UNAVAILABLE")
        weather = self.client.get("/api/weather?latitude=24.4&longitude=85.5", headers=self.auth)
        self.assertEqual(weather.status_code, 503)
        # Legacy name-only payload contains no image evidence and cannot be diagnosed.
        leaf = self.client.post("/api/leaf/diagnose", headers=self.auth,
                                data={"sample_name": "Early Blight"})
        self.assertEqual(leaf.status_code, 422)


    def test_chat_provider_mocked_success_and_upstream_failure(self):
        from unittest.mock import patch, Mock
        provider_env = patch.dict(os.environ, {"AGRIMIND_AI_PROVIDER": "openrouter"})
        provider_env.start()
        self.addCleanup(provider_env.stop)
        os.environ["OPENROUTER_API_KEY"] = "provider-test"
        success = Mock(status_code=200)
        success.json.return_value = {"choices": [{"message": {"content": "Rotate crops and confirm locally."}}]}
        with patch.object(main.requests, "post", return_value=success) as post:
            response = self.client.post("/api/ai/chat", headers=self.auth,
                                        json={"prompt": "What should I consider?", "context": "wheat", "language": "en"})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"answer": "Rotate crops and confirm locally."})
        self.assertEqual(post.call_args.args[0], "https://openrouter.ai/api/v1/chat/completions")
        self.assertEqual(post.call_args.kwargs["headers"]["Authorization"], "Bearer provider-test")
        failed = Mock(status_code=429)
        failed.json.return_value = {"secret": "must not leak"}
        with patch.object(main.requests, "post", return_value=failed):
            response = self.client.post("/api/ai/chat", headers=self.auth,
                                        json={"prompt": "retry", "language": "hi"})
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()["detail"]["code"], "SERVICE_UNAVAILABLE")
        self.assertNotIn("secret", response.text)
        os.environ.pop("OPENROUTER_API_KEY", None)

    def test_weather_provider_mocked_success_and_bad_response(self):
        from datetime import datetime, timedelta
        from unittest.mock import patch, Mock
        os.environ["WEATHER_API_KEY"] = "weather-test"
        now = datetime.now().replace(minute=0, second=0, microsecond=0)
        hour = now + timedelta(hours=1)
        payload = {"location": {"lat": 24.4, "lon": 85.5, "name": "Farm", "region": "Jharkhand", "localtime": now.isoformat()},
                   "current": {"temp_c": 27.5, "humidity": 61, "condition": {"text": "Partly cloudy"}},
                   "forecast": {"forecastday": [{"hour": [{"time": hour.isoformat(), "temp_c": 28, "humidity": 60,
                                    "chance_of_rain": 35, "precip_mm": 1.2}]}]}}
        response_obj = Mock(status_code=200)
        response_obj.json.return_value = payload
        with patch.object(main.requests, "get", return_value=response_obj) as get:
            response = self.client.get("/api/weather?latitude=24.4&longitude=85.5", headers=self.auth)
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertTrue(data["available"])
        self.assertEqual(data["source"], "WeatherAPI")
        self.assertEqual(data["max_rain_probability_72h"], 35)
        self.assertAlmostEqual(data["total_rain_mm_72h"], 1.2)
        self.assertIn("key", get.call_args.kwargs["params"])
        malformed = Mock(status_code=200)
        malformed.json.return_value = {"unexpected": True}
        with patch.object(main.requests, "get", return_value=malformed):
            self.assertEqual(self.client.get("/api/weather?city=Farm", headers=self.auth).status_code, 502)
        os.environ.pop("WEATHER_API_KEY", None)

    def test_vision_provider_mocked_success_and_upload_guards(self):
        from unittest.mock import patch, Mock
        provider_env = patch.dict(os.environ, {"AGRIMIND_AI_PROVIDER": "openrouter"})
        provider_env.start()
        self.addCleanup(provider_env.stop)
        os.environ["OPENROUTER_API_KEY"] = "vision-test"
        ok = Mock(status_code=200)
        ok.json.return_value = {"choices": [{"message": {"content": "Possible leaf stress; verify with an agronomist."}}]}
        jpeg = b"\xff\xd8\xff" + b"test-image" + b"\xff\xd9"
        with patch.object(main.requests, "post", return_value=ok) as post:
            result = self.client.post("/api/leaf/diagnose", headers=self.auth,
                                      files={"image": ("leaf.jpg", jpeg, "image/jpeg")},
                                      data={"crop": "tomato", "language": "en"})
        self.assertEqual(result.status_code, 200)
        self.assertTrue(result.json()["diagnosed"])
        self.assertIsNone(result.json()["confidence"])
        self.assertIn("not a confirmed diagnosis", result.json()["caveat"])
        self.assertEqual(post.call_args.kwargs["json"]["model"], os.getenv("OPENROUTER_VISION_MODEL", "openai/gpt-4o-mini"))
        bad_type = self.client.post("/api/leaf/diagnose", headers=self.auth,
                                    files={"image": ("leaf.txt", b"not image", "text/plain")})
        self.assertEqual(bad_type.status_code, 415)
        oversized = self.client.post("/api/leaf/diagnose", headers=self.auth,
                                     files={"image": ("leaf.jpg", b"\xff\xd8\xff" + b"x" * (5 * 1024 * 1024), "image/jpeg")})
        self.assertEqual(oversized.status_code, 413)
        os.environ.pop("OPENROUTER_API_KEY", None)

    def test_edge_status_requires_bearer_auth_and_bridge_uses_tls(self):
        from unittest.mock import patch, Mock
        import importlib
        os.environ["AGRIMIND_PI_TOKEN"] = "edge-test-token"
        import pi_edge_script
        edge_client = pi_edge_script.app.test_client()
        self.assertEqual(edge_client.get("/status").status_code, 401)
        self.assertEqual(edge_client.get("/status", headers={"Authorization": "Bearer edge-test-token"}).status_code, 200)
        old_simulation = main.SIMULATION
        os.environ["AGRIMIND_PI_EDGE_URL"] = "https://edge.example.test"
        os.environ["AGRIMIND_PI_TOKEN"] = "bridge-token"
        main.SIMULATION = False
        edge_response = Mock(status_code=200)
        edge_response.json.return_value = {"connected": False, "mode": "hardware", "simulated": False,
                                           "pump": {"configured": False, "is_running": False},
                                           "sensor_telemetry": {"fresh": False, "observed_at": None}}
        try:
            with patch.object(main.requests, "request", return_value=edge_response) as request:
                response = self.client.get("/api/status", headers=self.auth)
            self.assertEqual(response.status_code, 200)
            self.assertFalse(response.json()["simulated"])
            self.assertFalse(response.json()["hardware_actuation_available"])
            self.assertIsNone(response.json()["telemetry_updated_at"])
            self.assertEqual(request.call_args.kwargs["headers"]["Authorization"], "Bearer bridge-token")
            self.assertTrue(request.call_args.kwargs["verify"])
        finally:
            main.SIMULATION = old_simulation
            os.environ.pop("AGRIMIND_PI_EDGE_URL", None)
            os.environ.pop("AGRIMIND_PI_TOKEN", None)

    def test_camera_frame_bridge_accepts_only_bounded_jpeg(self):
        from unittest.mock import patch, Mock
        old_simulation = main.SIMULATION
        main.SIMULATION = False
        os.environ["AGRIMIND_PI_EDGE_URL"] = "https://edge.example.test"
        os.environ["AGRIMIND_PI_TOKEN"] = "edge-secret"
        def response_for(content, content_type="image/jpeg", status=200):
            response = Mock(status_code=status)
            response.headers = {"Content-Type": content_type}
            response.raw.read.return_value = content
            return response
        try:
            jpeg = b"\xff\xd8\xffframe\xff\xd9"
            with patch.object(main.requests, "get", return_value=response_for(jpeg)):
                response = self.client.get("/api/pi/camera/frame", headers=self.auth)
            self.assertEqual(response.status_code, 200)
            self.assertEqual(response.headers["content-type"], "image/jpeg")
            self.assertEqual(response.content, jpeg)
            invalid = response_for(jpeg, "text/plain")
            with patch.object(main.requests, "get", return_value=invalid):
                self.assertEqual(self.client.get("/api/pi/camera/frame", headers=self.auth).status_code, 503)
            oversized = response_for(b"\xff\xd8\xff" + b"x" * (5 * 1024 * 1024) + b"\xff\xd9")
            with patch.object(main.requests, "get", return_value=oversized):
                result = self.client.get("/api/pi/camera/frame", headers=self.auth)
            self.assertEqual(result.status_code, 502)
            self.assertEqual(result.json()["detail"]["code"], "INVALID_CAMERA_FRAME")
        finally:
            main.SIMULATION = old_simulation
            os.environ.pop("AGRIMIND_PI_EDGE_URL", None)
            os.environ.pop("AGRIMIND_PI_TOKEN", None)

    def test_adapter_status_reports_only_fresh_trusted_sensor_timestamps(self):
        from datetime import datetime, timezone, timedelta
        from hardware_adapter import PumpAdapter, SafeLimits
        limits = SafeLimits((0, 10), (0, 30), (100, 500), (0, 500))
        reading = {"timestamp": datetime.now(timezone.utc).isoformat(), "pressure_bar": 2.0,
                   "motor_current_a": 5.0, "supply_voltage_v": 220.0, "flow_rate_lpm": 20.0}
        adapter = PumpAdapter(enabled=False, telemetry_reader=lambda: reading, limits=limits)
        status = adapter.telemetry_status()
        self.assertTrue(status["fresh"])
        self.assertEqual(status["observed_at"], reading["timestamp"])
        reading["timestamp"] = (datetime.now(timezone.utc) - timedelta(minutes=1)).isoformat()
        status = adapter.telemetry_status()
        self.assertFalse(status["fresh"])
        self.assertIsNone(status["observed_at"])

    def test_status_telemetry_freshness_does_not_claim_synthetic_measurement(self):
        status = self.client.get("/api/status", headers=self.auth).json()
        self.assertEqual(status["telemetry_source"], "synthetic_demo")
        self.assertIsNone(status["telemetry_updated_at"])
        self.assertFalse(status["sensor_data_fresh"])
        response = self.client.post("/api/telemetry", headers=self.auth, json={"soil_moisture_15cm": 25})
        self.assertEqual(response.status_code, 200)
        status = response.json()["current_state"]
        self.assertEqual(status["telemetry_source"], "authenticated_simulated_ingest")
        self.assertTrue(status["telemetry_updated_at"])
        self.assertTrue(status["sensor_data_fresh"])



if __name__ == "__main__":
    unittest.main(verbosity=2)
