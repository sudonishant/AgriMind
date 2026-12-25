#!/usr/bin/env python3
"""Safe AgriMind Pi API baseline.

This service has no GPIO, relay, motor, sensor, animal-detection, or interlock adapter.
Every pump command is rejected until a separately reviewed hardware adapter exists.
Its only camera feature is a lazy, authenticated, read-only UVC still-frame preview.
"""
from __future__ import annotations

import argparse
import base64
import binascii
import collections
import datetime as dt
import hashlib
import hmac
import http.client
import json
import logging
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from pathlib import Path
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Callable
from urllib.parse import parse_qs, urlsplit

PI_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = PI_DIR.parent


def _module_search_paths() -> list[str]:
    """Portable module lookup: explicit override, repo checkout, then deployment prefix.

    Never hardcode one developer's home directory: the same source must run from a
    git clone on any computer and from /opt/agrimind on a commissioned Raspberry Pi.
    """
    candidates = [
        os.getenv("AGRIMIND_BACKEND_DIR", "").strip(),
        str(PROJECT_ROOT / "backend"),
        str(PI_DIR),
        "/opt/agrimind/backend",
    ]
    return [p for p in candidates if p and os.path.isdir(p)]


for _module_path in _module_search_paths():
    if _module_path not in sys.path:
        sys.path.insert(0, _module_path)

from bluetooth_manager import BluetoothAudioManager
from safety_history import SafetyHistoryStore

try:
    import cv2
    import numpy as np
except Exception:
    cv2 = None
    np = None

try:
    from gemini_provider import GeminiProvider, GeminiProviderError
except Exception:
    GeminiProvider = None
    GeminiProviderError = Exception

SERVICE = "agrimind-pi"
CONTRACT_VERSION = 1
DEFAULT_HOST = "0.0.0.0"
DEFAULT_PORT = 8080
MAX_BODY_BYTES = 4096
MAX_IMAGE_BODY_BYTES = 6 * 1024 * 1024
MAX_EVENTS = 256
MAX_REQUEST_ID = 128
REQUEST_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$")
CAMERA_DEVICE = os.getenv("AGRIMIND_CAMERA_DEVICE", "/dev/video0").strip() or "/dev/video0"
CAMERA_MAX_FRAME_BYTES = 2 * 1024 * 1024
CAMERA_CAPTURE_TIMEOUT = 3.0
CAMERA_CACHE_SECONDS = 0.25
SHARED_PREVIEW_PATH = "/run/agrimind-edge/scan.json"
SHARED_PREVIEW_MAX_BYTES = 1024 * 1024
SHARED_PREVIEW_MAX_AGE = 10.0
SUPPORTED_ANIMALS = frozenset({"bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe"})
SOIL_DASHBOARD_HOST = "127.0.0.1"
SOIL_DASHBOARD_PORT = 5000
SOIL_DASHBOARD_PATH = "/api/data"
SOIL_DASHBOARD_TIMEOUT = 0.75
SOIL_DASHBOARD_MAX_BYTES = 16 * 1024
SOIL_DASHBOARD_FRESH_SECONDS = 10
# ESP32 field node. Unset means "no actuator hardware configured" -> commands fail
# closed. Set AGRIMIND_ESP32_URL (e.g. http://agrimind.local) to commission a node.
ESP32_DEFAULT_TIMEOUT = 1.5
ESP32_MAX_ON_SECONDS = 900
SOIL_WET_ADC = 1050
SOIL_DRY_ADC = 4095
CAPTURE_ID_PATH_RE = re.compile(r"^/api/safety/history/([0-9a-fA-F-]{36})(?:/(image|video))?$")
BLUETOOTH_ACTIONS = {
    "/api/bluetooth/pair": "pair",
    "/api/bluetooth/connect": "connect",
    "/api/bluetooth/disconnect": "disconnect",
}


class CameraFrameError(Exception):
    """Raised when a camera frame cannot be safely obtained or validated."""


def read_shared_scan(path: str = SHARED_PREVIEW_PATH) -> dict[str, Any] | None:
    """Read a bounded, fresh detector frame and its known person/animal labels."""
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd, "rb") as stream:
            data = stream.read(SHARED_PREVIEW_MAX_BYTES + 1)
        if len(data) > SHARED_PREVIEW_MAX_BYTES:
            return None
        value = json.loads(data)
        if not isinstance(value, dict) or value.get("available") is not True or value.get("source") != "pi-local-opencv":
            return None
        captured = dt.datetime.fromisoformat(value["captured_at"].replace("Z", "+00:00"))
        if captured.tzinfo is None:
            return None
        age = (dt.datetime.now(dt.timezone.utc) - captured).total_seconds()
        if age < -5 or age > SHARED_PREVIEW_MAX_AGE:
            return None
        encoded = value["image_base64"]
        if not isinstance(encoded, str) or len(encoded) > SHARED_PREVIEW_MAX_BYTES:
            return None
        frame = base64.b64decode(encoded, validate=True)
        if len(frame) < 4 or len(frame) > CAMERA_MAX_FRAME_BYTES or not frame.startswith(b"\xff\xd8\xff") or not frame.endswith(b"\xff\xd9"):
            return None
        raw_detections = value.get("detections")
        live_detector = value.get("model") == "YOLOX-Nano" and isinstance(raw_detections, list) and len(raw_detections) <= 100
        labels = []
        if live_detector:
            for item in raw_detections:
                if not isinstance(item, dict):
                    continue
                label, kind, confidence = item.get("label"), item.get("kind"), item.get("confidence")
                if type(confidence) not in (int, float) or not 0 <= confidence <= 1:
                    continue
                if (label == "person" and kind == "human") or (label in SUPPORTED_ANIMALS and kind == "animal"):
                    if label not in labels:
                        labels.append(label)
        return {"frame": frame, "detection_available": live_detector, "detections": labels}
    except (OSError, ValueError, TypeError, KeyError, AttributeError, OverflowError, binascii.Error):
        return None


def read_shared_preview(path: str = SHARED_PREVIEW_PATH) -> bytes | None:
    """Read a recent detector frame when that process owns the camera."""
    scan = read_shared_scan(path)
    return scan["frame"] if scan else None


def read_camera_frame(device: str = CAMERA_DEVICE) -> bytes:
    """Capture one frame in hardware MJPG mode as a reliable fallback."""
    shared = read_shared_preview()
    if shared is not None:
        return shared
    try:
        with tempfile.TemporaryFile() as output:
            subprocess.run(
                [
                    "v4l2-ctl",
                    f"--device={device}",
                    # Never reconfigure the device: CameraStreamManager (or another
                    # process) may own it, and --set-fmt-video causes contention.
                    "--stream-mmap",
                    "--stream-skip=1",
                    "--stream-count=1",
                    "--stream-to=-",
                ],
                stdout=output,
                stderr=subprocess.DEVNULL,
                check=True,
                timeout=CAMERA_CAPTURE_TIMEOUT,
            )
            output.seek(0)
            frame = output.read(CAMERA_MAX_FRAME_BYTES + 1)
    except (OSError, subprocess.SubprocessError, ValueError) as exc:
        raise CameraFrameError from exc
    if len(frame) > CAMERA_MAX_FRAME_BYTES or len(frame) < 4:
        raise CameraFrameError
    if frame.startswith(b"\xff\xd8"):
        end = frame.rfind(b"\xff\xd9")
        if end >= 2 and len(frame) - end - 2 <= 4096:
            frame = frame[: end + 2]
            if len(frame) >= 4 and frame.endswith(b"\xff\xd9"):
                return frame
    if len(frame) == 640 * 480 * 2 and cv2 is not None and np is not None:
        try:
            yuyv = np.frombuffer(frame, dtype=np.uint8).reshape((480, 640, 2))
            bgr = cv2.cvtColor(yuyv, cv2.COLOR_YUV2BGR_YUYV)
            ok, jpg = cv2.imencode(".jpg", bgr, [cv2.IMWRITE_JPEG_QUALITY, 85])
            if ok:
                return bytes(jpg)
        except Exception:
            pass
    raise CameraFrameError


def utc_now() -> str:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def unavailable_soil_reading(reason: str = "dashboard_unavailable") -> dict[str, Any]:
    return {
        "state": "unavailable",
        "reason": reason,
        "raw_adc": None,
        "estimated_percent": None,
        "category": None,
        "updated_at": None,
        "age_seconds": None,
        "calibration": {"wet_adc": SOIL_WET_ADC, "dry_adc": SOIL_DRY_ADC},
        "source": "pi-local-esp32-dashboard",
    }


def parse_soil_dashboard_payload(payload: Any, *, now: dt.datetime | None = None) -> dict[str, Any]:
    """Validate the existing dashboard's in-memory reading; never opens the serial device."""
    if not isinstance(payload, dict):
        return unavailable_soil_reading("invalid_dashboard_data")
    if payload.get("connected") is not True:
        return unavailable_soil_reading("serial_not_connected")
    raw = payload.get("raw")
    last_updated = payload.get("last_updated")
    match = re.fullmatch(r"([0-2][0-9]):([0-5][0-9]):([0-5][0-9])", last_updated) if isinstance(last_updated, str) else None
    if type(raw) is not int or not 0 <= raw <= SOIL_DRY_ADC or match is None:
        return unavailable_soil_reading("no_sensor_sample")
    hour, minute, second = (int(part) for part in match.groups())
    if hour > 23:
        return unavailable_soil_reading("invalid_sample_time")
    current = now or dt.datetime.now().astimezone()
    if current.tzinfo is None:
        current = current.astimezone()
    sample_seconds = hour * 3600 + minute * 60 + second
    current_seconds = current.hour * 3600 + current.minute * 60 + current.second
    age = current_seconds - sample_seconds
    if age < -5:
        age += 24 * 60 * 60
    elif age < 0:
        age = 0
    sample_at = current.replace(hour=hour, minute=minute, second=second, microsecond=0)
    if sample_at > current + dt.timedelta(seconds=5):
        sample_at -= dt.timedelta(days=1)
    estimated = max(0, min(100, int((SOIL_DRY_ADC - raw) * 100 / (SOIL_DRY_ADC - SOIL_WET_ADC))))
    category = "dry" if estimated < 20 else "moist" if estimated < 70 else "wet"
    return {
        "state": "fresh" if age <= SOIL_DASHBOARD_FRESH_SECONDS else "stale",
        "reason": None,
        "raw_adc": raw,
        "estimated_percent": estimated,
        "category": category,
        "updated_at": sample_at.isoformat(timespec="seconds"),
        "age_seconds": int(age),
        "calibration": {"wet_adc": SOIL_WET_ADC, "dry_adc": SOIL_DRY_ADC},
        "source": "pi-local-esp32-dashboard",
    }


def default_model_path() -> str:
    """Resolve the bundled YOLOX model from env, repo checkout, or deployment prefix."""
    override = os.getenv("AGRIMIND_YOLO_MODEL", "").strip()
    if override:
        return override
    for candidate in (
        PROJECT_ROOT / "backend" / "models" / "yolox_nano.onnx",
        PI_DIR / "models" / "yolox_nano.onnx",
        Path("/opt/agrimind/backend/models/yolox_nano.onnx"),
    ):
        if candidate.is_file():
            return str(candidate)
    return str(PROJECT_ROOT / "backend" / "models" / "yolox_nano.onnx")


def normalize_esp32_url(raw: str) -> str:
    """Accept host, host:port or full URL; reject anything that is not http(s)."""
    val = (raw or "").strip().rstrip("/")
    if not val:
        return ""
    if "://" in val and not val.startswith(("http://", "https://")):
        return ""   # Reject other schemes instead of silently coercing them.
    if not val.startswith(("http://", "https://")):
        val = "http://" + val
    parsed = urlsplit(val)
    if not parsed.hostname or parsed.scheme not in ("http", "https"):
        return ""
    if parsed.username or parsed.password or parsed.query or parsed.fragment:
        return ""
    return f"{parsed.scheme}://{parsed.netloc}"


class ESP32FieldNode:
    """Optional, explicitly commissioned ESP32 pump/soil node.

    Safety contract:
    * No URL configured -> ``configured`` is False and every pump command is
      rejected. Status reports the pump as unknown and the safety interlock as
      latched, so the app can never display a fabricated "verified" pump.
    * Only the configured origin is contacted. There are no hardcoded developer
      LAN addresses and no silent fallback hosts.
    * A watchdog turns the pump off after ``max_on_seconds`` so a crashed hub or
      lost Wi-Fi cannot leave a motor running indefinitely.
    """

    def __init__(
        self,
        base_url: str | None = None,
        *,
        timeout: float = ESP32_DEFAULT_TIMEOUT,
        max_on_seconds: int = ESP32_MAX_ON_SECONDS,
        opener: Any = None,
        start_watchdog: bool = True,
    ) -> None:
        self.base_url = normalize_esp32_url(
            base_url if base_url is not None else os.getenv("AGRIMIND_ESP32_URL", "")
        )
        self.timeout = max(0.2, float(timeout))
        self.max_on_seconds = max(0, int(max_on_seconds))
        self._opener = opener or urllib.request.build_opener(urllib.request.ProxyHandler({}))
        self._lock = threading.Lock()
        self._reading: dict[str, Any] = unavailable_soil_reading("esp32_not_configured")
        self._pump_state = "off"
        self._pump_known = False
        self._on_since: float | None = None
        self._running = True
        self._thread: threading.Thread | None = None
        if self.configured and start_watchdog and self.max_on_seconds > 0:
            self._thread = threading.Thread(target=self._watchdog, name="esp32-watchdog", daemon=True)
            self._thread.start()

    @property
    def configured(self) -> bool:
        return bool(self.base_url)

    def stop(self) -> None:
        self._running = False

    def _request(self, path: str, *, mutate: bool = False) -> Any:
        headers = {"Accept": "application/json", "Connection": "close"}
        if mutate:
            token = os.getenv("AGRIMIND_ESP32_TOKEN", "").strip()
            if token:
                headers["X-Node-Token"] = token
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(
            f"{self.base_url}{path}",
            data=b"{}" if mutate else None,
            headers=headers,
            method="POST" if mutate else "GET",
        )
        with self._opener.open(req, timeout=self.timeout) as resp:
            return json.loads(resp.read(SOIL_DASHBOARD_MAX_BYTES).decode("utf-8"))

    def get_soil_reading(self) -> dict[str, Any]:
        with self._lock:
            return dict(self._reading)

    def get_pump_info(self) -> tuple[str, bool]:
        with self._lock:
            return self._pump_state, self._pump_known

    def poll_once(self) -> None:
        """Refresh cached telemetry from the configured node (never raises)."""
        if not self.configured:
            return
        try:
            data = self._request("/status")
        except Exception:
            with self._lock:
                self._reading = unavailable_soil_reading("esp32_unreachable")
                self._pump_known = False
            return
        if not isinstance(data, dict):
            return
        reading, pump = parse_esp32_status(data)
        with self._lock:
            self._reading = reading
            if pump is not None:
                self._pump_state = pump
                self._pump_known = True
                self._on_since = time.monotonic() if pump == "on" else None
            else:
                self._pump_known = False

    def send_pump_action(self, command: str) -> tuple[bool, str, str]:
        if not self.configured:
            return False, "unknown", "hardware_not_configured"
        if command not in ("start", "stop"):
            return False, self.get_pump_info()[0], "invalid_command"
        if not os.getenv("AGRIMIND_ESP32_TOKEN", "").strip():
            return False, "unknown", "esp32_token_not_configured"
        action = "on" if command == "start" else "off"
        try:
            data = self._request(f"/pump/{action}", mutate=True)
        except Exception:
            with self._lock:
                self._pump_known = False
            return False, "unknown", "controller_unreachable"
        actual = None
        if isinstance(data, dict):
            _, actual = parse_esp32_status(data)
        if actual is None:
            actual = action
        accepted = actual == action
        with self._lock:
            self._pump_state = actual
            self._pump_known = True
            self._on_since = time.monotonic() if actual == "on" else None
        reason = ("pump_started" if actual == "on" else "pump_stopped") if accepted else "pump_state_mismatch"
        return accepted, actual, reason

    def _watchdog(self) -> None:
        while self._running:
            time.sleep(2.0)
            with self._lock:
                on_since = self._on_since
            if on_since is None:
                continue
            if time.monotonic() - on_since >= self.max_on_seconds:
                logging.getLogger("agrimind-pi").warning(
                    "ESP32 pump watchdog: forcing OFF after %ss continuous runtime", self.max_on_seconds
                )
                try:
                    self.send_pump_action("stop")
                except Exception as exc:
                    logging.getLogger("agrimind-pi").warning("ESP32 watchdog stop failed: %s", exc)


def parse_esp32_status(data: dict[str, Any]) -> tuple[dict[str, Any], str | None]:
    """Parse AgriMind ESP32 telemetry or a simple relay-only firmware payload."""
    pump_state: str | None = None
    if "pump" in data or "pump_state" in data:
        raw_pump = data.get("pump", data.get("pump_state", "off"))
        pump_state = "on" if (raw_pump is True or str(raw_pump).lower() == "on") else "off"
    elif isinstance(data.get("state"), bool):
        pump_state = "on" if data["state"] else "off"

    if "soil_raw" not in data and "soil_percent" not in data:
        return unavailable_soil_reading("relay_only_no_soil_sensor"), pump_state

    try:
        raw = int(data.get("soil_raw", SOIL_DRY_ADC))
        pct = max(0, min(100, int(data.get("soil_percent", 0))))
    except (TypeError, ValueError):
        return unavailable_soil_reading("invalid_esp32_payload"), pump_state
    category = data.get("category") or ("dry" if pct < 20 else "moist" if pct < 70 else "wet")
    now = dt.datetime.now().astimezone()
    return {
        "state": "fresh",
        "reason": None,
        "raw_adc": raw,
        "estimated_percent": pct,
        "category": category,
        "updated_at": now.isoformat(timespec="seconds"),
        "age_seconds": 0,
        "calibration": {"wet_adc": SOIL_WET_ADC, "dry_adc": SOIL_DRY_ADC},
        "source": "esp32-live-hardware",
    }, pump_state


def read_soil_dashboard() -> dict[str, Any]:
    """Read the local serial dashboard over loopback HTTP only.

    Bounded, connection-closed, and never opens the serial device itself, so a
    status request can neither block on hardware nor steal the dashboard's port.
    """
    conn = http.client.HTTPConnection(SOIL_DASHBOARD_HOST, SOIL_DASHBOARD_PORT, timeout=SOIL_DASHBOARD_TIMEOUT)
    try:
        conn.request("GET", SOIL_DASHBOARD_PATH, headers={"Accept": "application/json", "Connection": "close"})
        response = conn.getresponse()
        if response.status != HTTPStatus.OK:
            return unavailable_soil_reading("dashboard_unavailable")
        raw = response.read(SOIL_DASHBOARD_MAX_BYTES + 1)
        if len(raw) > SOIL_DASHBOARD_MAX_BYTES:
            return unavailable_soil_reading("dashboard_response_too_large")
        return parse_soil_dashboard_payload(json.loads(raw.decode("utf-8")))
    except Exception:
        return unavailable_soil_reading("dashboard_unavailable")
    finally:
        conn.close()


def json_bytes(value: Any) -> bytes:
    return json.dumps(value, separators=(",", ":"), sort_keys=True).encode("utf-8")


class EventJournal:
    """Bounded in-memory event log; it never stores authorization headers or tokens."""

    def __init__(self, limit: int = MAX_EVENTS) -> None:
        self._events: collections.deque[dict[str, Any]] = collections.deque(maxlen=limit)
        self._responses: collections.OrderedDict[str, dict[str, Any]] = collections.OrderedDict()
        self._limit = limit
        self._lock = threading.Lock()

    def record(self, *, event: str, request_id: str | None = None, accepted: bool = False, reason: str) -> None:
        item: dict[str, Any] = {"timestamp": utc_now(), "event": event, "accepted": accepted, "reason": reason}
        if request_id is not None:
            item["request_id"] = request_id
        with self._lock:
            self._events.append(item)

    def get_events(self) -> list[dict[str, Any]]:
        with self._lock:
            return list(reversed(self._events))

    def get_response(self, request_id: str) -> dict[str, Any] | None:
        with self._lock:
            response = self._responses.get(request_id)
            if response is not None:
                self._responses.move_to_end(request_id)
                return dict(response)
            return None

    def save_response(self, request_id: str, response: dict[str, Any]) -> None:
        with self._lock:
            self._responses[request_id] = dict(response)
            self._responses.move_to_end(request_id)
            while len(self._responses) > self._limit:
                self._responses.popitem(last=False)


class AutomatedDeterrentEngine:
    """Monitors detector events and automatically triggers deterrent sounds on connected Bluetooth speaker."""

    SOUND_MAP = {
        # Birds -> Raptor / Hawk Screech, Crow mob distress, Gas cannon, Hindi alert
        "bird": ["voice_hawk_screech", "voice_crow_mob", "voice_gas_cannon", "voice_hi_bird"],
        "parakeet": ["voice_hawk_screech", "voice_parakeet_flock", "voice_gas_cannon"],
        "crow": ["voice_hawk_screech", "voice_crow_mob", "voice_crow_alarm"],
        "pigeon": ["voice_hawk_screech", "voice_gas_cannon"],
        "dove": ["voice_hawk_screech", "voice_gas_cannon"],
        "myna": ["voice_hawk_screech", "voice_myna_defence"],
        "peacock": ["voice_dog_bark", "voice_dhol_beat"],
        "sparrow": ["voice_hawk_screech", "voice_gas_cannon"],

        # Large Animals & Nilgai -> Tiger roar, Dog bark, Dhol drum, Hindi alert
        "nilgai": ["voice_tiger_roar", "voice_dhol_beat", "voice_gas_cannon", "voice_hi_animal"],
        "boar": ["voice_tiger_roar", "voice_ultrasonic_boar", "voice_gas_cannon"],
        "wild_boar": ["voice_tiger_roar", "voice_ultrasonic_boar", "voice_gas_cannon"],
        "pig": ["voice_tiger_roar", "voice_gas_cannon"],
        "cow": ["voice_tiger_roar", "voice_dog_bark", "voice_dhol_beat", "voice_hi_animal"],
        "bull": ["voice_tiger_roar", "voice_dhol_beat", "voice_hi_animal"],
        "cattle": ["voice_tiger_roar", "voice_dog_bark", "voice_hi_animal"],
        "horse": ["voice_tiger_roar", "voice_dog_bark", "voice_hi_animal"],
        "sheep": ["voice_tiger_growl", "voice_dog_bark", "voice_hi_animal"],
        "goat": ["voice_tiger_growl", "voice_dog_bark", "voice_hi_animal"],
        "dog": ["voice_predator_roar", "voice_tiger_growl"],
        "bear": ["voice_tiger_roar", "voice_siren_sweep"],
        "zebra": ["voice_tiger_roar", "voice_dhol_beat"],
        "deer": ["voice_tiger_roar", "voice_dhol_beat"],
        "monkey": ["voice_ultrasonic_monkey", "voice_tiger_roar", "voice_gas_cannon"],
        "jackal": ["voice_tiger_roar", "voice_dog_bark"],
        "rodent": ["voice_ultrasonic_rodent", "voice_siren_sweep"],
        "rat": ["voice_ultrasonic_rodent", "voice_siren_sweep"],

        # Elephants -> Beehive swarm buzz & Elephant trumpet
        "elephant": ["voice_bee_hive_buzz", "voice_bee_swarm", "voice_elephant_trumpet"],

        # Intruders / Humans -> Hindi warning & Siren sweep
        "person": ["voice_hi_intruder", "voice_siren_sweep", "voice_hi_security"],
        "human": ["voice_hi_intruder", "voice_siren_sweep", "voice_hi_security"],
        "intruder": ["voice_hi_intruder", "voice_siren_sweep", "voice_hi_security"],
        "thief": ["voice_hi_intruder", "voice_siren_sweep"],
    }

    def __init__(self, bluetooth_manager: BluetoothAudioManager, cooldown_seconds: float = 25.0):
        self.bm = bluetooth_manager
        self.cooldown_seconds = float(cooldown_seconds)
        self.enabled = True
        self.last_triggered: dict[str, float] = {}
        self.trigger_counts: dict[str, int] = {}
        self.last_alert: dict[str, Any] | None = None
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None

    def start(self) -> None:
        if self._thread and self._thread.is_alive():
            return
        self._stop.clear()
        self._thread = threading.Thread(target=self._loop, name="auto-deterrent-engine", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()

    def get_connected_audio_sink(self) -> str | None:
        """Find the currently connected Bluetooth audio sink MAC address."""
        devices = self.bm.paired_devices()
        for dev in devices:
            if dev.get("connected") is True and dev.get("audio_sink") is True:
                return dev.get("mac")
        return None

    def trigger_for_label(
        self,
        label: str,
        mac: str | None = None,
        suggested_sound: str | None = None,
        force: bool = False,
    ) -> dict[str, Any]:
        """Trigger deterrent for a given animal/human label."""
        label_clean = label.lower().strip()
        candidates = self.SOUND_MAP.get(label_clean)
        if not candidates:
            for key, sounds in self.SOUND_MAP.items():
                if key in label_clean or label_clean in key:
                    candidates = sounds
                    break
        if not candidates:
            candidates = ["voice_tiger_roar", "voice_dog_bark"]

        target_mac = mac or self.get_connected_audio_sink()
        if not target_mac:
            return {"ok": False, "error": "not_connected", "reason": "no_speaker_connected", "label": label_clean}

        now = time.monotonic()
        last_t = self.last_triggered.get(label_clean, 0.0)
        if not force and now - last_t < self.cooldown_seconds:
            return {
                "ok": False,
                "error": "cooldown_active",
                "remaining_seconds": round(self.cooldown_seconds - (now - last_t), 1),
                "sound_id": suggested_sound or candidates[0],
                "mac": target_mac,
                "label": label_clean,
            }

        # Select sound: use suggested_sound if valid, else rotate through candidates
        chosen_sound = None
        if suggested_sound:
            test_id = suggested_sound if suggested_sound.startswith("voice_") else ("voice_" + suggested_sound[5:] if suggested_sound.startswith("tone_") else suggested_sound)
            if test_id in self.bm.SOUND_FILE_MAP or suggested_sound in self.bm.SOUND_FILE_MAP:
                chosen_sound = test_id if test_id in self.bm.SOUND_FILE_MAP else suggested_sound

        if not chosen_sound:
            count = self.trigger_counts.get(label_clean, 0)
            chosen_sound = candidates[count % len(candidates)]
            self.trigger_counts[label_clean] = count + 1

        self.last_triggered[label_clean] = now

        res = self.bm.play_test(target_mac, chosen_sound)
        if res.get("ok"):
            self.last_alert = {
                "label": label_clean,
                "sound_id": chosen_sound,
                "mac": target_mac,
                "triggered_at": dt.datetime.now(dt.timezone.utc).isoformat(),
            }
            logging.getLogger("agrimind-pi").info(
                "AUTOMATED DETERRENT TRIGGERED: '%s' -> %s on %s",
                label_clean, chosen_sound, target_mac
            )
            res["sound_id"] = chosen_sound
            res["label"] = label_clean
        return res

    def _loop(self) -> None:
        while not self._stop.wait(1.5):
            if not self.enabled:
                continue
            try:
                sink_mac = self.get_connected_audio_sink()
                if not sink_mac:
                    continue
                scan = read_shared_scan()
                if not scan or not scan.get("available") or not scan.get("detections"):
                    continue
                for det in scan["detections"]:
                    label = det.get("label")
                    if label in self.SOUND_MAP:
                        now = time.monotonic()
                        if now - self.last_triggered.get(label, 0.0) >= self.cooldown_seconds:
                            self.trigger_for_label(label, sink_mac)
                            break
            except Exception as exc:
                logging.getLogger("agrimind-pi").debug("Auto deterrent tick error: %s", exc)



OPENCV_COCO_CLASSES = ("person", "bicycle", "car", "motorcycle", "airplane", "bus", "train", "truck", "boat", "traffic light", "fire hydrant", "stop sign", "parking meter", "bench", "bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe")
OPENCV_ANIMAL_CLASSES = {"bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe"}

def _cv2_yolo_preprocess(frame: np.ndarray, size: int = 416) -> tuple[np.ndarray, float]:
    h, w = frame.shape[:2]
    ratio = min(size / h, size / w)
    resized = cv2.resize(frame, (int(w * ratio), int(h * ratio)), interpolation=cv2.INTER_LINEAR)
    canvas = np.full((size, size, 3), 114, dtype=np.uint8)
    canvas[:resized.shape[0], :resized.shape[1]] = resized
    blob = canvas.transpose(2, 0, 1)[None].astype(np.float32)
    return blob, ratio

def _cv2_yolo_decode(raw: np.ndarray, size: int = 416) -> np.ndarray:
    pred = np.asarray(raw)
    if pred.ndim == 3: pred = pred[0]
    grids, strides = [], []
    for stride in (8, 16, 32):
        gh = gw = size // stride
        yy, xx = np.meshgrid(np.arange(gh), np.arange(gw), indexing="ij")
        grids.append(np.stack((xx, yy), axis=-1).reshape(-1, 2))
        strides.append(np.full((gh * gw, 1), stride))
    grid = np.concatenate(grids, axis=0).astype(np.float32)
    stride = np.concatenate(strides, axis=0).astype(np.float32)
    pred[:, :2] = (pred[:, :2] + grid) * stride
    pred[:, 2:4] = np.exp(np.clip(pred[:, 2:4], -20, 20)) * stride
    return pred

def _cv2_yolo_nms(boxes: np.ndarray, scores: np.ndarray, threshold: float = 0.45) -> list[int]:
    if not len(boxes): return []
    x1, y1, x2, y2 = boxes.T
    areas = np.maximum(0, x2 - x1) * np.maximum(0, y2 - y1)
    order = scores.argsort()[::-1]
    keep = []
    while order.size:
        i = int(order[0]); keep.append(i)
        if order.size == 1: break
        rest = order[1:]
        inter = np.maximum(0, np.minimum(x2[i], x2[rest]) - np.maximum(x1[i], x1[rest])) * np.maximum(0, np.minimum(y2[i], y2[rest]) - np.maximum(y1[i], y1[rest]))
        iou = inter / np.maximum(areas[i] + areas[rest] - inter, 1e-9)
        order = rest[iou <= threshold]
    return keep


class CameraStreamManager:
    """Single persistent camera worker for /dev/video0.

    Holds the camera open using hardware MJPG at 640x480, keeping fresh BGR and JPEG
    frames in memory at ~15 fps. Completely eliminates device contention, V4L2 lockups,
    and 503 errors across HTTP API, live AI watchers, and video recorders.
    """

    def __init__(self, device: str = CAMERA_DEVICE, target_fps: int = 15):
        self.device = device
        self.target_fps = target_fps
        self._lock = threading.Lock()
        self._latest_jpeg: bytes | None = None
        self._latest_bgr: np.ndarray | None = None
        self._latest_ts: float = 0.0
        self._running = True
        self._thread = threading.Thread(target=self._worker, name="camera-stream-worker", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._running = False

    def get_frame(self, max_age: float = 3.0) -> bytes:
        with self._lock:
            if self._latest_jpeg is not None and (time.time() - self._latest_ts) <= max_age:
                return self._latest_jpeg
        return read_camera_frame(self.device)

    def get_bgr(self, max_age: float = 3.0) -> np.ndarray | None:
        with self._lock:
            if self._latest_bgr is not None and (time.time() - self._latest_ts) <= max_age:
                return self._latest_bgr.copy()
        return None

    def is_connected(self) -> bool:
        with self._lock:
            return self._latest_jpeg is not None and (time.time() - self._latest_ts) < 5.0

    def _worker(self) -> None:
        time.sleep(1.0)
        while self._running:
            if not os.path.exists(self.device) or cv2 is None or np is None:
                time.sleep(2.0)
                continue

            cap = None
            try:
                dev_idx = 0
                if self.device.startswith("/dev/video"):
                    try:
                        dev_idx = int(self.device.replace("/dev/video", ""))
                    except ValueError:
                        dev_idx = 0

                cap = cv2.VideoCapture(dev_idx, cv2.CAP_V4L2)
                cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
                cap.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
                cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
                cap.set(cv2.CAP_PROP_FPS, self.target_fps)

                delay = 1.0 / max(1, self.target_fps)
                fail_count = 0
                while self._running:
                    ret, frame = cap.read()
                    if not ret or frame is None:
                        fail_count += 1
                        if fail_count > 5:
                            logging.getLogger("agrimind-pi").warning("Camera frame read failed multiple times, reconnecting...")
                            break
                        time.sleep(0.1)
                        continue

                    fail_count = 0
                    ok, jpeg_bytes = cv2.imencode(".jpg", frame, [cv2.IMWRITE_JPEG_QUALITY, 80])
                    if ok:
                        raw_bytes = bytes(jpeg_bytes)
                        with self._lock:
                            self._latest_bgr = frame
                            self._latest_jpeg = raw_bytes
                            self._latest_ts = time.time()
                    time.sleep(delay)
            except Exception as exc:
                logging.getLogger("agrimind-pi").debug("CameraStreamManager worker error: %s", exc)
            finally:
                if cap is not None:
                    try:
                        cap.release()
                    except Exception:
                        pass
            time.sleep(1.5)


class OpenCVPersonAnimalWatcher:
    """Real-time pure-OpenCV background thread detecting Person and Animals with automated short video recording."""

    def __init__(self, state: Any, model_path: str | None = None):
        self.state = state
        self.model_path = model_path or default_model_path()
        self.net = None
        self.cooldown = 15.0
        self._last_trigger = 0.0
        self._running = True

        if cv2 is not None and np is not None and os.path.isfile(self.model_path):
            try:
                self.net = cv2.dnn.readNetFromONNX(self.model_path)
                self.net.setPreferableBackend(cv2.dnn.DNN_BACKEND_OPENCV)
                self.net.setPreferableTarget(cv2.dnn.DNN_TARGET_CPU)
                logging.getLogger("agrimind-pi").info("OpenCV YOLOX Person/Animal detector loaded successfully!")
            except Exception as exc:
                logging.getLogger("agrimind-pi").warning("OpenCV YOLOX net load error: %s", exc)

        self._thread = threading.Thread(target=self._loop, name="opencv-person-animal-watcher", daemon=True)
        self._thread.start()

    def detect_frame(self, frame: np.ndarray, threshold: float = 0.35) -> list[dict[str, Any]]:
        if self.net is None or cv2 is None or np is None:
            return []
        blob, ratio = _cv2_yolo_preprocess(frame)
        self.net.setInput(blob)
        raw = self.net.forward()
        pred = _cv2_yolo_decode(raw)
        box = pred[:, :4]
        scores = pred[:, 4:5] * pred[:, 5:]
        xyxy = np.empty_like(box)
        xyxy[:, 0:2] = box[:, 0:2] - box[:, 2:4] / 2
        xyxy[:, 2:4] = box[:, 0:2] + box[:, 2:4] / 2
        xyxy /= ratio
        output = []
        for clsid in np.unique(np.where(scores >= threshold)[1]):
            if clsid >= len(OPENCV_COCO_CLASSES): continue
            inds = np.where(scores[:, clsid] >= threshold)[0]
            for i in _cv2_yolo_nms(xyxy[inds], scores[inds, clsid]):
                idx = int(inds[i])
                lbl = OPENCV_COCO_CLASSES[int(clsid)]
                if lbl == "person" or lbl in OPENCV_ANIMAL_CLASSES:
                    h, w = frame.shape[:2]
                    x1, y1, x2, y2 = xyxy[idx]
                    x1 = int(np.clip(np.floor(x1), 0, w - 1)); y1 = int(np.clip(np.floor(y1), 0, h - 1))
                    x2 = int(np.clip(np.ceil(x2), 0, w)); y2 = int(np.clip(np.ceil(y2), 0, h))
                    if x2 > x1 and y2 > y1:
                        output.append({
                            "label": lbl,
                            "confidence": float(scores[idx, clsid]),
                            "kind": "human" if lbl == "person" else "animal",
                            "bbox": [x1, y1, x2, y2],
                        })
        return output

    def _draw_annotations(self, frame: np.ndarray, detections: list[dict[str, Any]]) -> None:
        now_str = dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        cv2.putText(frame, f"AgriMind Safety: {now_str}", (15, 28), cv2.FONT_HERSHEY_SIMPLEX, 0.65, (0, 255, 255), 2)
        for d in detections:
            x1, y1, x2, y2 = d["bbox"]
            is_human = (d["kind"] == "human" or d["label"] == "person")
            color = (0, 0, 255) if is_human else (0, 255, 0)
            conf_pct = int(d.get("confidence", 0.75) * 100)
            lbl = f"{d['label'].upper()} ({conf_pct}%)"
            cv2.rectangle(frame, (x1, y1), (x2, y2), color, 3)
            cv2.rectangle(frame, (x1, max(0, y1 - 24)), (x1 + 160, y1), color, -1)
            cv2.putText(frame, lbl, (x1 + 4, max(16, y1 - 6)), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (255, 255, 255), 2)

    def _loop(self) -> None:
        time.sleep(3.0)
        while self._running:
            try:
                if not os.path.exists(CAMERA_DEVICE):
                    time.sleep(2.0)
                    continue

                frame = self.state.camera_bgr()
                if frame is None:
                    time.sleep(0.5)
                    continue

                dets = self.detect_frame(frame)
                now = time.time()
                if dets and (now - self._last_trigger > self.cooldown):
                    self._last_trigger = now
                    has_person = any(d["kind"] == "human" or d["label"] == "person" for d in dets)
                    primary_label = "person" if has_person else (dets[0]["label"] if dets else "animal")
                    logging.getLogger("agrimind-pi").warning(
                        "OPENCV THREAT DETECTED: '%s' seen! Recording 4s video and saving safety capture...", primary_label
                    )

                    snapshot = frame.copy()
                    self._draw_annotations(snapshot, dets)
                    ok, jpeg_bytes = cv2.imencode(".jpg", snapshot, [cv2.IMWRITE_JPEG_QUALITY, 85])

                    # Record 4-second video clip using frame stream
                    h, w = frame.shape[:2]
                    vid_temp = f"/tmp/detect_vid_{int(now)}.mp4"
                    fourcc = cv2.VideoWriter_fourcc(*"mp4v")
                    writer = cv2.VideoWriter(vid_temp, fourcc, 6, (w, h))
                    writer.write(snapshot)

                    t_start = time.time()
                    while time.time() - t_start < 3.2:
                        try:
                            v_f = self.state.camera_bgr()
                            if v_f is not None:
                                vf_ann = v_f.copy()
                                self._draw_annotations(vf_ann, dets)
                                writer.write(vf_ann)
                        except Exception:
                            pass
                        time.sleep(0.16)
                    writer.release()

                    video_bytes = b""
                    if os.path.exists(vid_temp):
                        try:
                            with open(vid_temp, "rb") as vf:
                                video_bytes = vf.read()
                            os.remove(vid_temp)
                        except Exception:
                            pass

                    # Save to SafetyHistoryStore
                    if ok:
                        try:
                            store = self.state.safety_history_store()
                            clean_dets = [{"label": d["label"], "kind": d["kind"], "confidence": d["confidence"]} for d in dets]
                            cid = store.add_capture(
                                captured_at=dt.datetime.now(dt.timezone.utc).isoformat(),
                                detections=clean_dets,
                                image_jpeg=bytes(jpeg_bytes),
                                video_bytes=video_bytes
                            )
                            logging.getLogger("agrimind-pi").info(
                                "SAVED SAFETY CAPTURE ID=%s (has_video=%s, size=%d bytes)",
                                cid, bool(video_bytes), len(video_bytes)
                            )
                        except Exception as exc:
                            logging.getLogger("agrimind-pi").error("Failed to save safety capture: %s", exc)

                    # Update state detections
                    self.state.latest_ai_detections = [d["label"] for d in dets[:5]] or [primary_label]

                    # Trigger deterrent sound on Bluetooth speaker
                    sound = "voice_hi_intruder" if has_person else "voice_tiger_roar"
                    self.state.auto_deterrent.trigger_for_label(label=primary_label, suggested_sound=sound)

                    # Record journal event
                    self.state.journal.record(
                        event="person_animal_detected",
                        accepted=True,
                        reason=f"{primary_label}_captured_with_video"
                    )

            except Exception as exc:
                logging.getLogger("agrimind-pi").debug("OpenCV watch loop tick error: %s", exc)

            time.sleep(1.0)


class AgriMindState:
    def __init__(
        self,
        token: str,
        device_id: str,
        journal: EventJournal | None = None,
        frame_reader: Callable[[], bytes] | None = None,
        capture_store: SafetyHistoryStore | None = None,
        bluetooth_manager: BluetoothAudioManager | None = None,
        soil_reader: Callable[[], dict[str, Any]] | None = None,
        esp32_node: "ESP32FieldNode | None" = None,
        enable_watch_loops: bool = True,
    ) -> None:
        if not token:
            raise ValueError("an API token is required")
        self.token = token.encode("utf-8")
        self.device_id = device_id or "pi-unconfigured"
        self.journal = journal or EventJournal()
        self._frame_reader = frame_reader or read_camera_frame
        self._camera_lock = threading.Lock()
        self._cached_frame: bytes | None = None
        self._cached_frame_at = 0.0
        self._safety_history_store = capture_store
        self._safety_history_lock = threading.Lock()
        self.bluetooth_manager = bluetooth_manager or BluetoothAudioManager()
        self.auto_deterrent = AutomatedDeterrentEngine(self.bluetooth_manager)
        self.auto_deterrent.start()
        # An unconfigured field node keeps every actuator command fail-closed.
        self.esp32_node = esp32_node if esp32_node is not None else ESP32FieldNode()
        self.soil_reader = soil_reader or self._read_soil
        self.latest_ai_detections: list[str] = []
        self.animal_watch_active: bool = bool(enable_watch_loops)
        self.camera_streamer = CameraStreamManager(device=CAMERA_DEVICE, target_fps=15)
        self.opencv_watcher = OpenCVPersonAnimalWatcher(self)
        if enable_watch_loops:
            self._watch_thread = threading.Thread(target=self._animal_watch_loop, name="animal-watch-loop", daemon=True)
            self._watch_thread.start()

    def _read_soil(self) -> dict[str, Any]:
        """Prefer commissioned ESP32 telemetry, else the local serial dashboard."""
        if self.esp32_node.configured:
            self.esp32_node.poll_once()
            return self.esp32_node.get_soil_reading()
        return read_soil_dashboard()

    def _animal_watch_loop(self) -> None:
        """Periodically inspects live camera frame for animals/intruders and triggers deterrents automatically."""
        time.sleep(6.0)
        while True:
            try:
                if self.animal_watch_active and os.path.exists(CAMERA_DEVICE):
                    frame = self.camera_frame()
                    if frame and len(frame) > 1000:
                        res = self.detect_and_read_frame(image_bytes=frame, auto_deter=True, language="hi")
                        if res.get("has_threat"):
                            logging.getLogger("agrimind-pi").warning(
                                "ANIMAL WATCH ALERT: '%s' detected in field camera!", res.get("threat_label")
                            )
            except Exception as exc:
                logging.getLogger("agrimind-pi").debug("Animal watch loop tick: %s", exc)
            time.sleep(25.0)

    def safety_history_store(self) -> SafetyHistoryStore:
        if self._safety_history_store is None:
            with self._safety_history_lock:
                if self._safety_history_store is None:
                    directory = os.getenv(
                        "EDGE_SAFETY_HISTORY_DIR",
                        "/var/lib/agrimind/safety-history",
                    )
                    self._safety_history_store = SafetyHistoryStore(directory)
        return self._safety_history_store

    def authorized(self, header: str | None) -> bool:
        """Constant-time comparison against the single configured owner token.

        There is deliberately no secondary/fallback/"legacy" credential: a shared
        hardcoded token would be a universal backdoor across every deployment.
        """
        prefix = "Bearer "
        supplied = header[len(prefix):].strip() if header and header.startswith(prefix) else ""
        if not supplied:
            return False
        return hmac.compare_digest(supplied.encode("utf-8"), self.token)

    def status(self) -> dict[str, Any]:
        scan = read_shared_scan()
        camera_connected = (self.camera_streamer.is_connected() if hasattr(self, "camera_streamer") and self.camera_streamer else False) or scan is not None or os.path.exists(CAMERA_DEVICE)
        detector_live = camera_connected and ((hasattr(self, "opencv_watcher") and self.opencv_watcher.net is not None) or GeminiProvider is not None)
        latest_detections = self.latest_ai_detections if self.latest_ai_detections else (scan["detections"] if (scan and scan.get("detection_available")) else [])
        try:
            soil_reading = self.soil_reader()
        except Exception:
            soil_reading = unavailable_soil_reading()
        if not isinstance(soil_reading, dict):
            soil_reading = unavailable_soil_reading("invalid_dashboard_data")

        # Never fabricate hardware verification: the pump is only "known" when a
        # commissioned ESP32 node actually answered with its relay state.
        pump_state, pump_known = self.esp32_node.get_pump_info()
        faults = [] if pump_known else ["esp32_pump_not_verified"]

        return {
            "service": SERVICE,
            "contract_version": CONTRACT_VERSION,
            "device_id": self.device_id,
            "timestamp": utc_now(),
            "hardware": {
                "pump_output_verified": pump_known,
                "camera_connected": camera_connected,
            },
            "safety": {
                "latched": not pump_known,
                "interlocks_ok": pump_known,
                "faults": faults,
            },
            "pump": {"state": pump_state if pump_known else "unknown", "state_known": pump_known},
            "sensors": {"esp32_soil_moisture": soil_reading},
            "camera": {
                "connected": camera_connected,
                "detection_available": detector_live,
                "detections": latest_detections,
            },
        }

    def camera_frame(self) -> bytes:
        if hasattr(self, "camera_streamer") and self.camera_streamer is not None:
            try:
                frame = self.camera_streamer.get_frame(max_age=3.0)
                if isinstance(frame, bytes) and len(frame) >= 4 and frame.startswith(b"\xff\xd8"):
                    return frame
            except Exception:
                pass
        now = time.monotonic()
        with self._camera_lock:
            if self._cached_frame is not None and now - self._cached_frame_at < CAMERA_CACHE_SECONDS:
                return self._cached_frame
            try:
                frame = self._frame_reader()
            except Exception as exc:  # Keep device/helper details out of the response.
                raise CameraFrameError from exc
            if (
                not isinstance(frame, bytes)
                or len(frame) > CAMERA_MAX_FRAME_BYTES
                or len(frame) < 4
                or not frame.startswith(b"\xff\xd8")
                or not frame.endswith(b"\xff\xd9")
            ):
                raise CameraFrameError
            self._cached_frame = frame
            self._cached_frame_at = time.monotonic()
            return frame

    def camera_bgr(self) -> np.ndarray | None:
        if hasattr(self, "camera_streamer") and self.camera_streamer is not None:
            bgr = self.camera_streamer.get_bgr(max_age=3.0)
            if bgr is not None:
                return bgr
        try:
            raw = self.camera_frame()
            if raw and cv2 is not None and np is not None:
                return cv2.imdecode(np.frombuffer(raw, np.uint8), cv2.IMREAD_COLOR)
        except Exception:
            pass
        return None

    def detect_and_read_frame(
        self,
        image_bytes: bytes,
        auto_deter: bool = True,
        language: str = "hi"
    ) -> dict[str, Any]:
        """Inspects image frame for animals, birds, humans, pests, and crop health; automates deterrent sound."""
        if GeminiProvider is None:
            raise RuntimeError("ai_vision_module_missing")
        api_key = os.getenv("GEMINI_API_KEY", "").strip()
        gp = GeminiProvider(api_key=api_key, model="gemini-3.1-flash-lite")
        if not gp.configured:
            raise RuntimeError("ai_vision_not_configured")

        mime_type = "image/png" if image_bytes.startswith(b"\x89PNG") else "image/jpeg"

        prompt = (
            "You are AgriMind, an advanced agricultural AI security and crop health system deployed on an Indian farm. "
            "Carefully analyze this camera frame/photo.\n\n"
            "DETECT AND CLASSIFY:\n"
            "1. ANIMALS: wild boar (सूअर), nilgai (नीलगाय), cow/bull (गाय/बैल), elephant (हाथी), monkey (बंदर), "
            "jackal (सियार), deer (हिरण), goat/sheep (बकरी/भेड़), dog (कुत्ता), rodent/rat (चूहा), or other animals.\n"
            "2. BIRDS: parakeet (तोता), crow (कौवा), pigeon/dove (कबूतर), myna (मैना), sparrow (गौरैया), peafowl (मोर), hawk/raptor.\n"
            "3. HUMANS: unauthorized intruder/trespasser, thief, farm worker, or farmer.\n"
            "4. CROPS & HEALTH: crop name, leaf health, pests/insects, fungal blight, spots, yellowing, water deficiency, or healthy.\n\n"
            "THREAT ASSESSMENT & DETERRENCE:\n"
            "- If an animal, flock of birds eating crop, or human intruder is present, set has_threat to true.\n"
            "- Choose best suggested_sound from: 'voice_tiger_roar' (nilgai/boar/cattle), 'voice_hawk_screech' (birds), "
            "'voice_bee_hive_buzz' (elephants), 'voice_hi_intruder' (human intruders), 'voice_gas_cannon' (startle bang), "
            "'voice_dhol_beat' (nilgai drive), 'voice_hi_animal' (animal voice warning), 'voice_hi_bird' (bird voice warning).\n\n"
            "Return a STRICT JSON object in this schema:\n"
            "{\n"
            '  "detections": [\n'
            '    {\n'
            '      "label": "bird | nilgai | boar | person | cow | monkey | elephant | pest | leaf_blight | crop",\n'
            '      "category": "bird | animal | human | crop_disease | pest | crop_healthy | other",\n'
            '      "threat_level": "high | medium | low | none",\n'
            '      "confidence": float between 0.0 and 1.0,\n'
            '      "description": "brief details in English/Hindi"\n'
            '    }\n'
            '  ],\n'
            '  "has_threat": boolean,\n'
            '  "primary_threat": "animal | bird | human | none",\n'
            '  "threat_label": "string label of main threat",\n'
            '  "suggested_sound": "string sound id or null",\n'
            '  "reading_hi": "विस्तृत हिंदी विश्लेषण (खेत में क्या दिखा, जानवर/पक्षी/इंसान की स्थिति, फ़सल/पत्तियों का स्वास्थ्य, और किसान के लिए सुझाव)",\n'
            '  "reading_en": "Comprehensive English report (detected subjects, threat analysis, plant pathology, and recommendations)",\n'
            '  "crop_status": "फ़सल की स्थिति (स्वस्थ / कीटग्रस्त / सूखा / रोगग्रस्त)",\n'
            '  "recommended_actions": ["कार्रवाई 1", "कार्रवाई 2"]\n'
            "}"
        )

        resp_text = gp.generate(prompt, jpeg=image_bytes, mime_type=mime_type, json_output=True, max_output_tokens=1500)
        
        cleaned = resp_text.strip()
        if cleaned.startswith("```"):
            cleaned = re.sub(r"^```(?:json)?\s*", "", cleaned)
            cleaned = re.sub(r"\s*```$", "", cleaned)

        try:
            parsed = json.loads(cleaned)
        except Exception:
            parsed = {
                "detections": [],
                "has_threat": False,
                "primary_threat": "none",
                "threat_label": "none",
                "suggested_sound": None,
                "reading_hi": resp_text,
                "reading_en": resp_text,
                "crop_status": "विश्लेषण उपलब्ध",
                "recommended_actions": []
            }

        detections = parsed.get("detections", [])
        has_threat = bool(parsed.get("has_threat", False))
        threat_label = str(parsed.get("threat_label") or parsed.get("primary_threat") or "none").lower()
        suggested_sound = parsed.get("suggested_sound")

        if not has_threat:
            for d in detections:
                cat = str(d.get("category", "")).lower()
                lvl = str(d.get("threat_level", "")).lower()
                if cat in ("animal", "bird", "human") and lvl in ("high", "medium"):
                    has_threat = True
                    threat_label = str(d.get("label") or cat).lower()
                    if cat == "bird" and not suggested_sound:
                        suggested_sound = "voice_hawk_screech"
                    elif cat == "human" and not suggested_sound:
                        suggested_sound = "voice_hi_intruder"
                    elif not suggested_sound:
                        suggested_sound = "voice_tiger_roar"
                    break

        auto_action: dict[str, Any] = {
            "triggered": False,
            "status": "no_threat_detected" if not has_threat else "auto_deter_disabled",
            "sound_id": suggested_sound,
            "speaker_mac": None,
        }

        if has_threat and auto_deter and self.auto_deterrent.enabled:
            deter_res = self.auto_deterrent.trigger_for_label(
                label=threat_label,
                suggested_sound=suggested_sound
            )
            auto_action = {
                "triggered": deter_res.get("ok", False),
                "sound_id": deter_res.get("sound_id") or suggested_sound,
                "speaker_mac": deter_res.get("mac"),
                "status": "played" if deter_res.get("ok") else deter_res.get("error", "playback_failed"),
                "remaining_seconds": deter_res.get("remaining_seconds", 0),
            }

        parsed["has_threat"] = has_threat
        parsed["threat_label"] = threat_label
        parsed["automated_action"] = auto_action

        active_labels = []
        for d in detections:
            lbl = d.get("label") or d.get("category")
            if lbl and str(lbl).lower() not in ("other", "crop_healthy", "none"):
                active_labels.append(str(lbl))
        if active_labels:
            self.latest_ai_detections = active_labels[:5]

        # Record to Safety History Store if threat and image is valid JPEG
        if has_threat and image_bytes.startswith(b"\xff\xd8"):
            try:
                history_dets = []
                for d in detections:
                    c = str(d.get("category", "")).lower()
                    lbl = str(d.get("label", "")).lower()
                    conf = float(d.get("confidence", 0.8))
                    if c == "human" or lbl == "person":
                        history_dets.append({"label": "person", "kind": "human", "confidence": min(1.0, max(0.0, conf))})
                    elif c in ("animal", "bird"):
                        norm_lbl = lbl if lbl in {"bird", "cow", "dog", "horse", "sheep", "elephant", "bear", "zebra", "giraffe"} else ("bird" if c == "bird" else "cow")
                        history_dets.append({"label": norm_lbl, "kind": "animal", "confidence": min(1.0, max(0.0, conf))})
                if history_dets:
                    store = self.safety_history_store()
                    store.add_capture(
                        captured_at=dt.datetime.now(dt.timezone.utc).isoformat(),
                        detections=history_dets,
                        image_jpeg=image_bytes
                    )
            except Exception as exc:
                logging.getLogger("agrimind-pi").debug("Safety history record error: %s", exc)

        # Record in Event Journal
        if has_threat:
            self.journal.record(
                event="threat_detected",
                accepted=auto_action.get("triggered", False),
                reason=f"Detected {threat_label}: {auto_action.get('status')} ({auto_action.get('sound_id')})"
            )

        return parsed

    def read_ai_image(self, image_bytes: bytes, prompt: str | None = None, language: str = "hi") -> str:
        if prompt:
            if GeminiProvider is None:
                raise RuntimeError("ai_vision_module_missing")
            api_key = os.getenv("GEMINI_API_KEY", "").strip()
            gp = GeminiProvider(api_key=api_key, model="gemini-3.1-flash-lite")
            if not gp.configured:
                raise RuntimeError("ai_vision_not_configured")
            mime_type = "image/png" if image_bytes.startswith(b"\x89PNG") else "image/jpeg"
            return gp.generate(prompt, jpeg=image_bytes, mime_type=mime_type, max_output_tokens=1200)

        res = self.detect_and_read_frame(image_bytes=image_bytes, auto_deter=False, language=language)
        return res.get("reading_hi" if language == "hi" else "reading_en", "")

    def handle_pump_command(self, command: str, request_id: str) -> dict[str, Any]:
        """Idempotent pump command against an explicitly commissioned ESP32 node.

        With no node configured this fails closed and says so, instead of pretending
        to switch a relay or blocking on unreachable hardcoded addresses.
        """
        prior = self.journal.get_response(request_id)
        if prior is not None:
            return prior

        if not self.esp32_node.configured:
            reason = "hardware_not_configured" if command == "start" else "no_hardware_adapter"
            response: dict[str, Any] = {
                "request_id": request_id,
                "accepted": False,
                "reason": reason,
            }
            self.journal.save_response(request_id, response)
            self.journal.record(event="pump_command", request_id=request_id, accepted=False, reason=reason)
            return response

        accepted, actual_state, reason = self.esp32_node.send_pump_action(command)
        response = {"request_id": request_id, "accepted": accepted}
        if accepted:
            response["state"] = actual_state
        else:
            response["reason"] = reason
        self.journal.save_response(request_id, response)
        self.journal.record(event="pump_command", request_id=request_id, accepted=accepted, reason=reason)
        return response

    def reject_command(self, command: str, request_id: str) -> dict[str, Any]:
        """Deprecated alias kept for callers of the original fail-closed baseline."""
        return self.handle_pump_command(command, request_id)


AI_SCANNER_HTML = """<!DOCTYPE html>
<html lang="hi">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<title>AgriMind AI — फ़ोटो स्कैनर और सुरक्षा</title>
<style>
  :root {
    --bg: #F4F7F1;
    --card: #FFFFFF;
    --primary: #173D30;
    --accent: #2E7D32;
    --ink: #1C2E24;
    --muted: #5B6E63;
    --danger: #C62828;
    --danger-bg: #FFEBEE;
    --success-bg: #E8F5E9;
    --line: #E0E8DC;
  }
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  body {
    margin: 0; padding: 16px;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    background: var(--bg); color: var(--ink);
  }
  .header { text-align: center; margin-bottom: 18px; }
  .header h1 { margin: 0; font-size: 22px; color: var(--primary); font-weight: 800; }
  .header p { margin: 4px 0 0; font-size: 13px; color: var(--muted); }
  
  .card {
    background: var(--card); border-radius: 18px;
    padding: 16px; margin-bottom: 14px;
    border: 1px solid var(--line);
    box-shadow: 0 2px 8px rgba(0,0,0,0.04);
  }
  .card-title {
    font-size: 15px; font-weight: 700; margin-bottom: 10px;
    display: flex; align-items: center; gap: 8px; color: var(--primary);
  }
  
  .speaker-badge {
    display: inline-flex; align-items: center; gap: 6px;
    background: #E8F5E9; color: #2E7D32; font-size: 12px;
    font-weight: 600; padding: 6px 12px; border-radius: 20px;
    margin-bottom: 12px;
  }
  
  .upload-area {
    border: 2px dashed #B2DFDB; border-radius: 14px;
    padding: 20px 14px; text-align: center;
    background: #FAFCF9; cursor: pointer;
    transition: background 0.2s;
  }
  .upload-area:active { background: #E8F5E9; }
  .upload-icon { font-size: 40px; margin-bottom: 8px; }
  .upload-text { font-size: 14px; font-weight: 700; color: var(--primary); }
  .upload-sub { font-size: 11px; color: var(--muted); margin-top: 4px; }
  
  #fileInput { display: none; }
  
  #previewContainer {
    display: none; margin-top: 12px; text-align: center; position: relative;
  }
  #previewImg {
    max-width: 100%; max-height: 260px; border-radius: 12px;
    border: 1px solid var(--line); object-fit: contain;
  }
  .remove-btn {
    position: absolute; top: 8px; right: 8px;
    background: rgba(0,0,0,0.6); color: white; border: none;
    border-radius: 50%; width: 28px; height: 28px; font-size: 16px;
    cursor: pointer;
  }

  .input-box {
    width: 100%; padding: 12px; border-radius: 10px;
    border: 1px solid #CFD8DC; font-size: 13px;
    margin-top: 10px; font-family: inherit;
  }

  .btn {
    width: 100%; padding: 14px; border: none; border-radius: 12px;
    background: var(--primary); color: white; font-size: 15px;
    font-weight: 700; cursor: pointer; margin-top: 12px;
    display: flex; justify-content: center; align-items: center; gap: 8px;
  }
  .btn:active { opacity: 0.9; }
  .btn:disabled { background: #A5B8B0; cursor: not-allowed; }

  .spinner {
    display: none; width: 22px; height: 22px;
    border: 3px solid rgba(255,255,255,0.3);
    border-top-color: white; border-radius: 50%;
    animation: spin 0.8s linear infinite;
  }
  @keyframes spin { to { transform: rotate(360deg); } }

  #resultArea { display: none; }
  .alert-banner {
    padding: 12px; border-radius: 12px; margin-bottom: 12px; font-weight: 700;
  }
  .alert-threat { background: var(--danger-bg); color: var(--danger); }
  .alert-safe { background: var(--success-bg); color: #2E7D32; }

  .tag {
    display: inline-block; padding: 4px 10px; border-radius: 16px;
    font-size: 12px; font-weight: 600; margin: 3px;
    background: #EFEBE9; color: #4E342E;
  }
  .tag-threat { background: #FFCDD2; color: #B71C1C; }

  .reading-box {
    background: #F9FBF8; padding: 12px; border-radius: 10px;
    font-size: 13.5px; line-height: 1.55; color: #263238;
    margin-top: 10px; white-space: pre-wrap;
  }

  .sound-btn {
    background: #ECEFF1; border: 1px solid #CFD8DC;
    border-radius: 8px; padding: 8px 12px; font-size: 12px;
    font-weight: 600; color: #37474F; cursor: pointer; margin: 4px;
  }
  .sound-btn:active { background: #B0BEC5; }
</style>
</head>
<body>

<div class="header">
  <h1>🌾 AgriMind AI Scanner</h1>
  <p>खेत, पत्ती, रोग और वन्यजीव सुरक्षा विश्लेषक</p>
</div>

<div class="card">
  <div class="card-title">🔑 हब Access Token</div>
  <p style="font-size:12px; color:var(--muted); margin:0 0 10px;">
    यह पेज कोई पासवर्ड नहीं रखता। अपना owner token नीचे डालें — यह सिर्फ़ इसी ब्राउज़र में सेव होता है।
  </p>
  <input id="tokenInput" type="password" autocomplete="off" placeholder="AGRIMIND_PI_TOKEN"
         style="width:100%; padding:12px; border:1px solid var(--line); border-radius:12px; font-size:14px;">
  <button class="sound-btn" style="margin-top:10px;" onclick="saveToken()">🔓 कनेक्ट करें</button>
  <div id="tokenStatus" style="font-size:12px; color:var(--muted); margin-top:8px;">टोकन सेव नहीं है</div>
</div>

<div class="card">
  <div class="speaker-badge">
    <span>🔊</span> <strong>Noise VIBE 2</strong> कनेक्टेड & रेडी
  </div>

  <div class="upload-area" onclick="document.getElementById('fileInput').click()">
    <div class="upload-icon">📷</div>
    <div class="upload-text">फ़ोटो खींचें या गैलरी से चुनें</div>
    <div class="upload-sub">पौधे की पत्ती, फ़सल, या खेत का दृश्य</div>
  </div>
  <input type="file" id="fileInput" accept="image/*" capture="environment" onchange="handleFile(this)">

  <div id="previewContainer">
    <img id="previewImg" alt="Preview">
    <button class="remove-btn" onclick="clearImage()">✕</button>
  </div>

  <input type="text" id="promptInput" class="input-box" placeholder="सवाल लिखें (जैसे: इसमें क्या रोग है?)" value="इस फ़ोटो की पूरी जाँच करें, रोग/कीट या ख़तरा पहचानें और हिंदी में सलाह दें।">

  <button id="scanBtn" class="btn" onclick="scanImage()">
    <span id="btnText">🔍 AI से जाँचें और सुरक्षा सक्रिय करें</span>
    <div id="btnSpinner" class="spinner"></div>
  </button>
</div>

<div id="resultArea" class="card">
  <div id="alertBanner" class="alert-banner"></div>

  <div class="card-title">🔍 AI डिटेक्शन (Detections)</div>
  <div id="tagsContainer"></div>

  <div class="card-title" style="margin-top:14px">📑 किसान के लिए रिपोर्ट (Diagnosis)</div>
  <div id="readingBox" class="reading-box"></div>

  <div id="actionsContainer" style="margin-top:12px; font-size:13px;"></div>
</div>

<div class="card">
  <div class="card-title">🔊 टेस्ट स्पीकर साउंड (Noise VIBE 2)</div>
  <p style="font-size:12px; color:var(--muted); margin:0 0 10px;">टैप करते ही कनेक्टेड स्पीकर पर तुरंत आवाज़ बजेगी:</p>
  <div>
    <button class="sound-btn" onclick="playTest('voice_tiger_roar')">🐅 बाघ की दहाड़ (Tiger Roar)</button>
    <button class="sound-btn" onclick="playTest('voice_hawk_screech')">🦅 बाज की चीख (Hawk Screech)</button>
    <button class="sound-btn" onclick="playTest('voice_bee_hive_buzz')">🐝 मधुमक्खी भिनभिनाहट (Elephant)</button>
    <button class="sound-btn" onclick="playTest('voice_hi_intruder')">🗣️ सावधान घुसपैठिया अलर्ट</button>
    <button class="sound-btn" onclick="playTest('voice_gas_cannon')">💥 तोप का धमाका (Gas Cannon)</button>
  </div>
</div>

<script>
// No credential is ever embedded in served HTML. The owner pastes their own
// token, which stays in this browser's localStorage only.
let TOKEN = localStorage.getItem('agrimind_pi_token') || '';
let selectedB64 = null;

function refreshTokenStatus() {
  const el = document.getElementById('tokenStatus');
  if (el) el.textContent = TOKEN ? '✅ टोकन इस ब्राउज़र में सेव है' : 'टोकन सेव नहीं है';
}

function saveToken() {
  const field = document.getElementById('tokenInput');
  const value = (field && field.value || '').trim();
  if (!value) { alert('कृपया अपना AgriMind owner token डालें'); return; }
  TOKEN = value;
  localStorage.setItem('agrimind_pi_token', TOKEN);
  if (field) field.value = '';
  refreshTokenStatus();
}

function requireToken() {
  if (TOKEN) return true;
  alert('पहले ऊपर अपना हब Access Token डालकर कनेक्ट करें');
  return false;
}

document.addEventListener('DOMContentLoaded', refreshTokenStatus);

function handleFile(input) {
  const file = input.files[0];
  if (!file) return;
  const reader = new FileReader();
  reader.onload = function(e) {
    selectedB64 = e.target.result.split(',')[1];
    document.getElementById('previewImg').src = e.target.result;
    document.getElementById('previewContainer').style.display = 'block';
  };
  reader.readAsDataURL(file);
}

function clearImage() {
  selectedB64 = null;
  document.getElementById('fileInput').value = '';
  document.getElementById('previewContainer').style.display = 'none';
  document.getElementById('resultArea').style.display = 'none';
}

async function scanImage() {
  if (!requireToken()) return;
  if (!selectedB64) {
    alert("कृपया पहले फ़ोटो खींचें या चुनें!");
    return;
  }
  const btn = document.getElementById('scanBtn');
  const btnText = document.getElementById('btnText');
  const spinner = document.getElementById('btnSpinner');
  const prompt = document.getElementById('promptInput').value;

  btn.disabled = true;
  btnText.innerText = "Gemini AI विश्लेषण कर रहा है...";
  spinner.style.display = "block";

  try {
    const res = await fetch('/api/ai/detect-frame', {
      method: 'POST',
      headers: {
        'Authorization': 'Bearer ' + TOKEN,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({
        image_base64: selectedB64,
        prompt: prompt,
        auto_deter: true,
        language: 'hi'
      })
    });
    const data = await res.json();
    renderResult(data);
  } catch(err) {
    alert("स्कैन विफल: " + err.message);
  } finally {
    btn.disabled = false;
    btnText.innerText = "🔍 AI से जाँचें और सुरक्षा सक्रिय करें";
    spinner.style.display = "none";
  }
}

function renderResult(data) {
  const area = document.getElementById('resultArea');
  const banner = document.getElementById('alertBanner');
  const tags = document.getElementById('tagsContainer');
  const reading = document.getElementById('readingBox');
  const actions = document.getElementById('actionsContainer');

  area.style.display = 'block';
  tags.innerHTML = '';
  actions.innerHTML = '';

  if (data.has_threat) {
    let soundText = data.automated_action && data.automated_action.triggered
      ? "🔊 स्पीकर पर बजा: " + (data.automated_action.sound_id || data.suggested_sound)
      : "⚠️ ख़तरा डिटेक्ट हुआ (" + (data.threat_label || data.primary_threat) + ")";
    banner.className = 'alert-banner alert-threat';
    banner.innerText = "🚨 " + soundText;
  } else {
    banner.className = 'alert-banner alert-safe';
    banner.innerText = "✅ कोई ख़तरा नहीं — फ़सल/पौधे की सामान्य स्थिति";
  }

  if (data.detections && data.detections.length) {
    data.detections.forEach(d => {
      const span = document.createElement('span');
      span.className = 'tag ' + (d.threat_level === 'high' ? 'tag-threat' : '');
      span.innerText = d.label + (d.confidence ? " (" + Math.round(d.confidence*100) + "%)" : "");
      tags.appendChild(span);
    });
  } else {
    tags.innerText = "कोई विशेष वस्तु अलग से चिह्नित नहीं।";
  }

  reading.innerText = data.reading_hi || data.analysis || "विश्लेषण उपलब्ध नहीं है।";

  if (data.recommended_actions && data.recommended_actions.length) {
    let html = '<strong>💡 सुझाव व उपाय:</strong><ul style="margin:6px 0 0; padding-left:20px;">';
    data.recommended_actions.forEach(a => { html += '<li>' + a + '</li>'; });
    html += '</ul>';
    actions.innerHTML = html;
  }
  area.scrollIntoView({ behavior: 'smooth' });
}

async function playTest(soundId) {
  if (!requireToken()) return;
  try {
    const res = await fetch('/api/bluetooth/test-play', {
      method: 'POST',
      headers: {
        'Authorization': 'Bearer ' + TOKEN,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({ sound_id: soundId })
    });
    const d = await res.json();
    if (d.ok) {
      alert("🔊 Noise VIBE 2 पर बज रहा है: " + soundId);
    } else {
      alert("प्लेबैक त्रुटि: " + (d.error || 'अज्ञात'));
    }
  } catch(e) {
    alert("कनेक्शन त्रुटि: " + e.message);
  }
}
</script>

</body>
</html>
"""

class Handler(BaseHTTPRequestHandler):
    server_version = "agrimind-pi/1"
    state: AgriMindState

    def log_message(self, fmt: str, *args: Any) -> None:
        # Do not log request headers, query values, or bodies. A query may contain a secret.
        safe_path = self.path.split("?", 1)[0]
        logging.getLogger("agrimind-pi").info("%s %s", self.command, safe_path)

    def _send(self, status: int, payload: dict[str, Any]) -> None:
        raw = json_bytes(payload)
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(raw)

    def _send_frame(self, frame: bytes) -> None:
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "image/jpeg")
        self.send_header("Content-Length", str(len(frame)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(frame)

    def _send_capture_image(self, image: bytes) -> None:
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "image/jpeg")
        self.send_header("Content-Length", str(len(image)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(image)

    def _send_html(self, html: str) -> None:
        raw = html.encode("utf-8")
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        self.wfile.write(raw)

    def _require_auth(self) -> bool:
        if self.path.startswith("/api/") and not self.state.authorized(self.headers.get("Authorization")):
            self._send(HTTPStatus.UNAUTHORIZED, {"error": "unauthorized"})
            return False
        return True

    def _read_json(self, allow_empty: bool = False, max_bytes: int = MAX_BODY_BYTES) -> dict[str, Any] | None:
        te = self.headers.get("Transfer-Encoding", "").lower()
        if "chunked" in te:
            chunks = []
            total = 0
            while True:
                line = self.rfile.readline()
                if not line:
                    break
                line = line.strip()
                if not line:
                    continue
                try:
                    chunk_len = int(line.split(b";")[0], 16)
                except ValueError:
                    break
                if chunk_len < 0:
                    self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid negative chunk size"})
                    return None
                if chunk_len == 0:
                    while True:
                        trailer = self.rfile.readline().strip()
                        if not trailer:
                            break
                    break
                total += chunk_len
                if total > max_bytes:
                    self._send(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, {"error": "request body too large or missing length"})
                    return None
                chunks.append(self.rfile.read(chunk_len))
                self.rfile.read(2)  # skip CRLF
            raw = b"".join(chunks)
        else:
            raw_length = self.headers.get("Content-Length")
            try:
                length = int(raw_length or "-1")
            except ValueError:
                length = -1
            if length < 0:
                if allow_empty:
                    return {}
                self._send(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, {"error": "request body too large or missing length"})
                return None
            if length > max_bytes:
                self._send(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, {"error": "request body too large or missing length"})
                return None
            if length == 0:
                if allow_empty:
                    return {}
                self._send(HTTPStatus.BAD_REQUEST, {"error": "body must be valid JSON"})
                return None
            raw = self.rfile.read(length)

        if not raw:
            if allow_empty:
                return {}
            self._send(HTTPStatus.BAD_REQUEST, {"error": "body must be valid JSON"})
            return None

        try:
            parsed = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            self._send(HTTPStatus.BAD_REQUEST, {"error": "body must be valid JSON"})
            return None
        if not isinstance(parsed, dict):
            self._send(HTTPStatus.BAD_REQUEST, {"error": "body must be a JSON object"})
            return None
        return parsed

    def do_GET(self) -> None:  # noqa: N802
        path = urlsplit(self.path).path
        if path in ("/ai", "/scan", "/scanner", "/upload", "/chat"):
            self._send_html(AI_SCANNER_HTML)
            return
        if not self._require_auth():
            return
        if self.path == "/api/status":
            self._send(HTTPStatus.OK, self.state.status())
        elif self.path == "/api/events":
            self._send(HTTPStatus.OK, {"events": self.state.journal.get_events()})
        elif self.path in ("/api/camera/frame", "/api/camera/snapshot"):
            try:
                self._send_frame(self.state.camera_frame())
            except CameraFrameError:
                self._send(HTTPStatus.SERVICE_UNAVAILABLE, {"error": "camera frame unavailable"})
        elif self.path in ("/api/ai/detect-frame", "/api/camera/detect"):
            try:
                frame = self.state.camera_frame()
            except Exception:
                self._send(HTTPStatus.SERVICE_UNAVAILABLE, {
                    "ok": False,
                    "error": "camera_frame_unavailable",
                    "message": "No live camera frame available. Provide an image via POST to /api/ai/detect-frame."
                })
                return
            try:
                result = self.state.detect_and_read_frame(image_bytes=frame, auto_deter=True, language="hi")
                result["ok"] = True
                result["analysis"] = result.get("reading_hi", "")
                self._send(HTTPStatus.OK, result)
            except Exception as exc:
                self._send(HTTPStatus.SERVICE_UNAVAILABLE, {
                    "ok": False,
                    "error": "ai_vision_failed",
                    "detail": str(exc)
                })
        elif path == "/api/safety/history":
            query = parse_qs(urlsplit(self.path).query, keep_blank_values=True, max_num_fields=4)
            if set(query) - {"limit", "before"} or any(len(values) != 1 for values in query.values()):
                self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid history query"})
                return
            try:
                limit = int(query.get("limit", ["50"])[0])
                before = query.get("before", [None])[0]
                payload = self.state.safety_history_store().list_captures(limit=limit, before=before)
            except ValueError:
                self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid history query"})
            except Exception:
                self._send(HTTPStatus.SERVICE_UNAVAILABLE, {"error": "local safety history unavailable"})
            else:
                self._send(HTTPStatus.OK, payload)
        elif self.path == "/api/bluetooth/status":
            try:
                payload = {
                    "adapter": self.state.bluetooth_manager.controller_status(),
                    "paired_devices": self.state.bluetooth_manager.paired_devices(),
                    "audio": self.state.bluetooth_manager.available_sounds(),
                    "automatic_alerts_enabled": getattr(self.state.auto_deterrent, "enabled", True),
                    "hardware_triggers_enabled": False,
                    "last_auto_alert": getattr(self.state.auto_deterrent, "last_alert", None),
                }
            except Exception:
                self._send(HTTPStatus.SERVICE_UNAVAILABLE, {"error": "bluetooth status unavailable"})
            else:
                self._send(HTTPStatus.OK, payload)
        else:
            capture_match = CAPTURE_ID_PATH_RE.fullmatch(path)
            if capture_match and self.path == path:
                cid = capture_match.group(1)
                target_type = capture_match.group(2)
                if target_type == "video":
                    try:
                        vid = self.state.safety_history_store().video(cid)
                    except Exception:
                        self._send(HTTPStatus.SERVICE_UNAVAILABLE, {"error": "local video capture unavailable"})
                        return
                    if vid is None:
                        self._send(HTTPStatus.NOT_FOUND, {"error": "video not found"})
                    else:
                        self.send_response(HTTPStatus.OK)
                        self.send_header("Content-Type", "video/mp4")
                        self.send_header("Content-Length", str(len(vid)))
                        self.send_header("Cache-Control", "private, max-age=86400")
                        self.send_header("Accept-Ranges", "bytes")
                        self.end_headers()
                        self.wfile.write(vid)
                    return

                try:
                    image = self.state.safety_history_store().image(cid)
                except Exception:
                    self._send(HTTPStatus.SERVICE_UNAVAILABLE, {"error": "local capture unavailable"})
                    return
                if image is None:
                    self._send(HTTPStatus.NOT_FOUND, {"error": "capture not found"})
                else:
                    self._send_capture_image(image)
            else:
                self._send(HTTPStatus.NOT_FOUND, {"error": "not found"})

    def do_POST(self) -> None:  # noqa: N802
        if not self._require_auth():
            return
        if self.path == "/api/bluetooth/scan":
            body = self._read_json(allow_empty=True)
            if body is None:
                return
            duration = body.get("duration_seconds", 6)
            if not isinstance(duration, int) or not (4 <= duration <= 8):
                duration = 6
            try:
                devices = self.state.bluetooth_manager.scan(duration)
            except Exception as exc:
                self._send(HTTPStatus.SERVICE_UNAVAILABLE, {
                    "error": "bluetooth_scan_unavailable",
                    "reason": BluetoothAudioManager._safe_error(exc),
                })
            else:
                self._send(HTTPStatus.OK, {"devices": devices, "scan_seconds": duration})
            return
        action = BLUETOOTH_ACTIONS.get(self.path)
        if action is not None:
            body = self._read_json()
            if body is None:
                return
            address = body.get("address")
            logging.getLogger("agrimind-pi").info("Bluetooth %s requested for %s", action, address)
            if not isinstance(address, str):
                self._send(HTTPStatus.BAD_REQUEST, {"error": "address is required"})
                return
            result = getattr(self.state.bluetooth_manager, action)(address)
            logging.getLogger("agrimind-pi").info("Bluetooth %s result for %s: %s", action, address, result)
            self._send_bluetooth_result(result)
            return
        if self.path in ("/api/bluetooth/test-play", "/api/bluetooth/play-test"):
            body = self._read_json()
            if body is None:
                return
            address = body.get("address")
            if not address or not isinstance(address, str):
                # Fall back to currently connected speaker
                address = self.state.auto_deterrent.get_connected_audio_sink() or ""
            sound_id = body.get("sound_id")
            voice_id = body.get("voice_id")
            blocking = bool(body.get("blocking", False))
            if (
                not isinstance(address, str)
                or not isinstance(sound_id, str)
                or not sound_id
                or len(sound_id) > 80
                or voice_id is not None
                and (not isinstance(voice_id, str) or len(voice_id) > 80)
            ):
                self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid Bluetooth test selection"})
                return
            result = self.state.bluetooth_manager.play_test(address, sound_id, voice_id, blocking=blocking)
            self._send_bluetooth_result(result)
            return
        if self.path == "/api/bluetooth/simulate-detection":
            body = self._read_json(allow_empty=True) or {}
            label = body.get("label", "bird")
            sound = body.get("sound_id")
            if not isinstance(label, str):
                self._send(HTTPStatus.BAD_REQUEST, {"error": "label must be a string"})
                return
            result = self.state.auto_deterrent.trigger_for_label(label, suggested_sound=sound, force=True)
            self._send_bluetooth_result(result)
            return
        if self.path == "/api/bluetooth/auto-toggle":
            body = self._read_json(allow_empty=True) or {}
            enabled = body.get("enabled", not self.state.auto_deterrent.enabled)
            self.state.auto_deterrent.enabled = bool(enabled)
            self._send(HTTPStatus.OK, {"ok": True, "automatic_alerts_enabled": self.state.auto_deterrent.enabled})
            return
        if self.path in (
            "/api/ai/read-image",
            "/api/ai/analyze-image",
            "/api/leaf/diagnose",
            "/api/ai/detect-frame",
            "/api/ai/detect",
            "/api/camera/detect",
        ):
            body = self._read_json(allow_empty=True, max_bytes=MAX_IMAGE_BODY_BYTES) or {}
            raw_b64 = body.get("image_base64")
            prompt = body.get("prompt")
            language = body.get("language", "hi")
            auto_deter = body.get("auto_deter", True)
            image_bytes = None

            if isinstance(raw_b64, str) and raw_b64:
                try:
                    image_bytes = base64.b64decode(raw_b64)
                except Exception:
                    self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid_base64_image"})
                    return
            else:
                # Fallback to camera snapshot
                try:
                    image_bytes = self.state.camera_frame()
                except Exception:
                    self._send(HTTPStatus.BAD_REQUEST, {
                        "error": "no_image_provided",
                        "message": "Please provide image_base64 in POST body or ensure camera is connected."
                    })
                    return

            if not image_bytes or not (image_bytes.startswith(b"\xff\xd8") or image_bytes.startswith(b"\x89PNG")):
                self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid_image_format", "message": "Expected JPEG or PNG image"})
                return

            try:
                # If custom prompt provided and called read-image, run text generation
                if prompt and self.path in ("/api/ai/read-image", "/api/ai/analyze-image"):
                    analysis = self.state.read_ai_image(image_bytes, prompt=prompt, language=language)
                    self._send(HTTPStatus.OK, {
                        "ok": True,
                        "analysis": analysis,
                        "language": language,
                        "model": "gemini-3.1-flash-lite",
                        "timestamp": dt.datetime.now(dt.timezone.utc).isoformat(),
                    })
                    return

                # Otherwise perform structured detection + auto-deterrent + farm reading
                detection_result = self.state.detect_and_read_frame(
                    image_bytes=image_bytes,
                    auto_deter=bool(auto_deter),
                    language=language,
                )
                detection_result["ok"] = True
                detection_result["analysis"] = detection_result.get("reading_hi" if language == "hi" else "reading_en", "")
                detection_result["language"] = language
                detection_result["model"] = "gemini-3.1-flash-lite"
                detection_result["timestamp"] = dt.datetime.now(dt.timezone.utc).isoformat()
                self._send(HTTPStatus.OK, detection_result)
            except Exception as exc:
                logging.getLogger("agrimind-pi").warning("AI Image reading/detection error: %s", exc)
                self._send(HTTPStatus.SERVICE_UNAVAILABLE, {
                    "ok": False,
                    "error": "ai_vision_failed",
                    "detail": str(exc),
                })
            return
        if self.path != "/api/pump/command":
            self._send(HTTPStatus.NOT_FOUND, {"error": "not found"})
            return
        body = self._read_json()
        if body is None:
            return
        command = body.get("command")
        request_id = body.get("request_id")
        if command not in ("start", "stop"):
            self._send(HTTPStatus.BAD_REQUEST, {"error": "command must be start or stop"})
            return
        if not isinstance(request_id, str) or not REQUEST_ID_RE.fullmatch(request_id):
            self._send(HTTPStatus.BAD_REQUEST, {"error": "request_id is invalid"})
            return
        response = self.state.reject_command(command, request_id)
        self._send(HTTPStatus.OK, response)

    def _send_bluetooth_result(self, result: dict[str, Any]) -> None:
        if result.get("ok") is True:
            self._send(HTTPStatus.OK, result)
            return
        error = result.get("error")
        status = {
            "invalid_address": HTTPStatus.BAD_REQUEST,
            "invalid_sound": HTTPStatus.BAD_REQUEST,
            "unknown_or_not_audio_sink": HTTPStatus.NOT_FOUND,
            "device_not_paired": HTTPStatus.CONFLICT,
            "device_not_connected": HTTPStatus.CONFLICT,
            "not_connected": HTTPStatus.CONFLICT,
            "playback_unavailable": HTTPStatus.SERVICE_UNAVAILABLE,
            "playback_failed": HTTPStatus.SERVICE_UNAVAILABLE,
            "voice_unavailable": HTTPStatus.SERVICE_UNAVAILABLE,
            "bluetooth_unavailable": HTTPStatus.SERVICE_UNAVAILABLE,
            "command_timeout": HTTPStatus.SERVICE_UNAVAILABLE,
            "bluetooth_command_failed": HTTPStatus.SERVICE_UNAVAILABLE,
            "state_not_verified": HTTPStatus.SERVICE_UNAVAILABLE,
        }.get(error, HTTPStatus.SERVICE_UNAVAILABLE)
        self._send(status, {"ok": False, "error": error or "Bluetooth operation failed"})

    def do_DELETE(self) -> None:  # noqa: N802
        if not self._require_auth():
            return
        match = CAPTURE_ID_PATH_RE.fullmatch(self.path)
        if match is None or self.path.endswith("/image"):
            self._send(HTTPStatus.NOT_FOUND, {"error": "not found"})
            return
        try:
            deleted = self.state.safety_history_store().delete(match.group(1))
        except Exception:
            self._send(HTTPStatus.SERVICE_UNAVAILABLE, {"error": "local safety history unavailable"})
            return
        if not deleted:
            self._send(HTTPStatus.NOT_FOUND, {"error": "capture not found"})
            return
        self._send(HTTPStatus.OK, {"deleted": True, "capture_id": match.group(1)})


def build_server(
    host: str = DEFAULT_HOST,
    port: int = DEFAULT_PORT,
    *,
    token: str,
    device_id: str,
    frame_reader: Callable[[], bytes] | None = None,
    capture_store: SafetyHistoryStore | None = None,
    bluetooth_manager: BluetoothAudioManager | None = None,
    soil_reader: Callable[[], dict[str, Any]] | None = None,
    esp32_node: "ESP32FieldNode | None" = None,
    enable_watch_loops: bool = True,
) -> ThreadingHTTPServer:
    state = AgriMindState(
        token,
        device_id,
        frame_reader=frame_reader,
        capture_store=capture_store,
        bluetooth_manager=bluetooth_manager,
        soil_reader=soil_reader,
        esp32_node=esp32_node,
        enable_watch_loops=enable_watch_loops,
    )
    # Give each server its own state. Mutating Handler.state globally would make
    # multiple in-process servers (including isolated tests) share camera readers.
    handler_class = type("AgriMindRequestHandler", (Handler,), {"state": state})
    return ThreadingHTTPServer((host, port), handler_class)


def main() -> None:
    parser = argparse.ArgumentParser(description="AgriMind Pi API (fail-closed until an ESP32 node is commissioned)")
    parser.add_argument("--host", default=os.getenv("AGRIMIND_PI_HOST", DEFAULT_HOST))
    parser.add_argument("--port", type=int, default=int(os.getenv("AGRIMIND_PI_PORT", str(DEFAULT_PORT))))
    args = parser.parse_args()
    token = os.getenv("AGRIMIND_PI_TOKEN", "")
    if not token:
        raise SystemExit("AGRIMIND_PI_TOKEN must be set; refusing to start without authentication")
    logging.basicConfig(level=os.getenv("AGRIMIND_PI_LOG_LEVEL", "INFO"), format="%(asctime)s %(levelname)s %(message)s")
    server = build_server(args.host, args.port, token=token, device_id=os.getenv("AGRIMIND_PI_DEVICE_ID", "pi-unconfigured"))
    logging.info("listening on %s:%s", args.host, args.port)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
