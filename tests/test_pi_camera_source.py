import json
import sys
from pathlib import Path
from types import ModuleType

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))

from edge_offline_monitor import OfflineMonitor


class Detector:
    def detect(self, _frame):
        return []


class FakePicamera2:
    instances = []

    def __init__(self):
        self.config = None
        self.configured = False
        self.started = False
        self.stopped = False
        self.closed = False
        self.frame = np.array([[[11, 22, 33]]], dtype=np.uint8)
        type(self).instances.append(self)

    def create_video_configuration(self, **kwargs):
        self.config = kwargs
        return {"fake": "configuration"}

    def configure(self, config):
        assert config == {"fake": "configuration"}
        self.configured = True

    def start(self):
        assert self.configured
        self.started = True

    def capture_array(self):
        return self.frame

    def stop(self):
        self.stopped = True

    def close(self):
        self.closed = True


def add_fake_picamera2(monkeypatch, picamera_cls):
    module = ModuleType("picamera2")
    module.Picamera2 = picamera_cls
    monkeypatch.setitem(sys.modules, "picamera2", module)


def test_picamera2_open_read_returns_bgr_and_monitor_closes_owned_camera(tmp_path, monkeypatch):
    FakePicamera2.instances.clear()
    add_fake_picamera2(monkeypatch, FakePicamera2)
    monitor = OfflineMonitor(
        detector=Detector(),
        db_path=tmp_path / "events.sqlite3",
        status_path=tmp_path / "status.json",
        scan_path=tmp_path / "scan.json",
        env={"EDGE_CAMERA_BACKEND": "picamera2"},
    )

    # No Picamera2 object is created until the offline monitor opens its source.
    assert FakePicamera2.instances == []
    camera = monitor._open_camera()
    assert camera is monitor.camera
    fake = FakePicamera2.instances[0]
    assert fake.config == {"main": {"format": "RGB888"}}
    assert fake.started
    ok, frame = camera.read()
    assert ok and np.array_equal(frame, fake.frame)
    # Picamera2's RGB888 stream is BGR-ordered per its manual, so no swap is needed.
    assert frame[0, 0].tolist() == [11, 22, 33]

    # The monitor is the sole owner and releases the opened camera in its run cleanup.
    class OneIteration:
        def __init__(self):
            self.waited = False

        def is_set(self):
            return self.waited

        def wait(self, _interval):
            self.waited = True

    monitor.run(OneIteration(), interval=0)
    assert fake.stopped and fake.closed


def test_picamera2_hardware_unavailable_is_reported_without_v4l2_fallback(
    tmp_path, monkeypatch
):
    class MissingHardware:
        def __init__(self):
            raise OSError("CSI camera not detected")

    add_fake_picamera2(monkeypatch, MissingHardware)
    import edge_offline_monitor

    def unexpected_v4l2(*_args, **_kwargs):
        raise AssertionError("picamera2 selection must not fall back to V4L2")

    monkeypatch.setattr(edge_offline_monitor.cv2, "VideoCapture", unexpected_v4l2)
    monitor = OfflineMonitor(
        detector=Detector(),
        db_path=tmp_path / "events.sqlite3",
        status_path=tmp_path / "status.json",
        env={"EDGE_CAMERA_BACKEND": "picamera2"},
    )
    monitor.run(type("Stopped", (), {"is_set": lambda self: True, "wait": lambda *a: None})())

    status = json.loads((tmp_path / "status.json").read_text())
    assert status["camera"] is False
    assert status["available"] is False
    assert status["reason"] == "camera unavailable (OSError)"
