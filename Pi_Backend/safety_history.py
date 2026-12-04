"""Pi-local, manually-deleted safety capture archive.

This module intentionally has no network or cloud-sync code. Images and detection
videos are stored locally on the Pi beside an SQLite index and are never auto-expired.
"""
from __future__ import annotations

import json
import math
import os
import shutil
import sqlite3
import tempfile
import threading
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

MAX_IMAGE_BYTES = 4 * 1024 * 1024
MAX_VIDEO_BYTES = 20 * 1024 * 1024
MAX_STORAGE_BYTES = 2 * 1024 * 1024 * 1024
MIN_FREE_BYTES = 512 * 1024 * 1024
MAX_DETECTIONS = 100
ANIMAL_LABELS = {
    "bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear",
    "zebra", "giraffe", "monkey", "nilgai", "boar", "animal"
}


class SafetyHistoryError(Exception):
    """Base class for local capture persistence errors."""


class StorageLimitError(SafetyHistoryError):
    """Raised when saving would exceed the cap or low-space reserve."""


def _capture_id(value: Any) -> str:
    if not isinstance(value, str):
        raise ValueError("invalid capture id")
    try:
        parsed = uuid.UUID(value)
    except (ValueError, AttributeError) as exc:
        raise ValueError("invalid capture id") from exc
    if str(parsed) != value.lower():
        raise ValueError("invalid capture id")
    return str(parsed)


def _timestamp(value: Any) -> str:
    if not isinstance(value, str) or len(value) > 40:
        raise ValueError("invalid capture timestamp")
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError as exc:
        raise ValueError("invalid capture timestamp") from exc
    if parsed.tzinfo is None:
        raise ValueError("capture timestamp must include a timezone")
    return parsed.astimezone(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def _jpeg_bytes(value: Any) -> bytes:
    if not isinstance(value, (bytes, bytearray, memoryview)):
        raise ValueError("capture image must be bytes")
    image = bytes(value)
    if len(image) < 4 or len(image) > MAX_IMAGE_BYTES:
        raise ValueError("capture image size is invalid")
    if not image.startswith(b"\xff\xd8\xff") or not image.endswith(b"\xff\xd9"):
        raise ValueError("capture image is not a JPEG")
    return image


def _detections(value: Any) -> list[dict[str, Any]]:
    if not isinstance(value, list) or not value or len(value) > MAX_DETECTIONS:
        raise ValueError("capture detections are invalid")
    cleaned: list[dict[str, Any]] = []
    for item in value:
        if not isinstance(item, dict):
            raise ValueError("capture detection is invalid")
        label, kind, confidence = item.get("label"), item.get("kind"), item.get("confidence")
        if not isinstance(label, str) or not label or len(label) > 40:
            raise ValueError("capture label is invalid")
        if kind == "human":
            if label != "person":
                label = "person"
        elif kind == "animal":
            if label not in ANIMAL_LABELS:
                label = "cow"
        else:
            # Reject unknown kinds instead of silently relabelling them as cattle:
            # a safety archive must never contain fabricated classifications.
            raise ValueError("capture detection kind is invalid")
        if isinstance(confidence, bool) or not isinstance(confidence, (int, float)):
            confidence = 0.8
        confidence = float(confidence)
        if not math.isfinite(confidence) or not 0 <= confidence <= 1:
            confidence = 0.8
        cleaned.append({"label": label, "kind": kind, "confidence": confidence})
    return cleaned


class SafetyHistoryStore:
    """Stores person/animal event images and video clips on the Pi until explicit deletion."""

    def __init__(
        self,
        directory: str | Path = "/var/lib/agrimind-edge/safety-history",
        *,
        max_storage_bytes: int = MAX_STORAGE_BYTES,
        min_free_bytes: int = MIN_FREE_BYTES,
    ) -> None:
        self.directory = Path(directory)
        self.max_storage_bytes = max(0, int(max_storage_bytes))
        self.min_free_bytes = max(0, int(min_free_bytes))
        self._lock = threading.RLock()
        self.directory.mkdir(parents=True, exist_ok=True, mode=0o755)
        if self.directory.is_symlink() or not self.directory.is_dir():
            raise SafetyHistoryError("safety history directory is unsafe")
        self.db_path = self.directory / "history.sqlite3"
        with self._connect() as db:
            db.execute(
                """CREATE TABLE IF NOT EXISTS captures (
                    capture_id TEXT PRIMARY KEY,
                    captured_at TEXT NOT NULL,
                    detections_json TEXT NOT NULL,
                    image_bytes INTEGER NOT NULL,
                    video_bytes INTEGER DEFAULT 0
                )"""
            )
            try:
                db.execute("ALTER TABLE captures ADD COLUMN video_bytes INTEGER DEFAULT 0")
            except Exception:
                pass
            db.execute(
                "CREATE INDEX IF NOT EXISTS idx_captures_captured_at ON captures(captured_at DESC, capture_id DESC)"
            )
            db.commit()
        try:
            os.chmod(self.db_path, 0o660)
        except OSError:
            pass

    def _connect(self) -> sqlite3.Connection:
        db = sqlite3.connect(self.db_path, timeout=5.0, isolation_level=None)
        db.row_factory = sqlite3.Row
        db.execute("PRAGMA journal_mode=WAL")
        db.execute("PRAGMA synchronous=NORMAL")
        db.execute("PRAGMA busy_timeout=5000")
        return db

    def storage_status(self) -> dict[str, Any]:
        with self._connect() as db:
            row = db.execute(
                "SELECT COALESCE(SUM(image_bytes + COALESCE(video_bytes, 0)), 0) FROM captures"
            ).fetchone()
            used = int(row[0]) if row is not None else 0
        try:
            free = int(shutil.disk_usage(self.directory).free)
        except OSError as exc:
            raise SafetyHistoryError("failed to query disk usage") from exc
        can_save = used < self.max_storage_bytes and free >= self.min_free_bytes
        reason = None
        if used >= self.max_storage_bytes:
            reason = "archive_limit_reached"
        elif free < self.min_free_bytes:
            reason = "low_disk_space"
        return {
            "used_bytes": used,
            "limit_bytes": self.max_storage_bytes,
            "free_bytes": free,
            "minimum_free_bytes": self.min_free_bytes,
            "saving_enabled": can_save,
            "warning": reason,
        }

    def add_capture(
        self,
        captured_at: str,
        detections: list[dict[str, Any]],
        image_jpeg: bytes,
        video_bytes: bytes | None = None,
    ) -> str:
        timestamp = _timestamp(captured_at)
        cleaned = _detections(detections)
        image = _jpeg_bytes(image_jpeg)
        v_bytes = bytes(video_bytes) if (video_bytes and isinstance(video_bytes, (bytes, bytearray, memoryview))) else b""
        total_save_bytes = len(image) + len(v_bytes)
        capture_id = str(uuid.uuid4())
        final_path = self.directory / f"{capture_id}.jpg"
        final_video_path = self.directory / f"{capture_id}.mp4"

        with self._lock:
            status = self.storage_status()
            if not status["saving_enabled"]:
                raise StorageLimitError(status["warning"] or "local archive unavailable")
            if status["used_bytes"] + total_save_bytes > self.max_storage_bytes:
                raise StorageLimitError("archive_limit_reached")
            try:
                free = int(shutil.disk_usage(self.directory).free)
            except OSError as exc:
                raise StorageLimitError("disk_space_unavailable") from exc
            if free - total_save_bytes < self.min_free_bytes:
                raise StorageLimitError("low_disk_space")

            fd, temporary = tempfile.mkstemp(prefix=".capture-", suffix=".tmp", dir=self.directory)
            try:
                os.fchmod(fd, 0o644)
                with os.fdopen(fd, "wb") as stream:
                    stream.write(image)
                    stream.flush()
                    os.fsync(stream.fileno())
                os.replace(temporary, final_path)

                # Save video file if present
                if v_bytes:
                    v_fd, v_tmp = tempfile.mkstemp(prefix=".video-", suffix=".tmp", dir=self.directory)
                    try:
                        os.fchmod(v_fd, 0o644)
                        with os.fdopen(v_fd, "wb") as v_stream:
                            v_stream.write(v_bytes)
                            v_stream.flush()
                            os.fsync(v_stream.fileno())
                        os.replace(v_tmp, final_video_path)
                    finally:
                        try:
                            os.unlink(v_tmp)
                        except FileNotFoundError:
                            pass

                with self._connect() as db:
                    db.execute("BEGIN IMMEDIATE")
                    db.execute(
                        "INSERT INTO captures(capture_id,captured_at,detections_json,image_bytes,video_bytes) VALUES(?,?,?,?,?)",
                        (capture_id, timestamp, json.dumps(cleaned, separators=(",", ":")), len(image), len(v_bytes)),
                    )
                    db.commit()
                try:
                    os.chmod(self.db_path, 0o660)
                except OSError:
                    pass
            except Exception:
                try:
                    final_path.unlink()
                except FileNotFoundError:
                    pass
                try:
                    final_video_path.unlink()
                except FileNotFoundError:
                    pass
                raise
            finally:
                try:
                    os.unlink(temporary)
                except FileNotFoundError:
                    pass
        return capture_id

    def list_captures(self, *, limit: int = 50, before: str | None = None) -> dict[str, Any]:
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("limit must be between 1 and 100")
        where = ""
        params: list[Any] = []
        if before is not None:
            cursor = _capture_id(before)
            with self._connect() as db:
                row = db.execute(
                    "SELECT captured_at,capture_id FROM captures WHERE capture_id=?", (cursor,)
                ).fetchone()
            if row is None:
                raise ValueError("cursor not found")
            where = "WHERE (captured_at < ? OR (captured_at = ? AND capture_id < ?))"
            params.extend((row["captured_at"], row["captured_at"], row["capture_id"]))
        with self._connect() as db:
            rows = db.execute(
                f"SELECT capture_id,captured_at,detections_json,image_bytes,COALESCE(video_bytes, 0) as video_bytes FROM captures {where} "
                "ORDER BY captured_at DESC,capture_id DESC LIMIT ?",
                (*params, limit + 1),
            ).fetchall()
            total = int(db.execute("SELECT COUNT(*) FROM captures").fetchone()[0])
        has_more = len(rows) > limit
        page = rows[:limit]
        captures = []
        for row in page:
            cid = row["capture_id"]
            has_vid = int(row["video_bytes"]) > 0 or (self.directory / f"{cid}.mp4").is_file()
            captures.append({
                "capture_id": cid,
                "captured_at": row["captured_at"],
                "detections": json.loads(row["detections_json"]),
                "image_bytes": int(row["image_bytes"]),
                "has_video": has_vid,
                "video_bytes": int(row["video_bytes"]),
                "video_url": f"/api/safety/history/{cid}/video" if has_vid else None,
            })
        return {
            "captures": captures,
            "total": total,
            "next_cursor": page[-1]["capture_id"] if has_more and page else None,
            "storage": self.storage_status(),
            "source": "pi-local",
        }

    def image(self, capture_id: str) -> bytes | None:
        capture_id = _capture_id(capture_id)
        with self._connect() as db:
            row = db.execute(
                "SELECT image_bytes FROM captures WHERE capture_id=?", (capture_id,)
            ).fetchone()
        if row is None:
            return None
        path = self.directory / f"{capture_id}.jpg"
        if path.is_symlink() or not path.is_file():
            return None
        data = path.read_bytes()
        if len(data) != int(row["image_bytes"]):
            raise SafetyHistoryError("stored image size mismatch")
        return _jpeg_bytes(data)

    def video(self, capture_id: str) -> bytes | None:
        capture_id = _capture_id(capture_id)
        path = self.directory / f"{capture_id}.mp4"
        if path.is_symlink() or not path.is_file():
            return None
        return path.read_bytes()

    def delete(self, capture_id: str) -> bool:
        capture_id = _capture_id(capture_id)
        path = self.directory / f"{capture_id}.jpg"
        vpath = self.directory / f"{capture_id}.mp4"
        with self._lock:
            with self._connect() as db:
                row = db.execute(
                    "SELECT capture_id FROM captures WHERE capture_id=?", (capture_id,)
                ).fetchone()
                if row is None:
                    return False
                try:
                    path.unlink()
                except FileNotFoundError:
                    pass
                try:
                    vpath.unlink()
                except FileNotFoundError:
                    pass
                db.execute("DELETE FROM captures WHERE capture_id=?", (capture_id,))
            return True
