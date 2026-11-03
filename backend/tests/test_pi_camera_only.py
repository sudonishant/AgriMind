import base64
import importlib.util
import sys
import types
import uuid
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
if str(BACKEND) not in sys.path:
    sys.path.insert(0, str(BACKEND))


def load_pi(monkeypatch, *, simulation="false", outputs=None, camera_from_scan="false"):
    """Load an isolated Pi app with observable camera, GPIO and pump factories."""
    for key, value in {
        "AGRIMIND_PI_SIMULATION": simulation,
        "AGRIMIND_CAMERA_FROM_SCAN": camera_from_scan,
        "AGRIMIND_PI_TOKEN": "edge-test-token",
        "AGRIMIND_GPIO_ENABLED": "false",
    }.items():
        monkeypatch.setenv(key, value)
    if outputs is None:
        monkeypatch.delenv("AGRIMIND_PI_OUTPUTS_ENABLED", raising=False)
    else:
        monkeypatch.setenv("AGRIMIND_PI_OUTPUTS_ENABLED", outputs)

    observed = {"leds": [], "pump": [], "camera": []}

    class FakeLED:
        def __init__(self, pin, initial_value=False):
            self.pin = pin
            self.value = bool(initial_value)
            observed["leds"].append(("init", pin, bool(initial_value)))

        def on(self):
            self.value = True
            observed["leds"].append(("on", self.pin))

        def off(self):
            self.value = False
            observed["leds"].append(("off", self.pin))

    gpiozero = types.ModuleType("gpiozero")
    gpiozero.LED = FakeLED
    monkeypatch.setitem(sys.modules, "gpiozero", gpiozero)

    class FakeCamera:
        available = True

        @classmethod
        def from_env(cls):
            observed["camera"].append("from_env")
            return cls()

        def capture_jpeg(self):
            return b"\xff\xd8\xffreal-camera-frame\xff\xd9"

        def close(self):
            pass

    hardware_adapter = types.ModuleType("hardware_adapter")
    hardware_adapter.CameraSnapshotAdapter = FakeCamera
    hardware_adapter.HardwareUnavailable = RuntimeError

    def create_pump_adapter():
        observed["pump"].append("created")
        return object()

    hardware_adapter.create_pump_adapter = create_pump_adapter
    monkeypatch.setitem(sys.modules, "hardware_adapter", hardware_adapter)

    monitor = types.ModuleType("edge_offline_monitor")
    monitor.read_status = lambda _path: {"available": False}
    monkeypatch.setitem(sys.modules, "edge_offline_monitor", monitor)

    module_name = f"pi_edge_camera_test_{uuid.uuid4().hex}"
    spec = importlib.util.spec_from_file_location(module_name, BACKEND / "pi_edge_script.py")
    module = importlib.util.module_from_spec(spec)
    monkeypatch.setitem(sys.modules, module_name, module)
    spec.loader.exec_module(module)
    return module, observed


def auth_headers():
    return {"Authorization": "Bearer edge-test-token"}


def test_camera_only_initializes_camera_but_not_gpio_or_pump(monkeypatch):
    pi, observed = load_pi(monkeypatch, simulation="false")

    assert pi.SIMULATION is False
    assert pi.OUTPUTS_ENABLED is False
    assert pi.state["mode"] == "camera_only"
    assert observed["leds"] == []
    assert observed["pump"] == []
    assert observed["camera"] == ["from_env"]
    assert pi.camera_adapter is not None and pi.camera_adapter.available

    client = pi.app.test_client()
    frame = client.get("/camera/frame", headers=auth_headers())
    assert frame.status_code == 200
    assert frame.mimetype == "image/jpeg"
    assert frame.data == b"\xff\xd8\xffreal-camera-frame\xff\xd9"

    strobe = client.post("/strobe/toggle", json={"enable": True}, headers=auth_headers())
    horn = client.post("/horn/toggle", json={"enable": True}, headers=auth_headers())
    pump = client.post("/pump", json={"is_running": True}, headers=auth_headers())
    assert strobe.status_code == horn.status_code == pump.status_code == 503
    assert strobe.json["error"] == horn.json["error"] == "HARDWARE_COMMAND_FAILED"
    assert pump.json["error"] == "HARDWARE_UNAVAILABLE"
    assert pi.state["strobe_light_on"] is False
    assert pi.state["ultrasonic_horn_on"] is False
    assert observed["leds"] == [] and observed["pump"] == []


def test_outputs_initialize_only_with_explicit_opt_in(monkeypatch):
    pi, observed = load_pi(monkeypatch, simulation="false", outputs="true")

    assert pi.OUTPUTS_ENABLED is True
    assert observed["leds"] == [("init", 18, False), ("init", 17, False), ("off", 18), ("off", 17)]
    assert observed["pump"] == ["created"]
    assert observed["camera"] == ["from_env"]

    response = pi.app.test_client().post(
        "/strobe/toggle", json={"enable": True}, headers=auth_headers())
    assert response.status_code == 200
    assert response.json["strobe_light_on"] is True
    assert response.json["physical_output_verified"] is False
    assert ("on", 18) in observed["leds"]


def test_camera_frame_can_reuse_only_a_validated_scan_preview(monkeypatch):
    pi, observed = load_pi(monkeypatch, simulation="false", outputs="false", camera_from_scan="true")
    frame_bytes = b"\xff\xd8\xffannotated-offline-frame\xff\xd9"
    preview = {"image_base64": base64.b64encode(frame_bytes).decode("ascii")}
    paths = []

    def read_preview(path):
        paths.append(path)
        return preview

    monkeypatch.setenv("EDGE_SCAN_PATH", "/tmp/test-scan.json")
    monkeypatch.setattr(pi, "read_scan", read_preview)
    assert pi.CAMERA_FROM_SCAN is True
    assert pi.camera_adapter is None
    assert observed["camera"] == []

    client = pi.app.test_client()
    response = client.get("/camera/frame", headers=auth_headers())
    assert response.status_code == 200
    assert response.mimetype == "image/jpeg"
    assert response.data == frame_bytes
    assert paths == ["/tmp/test-scan.json"]

    def invalid_scan(_path):
        raise ValueError("missing or stale scan")

    monkeypatch.setattr(pi, "read_scan", invalid_scan)
    unavailable = client.get("/camera/frame", headers=auth_headers())
    assert unavailable.status_code == 503
    assert unavailable.json["error"] == "CAMERA_UNAVAILABLE"
