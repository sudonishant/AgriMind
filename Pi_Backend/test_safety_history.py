import json

import pytest

from safety_history import SafetyHistoryStore, StorageLimitError


JPEG = b"\xff\xd8\xfflocal-test-image\xff\xd9"
PERSON = {"label": "person", "kind": "human", "confidence": 0.91}


def test_capture_is_pi_local_persistent_and_manually_deletable(tmp_path):
    store = SafetyHistoryStore(tmp_path / "history", max_storage_bytes=4096, min_free_bytes=0)
    capture_id = store.add_capture("2026-11-11T10:00:00Z", [PERSON], JPEG)
    assert (tmp_path / "history" / f"{capture_id}.jpg").read_bytes() == JPEG

    reopened = SafetyHistoryStore(tmp_path / "history", max_storage_bytes=4096, min_free_bytes=0)
    result = reopened.list_captures()
    assert result["source"] == "pi-local"
    assert result["total"] == 1
    assert result["captures"][0] == {
        "capture_id": capture_id,
        "captured_at": "2026-11-11T10:00:00Z",
        "detections": [PERSON],
        "image_bytes": len(JPEG),
        # Optional clip metadata is additive; an image-only capture reports none.
        "has_video": False,
        "video_bytes": 0,
        "video_url": None,
    }
    assert "path" not in json.dumps(result).lower()
    assert "image_base64" not in json.dumps(result)
    assert reopened.image(capture_id) == JPEG

    assert reopened.delete(capture_id) is True
    assert reopened.image(capture_id) is None
    assert reopened.list_captures()["total"] == 0
    assert reopened.delete(capture_id) is False


def test_history_paginates_without_auto_deleting(tmp_path):
    store = SafetyHistoryStore(tmp_path / "history", max_storage_bytes=4096, min_free_bytes=0)
    ids = [store.add_capture(f"2026-11-11T10:00:0{i}Z", [PERSON], JPEG) for i in range(3)]
    first = store.list_captures(limit=2)
    assert first["total"] == 3
    assert first["next_cursor"] is not None
    second = store.list_captures(limit=2, before=first["next_cursor"])
    assert len(first["captures"]) == 2 and len(second["captures"]) == 1
    assert len(list((tmp_path / "history").glob("*.jpg"))) == 3
    assert set(ids) == {row["capture_id"] for row in first["captures"] + second["captures"]}


def test_invalid_image_detection_and_cursor_are_rejected(tmp_path):
    store = SafetyHistoryStore(tmp_path / "history", max_storage_bytes=4096, min_free_bytes=0)
    with pytest.raises(ValueError):
        store.add_capture("2026-11-11T10:00:00Z", [PERSON], b"not jpeg")
    with pytest.raises(ValueError):
        store.add_capture("2026-11-11T10:00:00Z", [{"label": "weird", "kind": "unknown", "confidence": .9}], JPEG)
    with pytest.raises(ValueError):
        store.list_captures(limit=0)
    with pytest.raises(ValueError):
        store.list_captures(before="../../etc/passwd")


def test_full_archive_stops_saving_without_auto_deleting(tmp_path):
    store = SafetyHistoryStore(tmp_path / "history", max_storage_bytes=len(JPEG), min_free_bytes=0)
    first = store.add_capture("2026-11-11T10:00:00Z", [PERSON], JPEG)
    with pytest.raises(StorageLimitError):
        store.add_capture("2026-11-11T10:00:01Z", [PERSON], JPEG)
    assert store.image(first) == JPEG
    assert store.list_captures()["total"] == 1
    assert store.storage_status()["warning"] == "archive_limit_reached"


def test_low_disk_space_stops_new_saves_and_preserves_old_records(tmp_path, monkeypatch):
    store = SafetyHistoryStore(tmp_path / "history", max_storage_bytes=4096, min_free_bytes=100)
    first = store.add_capture("2026-11-11T10:00:00Z", [PERSON], JPEG)
    class Usage:
        free = 50
        total = 4096
        used = 0
    monkeypatch.setattr("safety_history.shutil.disk_usage", lambda _path: Usage())
    with pytest.raises(StorageLimitError):
        store.add_capture("2026-11-11T10:00:01Z", [PERSON], JPEG)
    assert store.image(first) == JPEG
    assert store.storage_status()["warning"] == "low_disk_space"
