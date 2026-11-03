import json
import sqlite3
import threading
import time

import numpy as np
import pytest

from edge_offline_monitor import OfflineMonitor, SQLiteOutbox, SyncWorker, YoloXDetector, decode_yolox

class FakeSession:
    def get_inputs(self): return [type("Input", (), {"name": "images"})()]
    def run(self, _outputs, feed):
        assert feed["images"].shape == (1, 3, 416, 416)
        out = np.zeros((1, 3549, 85), dtype=np.float32)
        # grid cell 0, stride 8: person confidence ~0.9, all other classes zero
        out[0, 0, :4] = [10, 10, 4, 4]
        out[0, 0, 4] = 0.95
        out[0, 0, 5] = 0.95
        return [out]

class FakeHorn:
    def __init__(self): self.on_count = 0; self.off_count = 0
    def on(self): self.on_count += 1
    def off(self): self.off_count += 1

class Response:
    status_code = 200
    def __init__(self, body): self.body = body
    def json(self): return self.body

def test_official_layout_cpu_inference_with_test_provider(tmp_path):
    model = tmp_path / "model.onnx"; model.write_bytes(b"test-session-injected")
    det = YoloXDetector(model, session=FakeSession())
    found = det.detect(np.zeros((240, 320, 3), dtype=np.uint8))
    assert len(found) == 1 and found[0]["label"] == "person" and found[0]["kind"] == "human"
    decoded = decode_yolox(np.zeros((1, 3549, 85), dtype=np.float32))
    assert decoded.shape == (3549, 85)

def test_missing_model_fails_closed(tmp_path):
    with pytest.raises(FileNotFoundError): YoloXDetector(tmp_path / "absent.onnx", session=FakeSession())

def test_outbox_persistence_and_confirmed_ack_only(tmp_path):
    box = SQLiteOutbox(tmp_path / "events.sqlite3")
    eid = box.add("pi-test", "cow", .77, "animal", False)
    assert box.pending()[0]["payload"] == {"event_id": eid, "pi_id": "pi-test", "occurred_at": box.pending()[0]["payload"]["occurred_at"], "label": "cow", "confidence": .77, "kind": "animal", "sound_commanded": False}
    calls = []
    def post(*args, **kwargs):
        calls.append(kwargs)
        return Response({"status": "stored", "event_id": "different-id"})
    worker = SyncWorker(box, "https://example.invalid/api/edge/events", "secret-not-logged", post=post)
    worker.sync_once()
    assert box.count() == 1 and calls[0]["allow_redirects"] is False and calls[0]["verify"] is True
    # Bypass backoff only for this deterministic unit test; confirmation of exact ID required.
    with sqlite3.connect(box.path) as db: db.execute("UPDATE events SET next_attempt=0")
    worker.post = lambda *a, **k: Response({"status": "duplicate", "event_id": eid})
    worker.sync_once()
    assert box.count() == 0

def test_human_never_sounds_and_animal_pulse_is_capped_and_off(tmp_path, monkeypatch):
    horn = FakeHorn()
    class Detector:
        def detect(self, _frame): return [{"label":"person", "kind":"human", "confidence":.9}, {"label":"cow", "kind":"animal", "confidence":.8}]
    monitor = OfflineMonitor(detector=Detector(), camera=object(), horn=horn, db_path=tmp_path/"q.db", status_path=tmp_path/"status.json", scan_path=tmp_path/"scan.json", env={"AGRIMIND_PI_ID":"test", "EDGE_HORN_ARMED":"true", "EDGE_HORN_PULSE_SECONDS":"0.1", "EDGE_HORN_COOLDOWN_SECONDS":"60"})
    import edge_offline_monitor
    monkeypatch.setattr(edge_offline_monitor.time, "sleep", lambda _seconds: None)
    events = monitor.process_frame(np.zeros((10,10,3), dtype=np.uint8))
    assert [e["kind"] for e in events] == ["human", "animal"]
    assert events[0]["sound_commanded"] is False and events[1]["sound_commanded"] is True
    assert horn.on_count == 1 and horn.off_count == 1

def test_missing_camera_unavailable_without_fixture(tmp_path):
    class Detector:
        def detect(self, _frame): return []
    monitor = OfflineMonitor(detector=Detector(), db_path=tmp_path/"q.db", status_path=tmp_path/"status.json", env={"EDGE_CAMERA":"/does/not/exist"})
    stop = threading.Event(); stop.set()
    monitor.run(stop)
    status = json.loads((tmp_path/"status.json").read_text())
    assert status["available"] is False and status["camera"] is False

def test_sync_requires_https_and_no_redirect_ack(tmp_path):
    box = SQLiteOutbox(tmp_path/"q.db")
    with pytest.raises(ValueError): SyncWorker(box, "http://example.invalid", "k")
