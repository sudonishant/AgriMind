import base64
import datetime as dt
import json
from unittest.mock import patch

import agrimind_pi

JPEG = b'\xff\xd8\xfftest-frame\xff\xd9'


def payload(seconds_ago=0):
    return {
        'available': True,
        'source': 'pi-local-opencv',
        'captured_at': (dt.datetime.now(dt.timezone.utc) - dt.timedelta(seconds=seconds_ago)).isoformat(),
        'image_base64': base64.b64encode(JPEG).decode('ascii'),
    }


def test_recent_preview_is_read_without_opening_camera(tmp_path):
    p = tmp_path / 'scan.json'
    p.write_text(json.dumps(payload()))
    assert agrimind_pi.read_shared_preview(str(p)) == JPEG
    with patch.object(agrimind_pi, 'read_shared_preview', return_value=JPEG), patch.object(agrimind_pi.subprocess, 'run') as run:
        assert agrimind_pi.read_camera_frame() == JPEG
        run.assert_not_called()


def test_stale_invalid_and_symlink_previews_are_rejected(tmp_path):
    p = tmp_path / 'scan.json'
    p.write_text(json.dumps(payload(seconds_ago=30)))
    assert agrimind_pi.read_shared_preview(str(p)) is None
    for change in ({'captured_at': 42}, {'image_base64': 'not-valid!!!'}, {'source': 'other'}, {'available': False}):
        data = payload()
        data.update(change)
        p.write_text(json.dumps(data))
        assert agrimind_pi.read_shared_preview(str(p)) is None
    p.write_text(json.dumps(payload()))
    symlink = tmp_path / 'link'
    symlink.symlink_to(p)
    assert agrimind_pi.read_shared_preview(str(symlink)) is None
    p.write_bytes(b'x' * (agrimind_pi.SHARED_PREVIEW_MAX_BYTES + 1))
    assert agrimind_pi.read_shared_preview(str(p)) is None


def test_missing_preview_falls_back_to_direct_camera():
    def capture(args, **kw):
        kw['stdout'].write(JPEG)
    with patch.object(agrimind_pi, 'read_shared_preview', return_value=None), patch.object(agrimind_pi.subprocess, 'run', side_effect=capture) as run:
        assert agrimind_pi.read_camera_frame('/dev/video0') == JPEG
        assert run.call_args.args[0][0] == 'v4l2-ctl'


def test_status_reports_only_fresh_supported_detection_labels_without_unlocking_pump(tmp_path):
    p = tmp_path / 'scan.json'
    data = payload()
    data['model'] = 'YOLOX-Nano'
    data['detections'] = [
        {'label': 'person', 'kind': 'human', 'confidence': .99},
        {'label': 'cow', 'kind': 'animal', 'confidence': .8},
        {'label': 'cow', 'kind': 'animal', 'confidence': .7},
        {'label': 'tiger', 'kind': 'animal', 'confidence': .9},
        {'label': 'dog', 'kind': 'human', 'confidence': .9},
    ]
    p.write_text(json.dumps(data))
    scan = agrimind_pi.read_shared_scan(str(p))
    assert scan['detections'] == ['person', 'cow']
    with patch.object(agrimind_pi, 'read_shared_scan', return_value=scan):
        status = agrimind_pi.AgriMindState('token', 'test').status()
    assert status['camera'] == {'connected': True, 'detection_available': True, 'detections': ['person', 'cow']}
    assert status['safety']['latched'] is True and status['safety']['interlocks_ok'] is False
    assert status['hardware']['pump_output_verified'] is False and status['pump']['state_known'] is False
    data['captured_at'] = (dt.datetime.now(dt.timezone.utc) - dt.timedelta(seconds=30)).isoformat()
    p.write_text(json.dumps(data))
    assert agrimind_pi.read_shared_scan(str(p)) is None
    with patch.object(agrimind_pi, 'read_shared_scan', return_value=None):
        status = agrimind_pi.AgriMindState('token', 'test').status()
    assert status['camera'] == {'connected': False, 'detection_available': False, 'detections': []}
