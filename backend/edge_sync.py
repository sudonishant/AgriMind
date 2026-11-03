"""Durable, idempotent persistence for events uploaded by offline Pi detectors.

This module only stores and reads event metadata. It does not perform inference,
control actuators, or send alerts.
"""
from __future__ import annotations

import math
import sqlite3
import uuid
from datetime import datetime, timezone
from typing import Any

from database import connection

EXPECTED_FIELDS = {"event_id", "pi_id", "occurred_at", "label", "confidence", "kind", "sound_commanded"}
MAX_BODY_BYTES = 4096
MAX_PI_ID_LENGTH = 128
MAX_LABEL_LENGTH = 120


class EventValidationError(ValueError):
    """The submitted event does not match the edge upload contract."""


class EventConflictError(ValueError):
    """An event ID was previously stored with a different canonical payload."""


def normalize_event(payload: Any) -> dict[str, Any]:
    if not isinstance(payload, dict) or set(payload) != EXPECTED_FIELDS:
        raise EventValidationError("Expected exactly the required event fields")

    raw_id = payload["event_id"]
    if not isinstance(raw_id, str):
        raise EventValidationError("event_id must be a UUID string")
    try:
        event_id = str(uuid.UUID(raw_id))
    except (ValueError, AttributeError):
        raise EventValidationError("event_id must be a UUID string") from None

    pi_id = payload["pi_id"]
    if not isinstance(pi_id, str) or not (1 <= len(pi_id) <= MAX_PI_ID_LENGTH) or not pi_id.strip():
        raise EventValidationError("pi_id must be a non-empty bounded string")

    occurred_at_raw = payload["occurred_at"]
    if not isinstance(occurred_at_raw, str) or len(occurred_at_raw) > 64:
        raise EventValidationError("occurred_at must be an ISO UTC timestamp")
    try:
        parsed = datetime.fromisoformat(occurred_at_raw[:-1] + "+00:00" if occurred_at_raw.endswith("Z") else occurred_at_raw)
    except ValueError:
        raise EventValidationError("occurred_at must be an ISO UTC timestamp") from None
    if parsed.tzinfo is None or parsed.utcoffset() is None or parsed.utcoffset().total_seconds() != 0:
        raise EventValidationError("occurred_at must include a UTC timezone")
    occurred_at = parsed.astimezone(timezone.utc).isoformat(timespec="microseconds").replace("+00:00", "Z")

    label = payload["label"]
    if not isinstance(label, str) or not (1 <= len(label) <= MAX_LABEL_LENGTH) or not label.strip():
        raise EventValidationError("label must be a non-empty bounded string")

    confidence = payload["confidence"]
    if isinstance(confidence, bool) or not isinstance(confidence, (float, int)):
        raise EventValidationError("confidence must be a finite number from 0 to 1")
    confidence = float(confidence)
    if not math.isfinite(confidence) or not 0 <= confidence <= 1:
        raise EventValidationError("confidence must be a finite number from 0 to 1")

    kind = payload["kind"]
    if kind not in ("animal", "human") or not isinstance(kind, str):
        raise EventValidationError("kind must be animal or human")
    sound_commanded = payload["sound_commanded"]
    if not isinstance(sound_commanded, bool):
        raise EventValidationError("sound_commanded must be a boolean")
    return {"event_id": event_id, "pi_id": pi_id, "occurred_at": occurred_at,
            "label": label, "confidence": confidence, "kind": kind,
            "sound_commanded": sound_commanded}


def init_edge_events_table() -> None:
    with connection() as conn:
        conn.execute("""CREATE TABLE IF NOT EXISTS edge_events (
            event_id TEXT PRIMARY KEY,
            pi_id TEXT NOT NULL,
            occurred_at TEXT NOT NULL,
            label TEXT NOT NULL,
            confidence REAL NOT NULL CHECK(confidence >= 0 AND confidence <= 1),
            kind TEXT NOT NULL CHECK(kind IN ('animal', 'human')),
            sound_commanded INTEGER NOT NULL CHECK(sound_commanded IN (0, 1)),
            stored_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        )""")


def store_event(event: dict[str, Any]) -> str:
    """Insert the event or return duplicate only when all canonical fields match."""
    with connection() as conn:
        inserted = conn.execute("INSERT INTO edge_events (event_id, pi_id, occurred_at, label, confidence, kind, sound_commanded) VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT(event_id) DO NOTHING",
                                (event["event_id"], event["pi_id"], event["occurred_at"], event["label"],
                                 event["confidence"], event["kind"], int(event["sound_commanded"])))
        if inserted.rowcount == 1:
            return "stored"
        existing = conn.execute("SELECT event_id, pi_id, occurred_at, label, confidence, kind, sound_commanded FROM edge_events WHERE event_id = ?",
                                (event["event_id"],)).fetchone()
        old = dict(existing)
        old["sound_commanded"] = bool(old["sound_commanded"])
        candidate = dict(event)
        candidate["sound_commanded"] = bool(candidate["sound_commanded"])
        if old != candidate:
            raise EventConflictError("event_id is already stored with a different payload")
        return "duplicate"


def list_events(limit: int = 100) -> list[dict[str, Any]]:
    with connection() as conn:
        rows = conn.execute("SELECT event_id, pi_id, occurred_at, label, confidence, kind, sound_commanded FROM edge_events ORDER BY occurred_at DESC, event_id LIMIT ?", (limit,)).fetchall()
    return [{**dict(row), "sound_commanded": bool(row["sound_commanded"]), "source": "edge"} for row in rows]
