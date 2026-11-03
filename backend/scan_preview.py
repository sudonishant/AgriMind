"""Single-file latest annotated preview persistence and validation (no history)."""
from __future__ import annotations

import base64
import binascii
import json
import os
import tempfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import cv2
import numpy as np

MAX_AGE_SECONDS = 30
MAX_IMAGE_BYTES = 1024 * 1024
MAX_WIDTH = 960


def parse_utc(value: Any) -> datetime:
    if not isinstance(value, str) or len(value) > 40:
        raise ValueError("invalid timestamp")
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        raise ValueError("timestamp must include timezone")
    return parsed.astimezone(timezone.utc)


def annotate_and_store(frame: np.ndarray, detections: list[dict[str, Any]], path: str | Path,
                       captured_at: str, model: str = "YOLOX-Nano") -> dict[str, Any]:
    """Draw real detections onto the captured frame and atomically replace scan.json."""
    if frame is None or not isinstance(frame, np.ndarray) or frame.ndim != 3:
        raise ValueError("invalid camera frame")
    original_h, original_w = frame.shape[:2]
    scale = min(1.0, MAX_WIDTH / float(original_w))
    width, height = max(1, round(original_w * scale)), max(1, round(original_h * scale))
    preview = cv2.resize(frame, (width, height), interpolation=cv2.INTER_AREA) if scale < 1 else frame.copy()
    visible = []
    for det in detections:
        label, kind, confidence, bbox = det.get("label"), det.get("kind"), det.get("confidence"), det.get("bbox")
        if not isinstance(label, str) or kind not in ("animal", "human") or not isinstance(confidence, (int, float)) or not 0 <= confidence <= 1:
            continue
        if not isinstance(bbox, (list, tuple)) or len(bbox) != 4:
            continue
        x1, y1, x2, y2 = [int(round(float(v) * scale)) for v in bbox]
        x1, x2 = max(0, min(width - 1, x1)), max(0, min(width - 1, x2))
        y1, y2 = max(0, min(height - 1, y1)), max(0, min(height - 1, y2))
        if x2 <= x1 or y2 <= y1:
            continue
        color = (0, 200, 0) if kind == "animal" else (0, 165, 255)
        caption = f"{label} {float(confidence):.2f}"
        cv2.rectangle(preview, (x1, y1), (x2, y2), color, 2)
        cv2.putText(preview, caption, (x1, max(18, y1 - 6)), cv2.FONT_HERSHEY_SIMPLEX, 0.5, color, 2, cv2.LINE_AA)
        visible.append({"label": label, "kind": kind, "confidence": float(confidence), "bbox": [x1, y1, x2, y2]})
    ok, encoded = cv2.imencode(".jpg", preview, [cv2.IMWRITE_JPEG_QUALITY, 80])
    if not ok or len(encoded) > MAX_IMAGE_BYTES:
        raise ValueError("annotated JPEG exceeds size limit")
    value = {"available": True, "source": "pi-local-opencv", "captured_at": captured_at,
             "model": model, "frame_width": width, "frame_height": height,
             "image_base64": base64.b64encode(encoded.tobytes()).decode("ascii"), "detections": visible}
    # Validate before replacing the last known-good file.
    validate_scan(value, max_image_bytes=MAX_IMAGE_BYTES)
    target = Path(path)
    target.parent.mkdir(parents=True, exist_ok=True)
    fd, temp_name = tempfile.mkstemp(prefix=".scan-", suffix=".tmp", dir=str(target.parent))
    try:
        os.fchmod(fd, 0o640)
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(value, stream, separators=(",", ":"))
            stream.flush()
            if stream.tell() > 1024 * 1024:
                raise ValueError("scan JSON response exceeds one-megabyte limit")
            os.fsync(stream.fileno())
        os.replace(temp_name, target)
    finally:
        try:
            os.unlink(temp_name)
        except FileNotFoundError:
            pass
    return value


def validate_scan(value: Any, *, max_image_bytes: int = MAX_IMAGE_BYTES, now: datetime | None = None) -> dict[str, Any]:
    required = {"available", "source", "captured_at", "model", "frame_width", "frame_height", "image_base64", "detections"}
    if not isinstance(value, dict) or set(value) != required or value["available"] is not True or value["source"] != "pi-local-opencv" or value["model"] != "YOLOX-Nano":
        raise ValueError("malformed scan metadata")
    captured = parse_utc(value["captured_at"])
    age = ((now or datetime.now(timezone.utc)) - captured).total_seconds()
    if age < -5 or age > MAX_AGE_SECONDS:
        raise ValueError("stale scan")
    width, height = value["frame_width"], value["frame_height"]
    if type(width) is not int or type(height) is not int or not (1 <= width <= MAX_WIDTH and 1 <= height <= 4320):
        raise ValueError("invalid frame dimensions")
    encoded = value["image_base64"]
    if not isinstance(encoded, str) or len(encoded) > ((max_image_bytes + 2) // 3) * 4 + 4:
        raise ValueError("invalid JPEG size")
    try:
        jpeg = base64.b64decode(encoded, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise ValueError("invalid JPEG encoding") from exc
    if len(jpeg) > max_image_bytes or len(jpeg) < 4 or not jpeg.startswith(b"\xff\xd8\xff") or not jpeg.endswith(b"\xff\xd9"):
        raise ValueError("invalid JPEG")
    image = cv2.imdecode(np.frombuffer(jpeg, np.uint8), cv2.IMREAD_COLOR)
    if image is None or image.shape[1] != width or image.shape[0] != height:
        raise ValueError("JPEG dimensions mismatch")
    detections = value["detections"]
    if not isinstance(detections, list) or len(detections) > 100:
        raise ValueError("invalid detections")
    for item in detections:
        if not isinstance(item, dict) or set(item) != {"label", "kind", "confidence", "bbox"}:
            raise ValueError("invalid detection")
        if not isinstance(item["label"], str) or not item["label"] or item["kind"] not in ("animal", "human"):
            raise ValueError("invalid detection label")
        confidence, box = item["confidence"], item["bbox"]
        if not isinstance(confidence, (int, float)) or not 0 <= confidence <= 1 or not isinstance(box, list) or len(box) != 4 or any(type(v) is not int for v in box):
            raise ValueError("invalid detection geometry")
        x1, y1, x2, y2 = box
        if not (0 <= x1 < x2 <= width and 0 <= y1 < y2 <= height):
            raise ValueError("detection outside preview")
    return value


def read_scan(path: str | Path, *, now: datetime | None = None) -> dict[str, Any]:
    data = Path(path).read_bytes()
    if len(data) > 1024 * 1024:
        raise ValueError("scan JSON too large")
    return validate_scan(json.loads(data), now=now)
