"""SQLite persistence for AgriMind audit records.

Database location is configurable with AGRIMIND_DB_PATH; no sample data is seeded,
so empty history is represented honestly instead of as fabricated measurements.
"""
from __future__ import annotations

import os
import sqlite3
from contextlib import contextmanager
from pathlib import Path

_DEFAULT_DB = Path(__file__).resolve().parent / "agrimind.db"


def database_path() -> str:
    return os.environ.get("AGRIMIND_DB_PATH", str(_DEFAULT_DB))


def get_connection() -> sqlite3.Connection:
    path = database_path()
    if path != ":memory:":
        Path(path).expanduser().resolve().parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, timeout=10)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys=ON")
    conn.execute("PRAGMA busy_timeout=10000")
    return conn


@contextmanager
def connection():
    conn = get_connection()
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def init_db() -> None:
    with connection() as conn:
        conn.executescript("""
        CREATE TABLE IF NOT EXISTS readings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            timestamp DATETIME DEFAULT CURRENT_TIMESTAMP,
            moisture_15cm REAL, moisture_30cm REAL, flow_lpm REAL,
            pressure_bar REAL, motor_current_a REAL, voltage_v REAL
        );
        CREATE TABLE IF NOT EXISTS decisions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            timestamp DATETIME DEFAULT CURRENT_TIMESTAMP,
            crop TEXT, moisture_avg REAL, rain_prob INTEGER, status TEXT,
            duration_minutes INTEGER, target_litres INTEGER,
            why_sentence_en TEXT, why_sentence_hi TEXT,
            is_human_unlikely BOOLEAN DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS events (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            timestamp DATETIME DEFAULT CURRENT_TIMESTAMP,
            event_type TEXT, details TEXT, action_taken TEXT,
            duration_seconds INTEGER
        );
        CREATE TABLE IF NOT EXISTS edge_events (
            event_id TEXT PRIMARY KEY,
            pi_id TEXT NOT NULL,
            occurred_at TEXT NOT NULL,
            label TEXT NOT NULL,
            confidence REAL NOT NULL CHECK(confidence >= 0 AND confidence <= 1),
            kind TEXT NOT NULL CHECK(kind IN ('animal', 'human')),
            sound_commanded INTEGER NOT NULL CHECK(sound_commanded IN (0, 1)),
            stored_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );
        CREATE TABLE IF NOT EXISTS images (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            timestamp DATETIME DEFAULT CURRENT_TIMESTAMP,
            crop TEXT, leaf_sample TEXT, diagnosis_en TEXT, diagnosis_hi TEXT,
            confidence_pct REAL, severity_pct REAL, organic_rec TEXT, chemical_rec TEXT
        );
        """)


if __name__ == "__main__":
    init_db()
    print(f"AgriMind database initialized at {database_path()}")
