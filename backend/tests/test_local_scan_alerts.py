import base64
import os
import sys
from datetime import datetime, timedelta, timezone

import cv2
import numpy as np
import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))

import alerts
import scan_preview


def _jpeg():
    ok, encoded = cv2.imencode('.jpg', np.zeros((12, 16, 3), dtype=np.uint8))
    assert ok
    return encoded.tobytes()


def _scan(captured_at, detections):
    jpeg = _jpeg()
    return {
        'available': True,
        'source': 'pi-local-opencv',
        'captured_at': captured_at,
        'model': 'YOLOX-Nano',
        'frame_width': 16,
        'frame_height': 12,
        'image_base64': base64.b64encode(jpeg).decode('ascii'),
        'detections': detections,
    }


def _cloud_call_spies(monkeypatch):
    calls = []
    monkeypatch.setattr(alerts.requests, 'post', lambda *a, **k: calls.append('openrouter'))
    monkeypatch.setattr(alerts.GeminiProvider, 'generate', lambda *a, **k: calls.append('gemini'))
    return calls


def test_local_scan_uses_fresh_validated_preview_and_never_calls_cloud(monkeypatch, tmp_path):
    monkeypatch.setenv('AGRIMIND_ALERT_CLASSIFIER', 'local_scan')
    monkeypatch.setenv('AGRIMIND_AI_PROVIDER', 'openrouter')
    monkeypatch.setenv('OPENROUTER_API_KEY', 'should-not-be-used')
    monkeypatch.setenv('OPENROUTER_VISION_MODEL', 'should-not-be-used')
    path = tmp_path / 'edge-scan.json'
    monkeypatch.setenv('EDGE_SCAN_PATH', str(path))
    scan = _scan(datetime.now(timezone.utc).isoformat(), [
        {'label': 'cow', 'kind': 'animal', 'confidence': .9, 'bbox': [0, 0, 4, 4]},
        {'label': 'cow', 'kind': 'animal', 'confidence': .8, 'bbox': [4, 2, 8, 8]},
        {'label': 'person', 'kind': 'human', 'confidence': .7, 'bbox': [2, 1, 6, 10]},
    ])
    reads, cloud_calls = [], _cloud_call_spies(monkeypatch)

    def read_scan(scan_path):
        reads.append(scan_path)
        return scan

    monkeypatch.setattr(scan_preview, 'read_scan', read_scan)
    assert alerts.configured_vision() is True
    assert alerts.classify_image(_jpeg()) == {'humans': True, 'animals': ['cow']}
    assert reads == [str(path)]
    assert cloud_calls == []


def test_local_scan_rejects_stale_or_missing_preview_closed(monkeypatch, tmp_path):
    monkeypatch.setenv('AGRIMIND_ALERT_CLASSIFIER', 'local_scan')
    monkeypatch.setenv('EDGE_SCAN_PATH', str(tmp_path / 'edge-scan.json'))
    cloud_calls = _cloud_call_spies(monkeypatch)

    monkeypatch.setattr(scan_preview, 'read_scan', lambda _path: _scan(
        (datetime.now(timezone.utc) - timedelta(seconds=6)).isoformat(), []))
    with pytest.raises(RuntimeError, match='vision_unavailable'):
        alerts.classify_image(_jpeg())

    def missing(_path):
        raise FileNotFoundError('preview missing')

    monkeypatch.setattr(scan_preview, 'read_scan', missing)
    with pytest.raises(RuntimeError, match='vision_unavailable'):
        alerts.classify_image(_jpeg())
    assert cloud_calls == []


def test_local_scan_still_validates_supplied_camera_jpeg_before_reading_preview(monkeypatch):
    monkeypatch.setenv('AGRIMIND_ALERT_CLASSIFIER', 'local_scan')
    reads, cloud_calls = [], _cloud_call_spies(monkeypatch)
    monkeypatch.setattr(scan_preview, 'read_scan', lambda path: reads.append(path))
    with pytest.raises(RuntimeError, match='invalid_camera_frame'):
        alerts.classify_image(b'not a jpeg')
    assert reads == []
    assert cloud_calls == []
