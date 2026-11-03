import base64
import io
import json
import os
import sys
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import cv2
import numpy as np
import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))

from scan_preview import annotate_and_store, read_scan, validate_scan


def test_annotated_preview_has_real_box_pixels_and_rescaled_bbox(tmp_path):
    frame = np.full((400, 1200, 3), 35, dtype=np.uint8)
    path = tmp_path / "scan.json"
    detections = [{"label": "cow", "kind": "animal", "confidence": 0.91, "bbox": [100, 50, 300, 250]}]
    value = annotate_and_store(frame, detections, path, datetime.now(timezone.utc).isoformat())
    loaded = read_scan(path)
    assert value == loaded
    assert (loaded["frame_width"], loaded["frame_height"]) == (960, 320)
    assert loaded["detections"][0]["bbox"] == [80, 40, 240, 200]
    jpeg = base64.b64decode(loaded["image_base64"])
    image = cv2.imdecode(np.frombuffer(jpeg, np.uint8), cv2.IMREAD_COLOR)
    # OpenCV drew the real green animal rectangle onto this frame.
    assert tuple(image[40, 160]) != (35, 35, 35)
    assert len(list(tmp_path.iterdir())) == 1  # one latest file; no preview history


def test_scan_validation_rejects_stale_and_malformed(tmp_path):
    value = annotate_and_store(np.zeros((50, 60, 3), np.uint8), [], tmp_path / "scan.json", datetime.now(timezone.utc).isoformat())
    stale = dict(value, captured_at=(datetime.now(timezone.utc) - timedelta(seconds=31)).isoformat())
    with pytest.raises(ValueError, match="stale"):
        validate_scan(stale)
    malformed = dict(value, image_base64="not-a-jpeg")
    with pytest.raises(ValueError):
        validate_scan(malformed)
    path = tmp_path / "stale.json"
    path.write_text(json.dumps(stale))
    with pytest.raises(ValueError, match="stale"):
        read_scan(path)


def test_pi_scan_requires_bearer_and_serves_only_hardware_fresh_preview(tmp_path, monkeypatch):
    import pi_edge_script as pi
    file_path = tmp_path / "scan.json"
    annotate_and_store(np.zeros((40, 60, 3), np.uint8), [], file_path, datetime.now(timezone.utc).isoformat())
    monkeypatch.setattr(pi, "TOKEN", "edge-test-token")
    monkeypatch.setattr(pi, "SIMULATION", False)
    monkeypatch.setenv("EDGE_SCAN_PATH", str(file_path))
    client = pi.app.test_client()
    assert client.get("/camera/scan").status_code == 401
    response = client.get("/camera/scan", headers={"Authorization": "Bearer edge-test-token"})
    assert response.status_code == 200 and response.headers["Cache-Control"] == "no-store"
    assert response.json["source"] == "pi-local-opencv"
    live_value = dict(response.json)
    live_value["captured_at"] = (datetime.now(timezone.utc) + timedelta(seconds=2)).isoformat().replace("+00:00", "Z")
    monkeypatch.setattr(pi, "read_scan", lambda _path: live_value)
    assert client.get("/camera/scan/stream").status_code == 401
    stream_response = client.get("/camera/scan/stream", headers={"Authorization": "Bearer edge-test-token"}, buffered=False)
    assert stream_response.status_code == 200 and "multipart/x-mixed-replace" in stream_response.content_type
    first_part = next(stream_response.response)
    assert b"X-Captured-At:" in first_part and first_part.startswith(b"--agrimindframe")
    stream_response.close()  # simulate viewer disconnect; must release session slot
    assert pi._scan_viewers.acquire(blocking=False)
    pi._scan_viewers.release()
    monkeypatch.setattr(pi, "SIMULATION", True)
    assert client.get("/camera/scan", headers={"Authorization": "Bearer edge-test-token"}).status_code == 503


def test_backend_scan_requires_owner_auth_and_caps_validated_https_proxy(monkeypatch, tmp_path):
    from fastapi.testclient import TestClient
    import main
    monkeypatch.setattr(main, "SIMULATION", False)
    monkeypatch.setenv("AGRIMIND_PI_EDGE_URL", "https://pi.example")
    monkeypatch.setenv("AGRIMIND_PI_TOKEN", "edge-token")
    monkeypatch.setenv("AGRIMIND_API_TOKEN", "owner-test-token")
    image = np.zeros((20, 30, 3), np.uint8)
    from scan_preview import annotate_and_store
    value = annotate_and_store(image, [], tmp_path / "scan.json", datetime.now(timezone.utc).isoformat())
    class FakeRaw:
        def __init__(self, data): self.data = data
        def read(self, size, decode_content=True): return self.data[:size]
    class FakeResponse:
        status_code = 200
        headers = {"Content-Type": "application/json"}
        def __init__(self, body): self.raw = FakeRaw(body); self.closed = False
        def close(self): self.closed = True
    encoded = json.dumps(value).encode()
    calls = []
    fake = FakeResponse(encoded)
    def get(*args, **kwargs):
        calls.append((args, kwargs)); return fake
    monkeypatch.setattr(main.requests, "get", get)
    with TestClient(main.app) as client:
        assert client.get("/api/pi/camera/scan").status_code == 401
        response = client.get("/api/pi/camera/scan", headers={"X-API-Key": "owner-test-token"})
    # test_backend sets the shared API credential at import; use it as configured.
    assert response.status_code == 200
    assert response.headers["cache-control"] == "no-store"
    assert calls[0][1]["verify"] is True and calls[0][1]["allow_redirects"] is False and calls[0][1]["stream"] is True
    assert calls[0][1]["headers"]["Authorization"] == "Bearer edge-token" and fake.closed
    bad_fake = FakeResponse(b'{"not":"scan"}')
    monkeypatch.setattr(main.requests, "get", lambda *a, **k: bad_fake)
    with TestClient(main.app) as client:
        bad = client.get("/api/pi/camera/scan", headers={"X-API-Key": "owner-test-token"})
    assert bad.status_code in (502, 503)
    oversized = FakeResponse(b" " * (1024 * 1024 + 1))
    oversized.headers = {"Content-Type": "application/json", "Content-Length": str(1024 * 1024 + 1)}
    monkeypatch.setattr(main.requests, "get", lambda *a, **k: oversized)
    with TestClient(main.app) as client:
        too_big = client.get("/api/pi/camera/scan", headers={"X-API-Key": "owner-test-token"})
    assert too_big.status_code == 502

    # The primary live route streams bounded multipart frames and closes its upstream.
    jpeg = b"\xff\xd8\xffvideo\xff\xd9"
    stamp = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    multipart = (b"--agrimindframe\r\nContent-Type: image/jpeg\r\nContent-Length: " + str(len(jpeg)).encode() +
                 b"\r\nX-Captured-At: " + stamp.encode() + b"\r\n\r\n" + jpeg + b"\r\n")
    class StreamResponse:
        status_code = 200
        headers = {"Content-Type": "multipart/x-mixed-replace; boundary=agrimindframe"}
        def __init__(self): self.raw = io.BytesIO(multipart); self.closed = False
        def close(self): self.closed = True
    stream = StreamResponse()
    monkeypatch.setattr(main.requests, "get", lambda *a, **k: stream)
    with TestClient(main.app) as client:
        live = client.get("/api/pi/camera/scan/stream", headers={"X-API-Key": "owner-test-token"})
    assert live.status_code == 200 and "multipart/x-mixed-replace" in live.headers["content-type"]
    assert live.headers["cache-control"] == "no-store" and b"X-Captured-At:" in live.content and jpeg in live.content and stream.closed


def test_backend_stream_parser_relays_fresh_bounded_frames_only():
    from datetime import datetime, timezone
    from main import iter_validated_scan_frames
    jpeg = b"\xff\xd8\xffpayload\xff\xd9"
    timestamp = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    def part(ts, body=jpeg):
        return (b"--agrimindframe\r\nContent-Type: image/jpeg\r\nContent-Length: " + str(len(body)).encode() +
                b"\r\nX-Captured-At: " + ts.encode() + b"\r\n\r\n" + body + b"\r\n")
    response = SimpleNamespace(raw=io.BytesIO(part(timestamp)))
    chunks = list(iter_validated_scan_frames(response))
    assert len(chunks) == 1 and chunks[0].startswith(b"--agrimindframe\r\n") and jpeg in chunks[0]
    stale = (datetime.now(timezone.utc) - timedelta(seconds=8)).isoformat().replace("+00:00", "Z")
    assert list(iter_validated_scan_frames(SimpleNamespace(raw=io.BytesIO(part(stale))))) == []
    assert list(iter_validated_scan_frames(SimpleNamespace(raw=io.BytesIO(part(timestamp, b"not-jpeg"))))) == []



def test_read_status_marks_stale_monitor_unavailable(tmp_path):
    from edge_offline_monitor import read_status
    stale = {"available": True, "detection_running": True, "updated_at": (datetime.now(timezone.utc) - timedelta(seconds=31)).isoformat()}
    path = tmp_path / "status.json"; path.write_text(json.dumps(stale))
    status = read_status(path)
    assert status["available"] is False and status["detection_running"] is False and status["reason"] == "stale status"
