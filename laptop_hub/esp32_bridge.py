"""Flexible ESP32 Wi-Fi & Serial Bridge for AgriMind Laptop Hub."""
from __future__ import annotations

import datetime as dt
import ipaddress
import json
import os
import subprocess
import threading
import urllib.request
from http import HTTPStatus
from pathlib import Path
from typing import Any

SOIL_WET_ADC = 1050
SOIL_DRY_ADC = 4095
from hub_paths import DATA_DIR

DEFAULT_CONFIG_PATH = DATA_DIR / "esp32_config.json"
_DIRECT_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def _unavailable_reading(reason: str = "esp32_unreachable") -> dict[str, Any]:
    return {
        "state": "unavailable",
        "reason": reason,
        "raw_adc": None,
        "estimated_percent": None,
        "category": None,
        "updated_at": None,
        "age_seconds": None,
        "calibration": {"wet_adc": SOIL_WET_ADC, "dry_adc": SOIL_DRY_ADC},
        "source": "laptop-esp32-bridge",
    }


def _normalize_url(raw: str) -> str:
    val = raw.strip().rstrip("/")
    if not val:
        return ""
    if not (val.startswith("http://") or val.startswith("https://")):
        val = "http://" + val
    return val


def _detect_local_subnet_prefix() -> str | None:
    try:
        res = subprocess.run(
            ["ip", "-4", "route", "get", "1.1.1.1"],
            capture_output=True,
            text=True,
            timeout=1.5,
        )
        parts = res.stdout.split()
        if "src" in parts:
            src_ip = parts[parts.index("src") + 1]
            net = ipaddress.IPv4Network(f"{src_ip}/24", strict=False)
            return str(net.network_address).rsplit(".", 1)[0]
    except Exception:
        pass
    return None


class LaptopESP32Bridge:
    """Polls ESP32 or local serial dashboard without freezing server threads."""

    def __init__(self, config_path: Path | str | None = None, start_thread: bool = True) -> None:
        self.config_path = Path(config_path or DEFAULT_CONFIG_PATH)
        self.config_path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self._esp32_url = _normalize_url(os.getenv("AGRIMIND_ESP32_URL", ""))
        self._load_saved_url()
        self._active_url: str | None = None
        self._reading: dict[str, Any] = _unavailable_reading("no_sensor_sample")
        self._pump_state: str = "off"
        self._pump_known: bool = False
        self._running = True
        self._wake_event = threading.Event()
        if start_thread:
            self._thread = threading.Thread(target=self._loop, daemon=True, name="laptop-esp32-poller")
            self._thread.start()
        else:
            self._thread = None

    def _load_saved_url(self) -> None:
        if not self._esp32_url and self.config_path.is_file():
            try:
                data = json.loads(self.config_path.read_text(encoding="utf-8"))
                self._esp32_url = _normalize_url(str(data.get("esp32_url", "")))
            except Exception:
                pass

    def get_config(self) -> dict[str, Any]:
        with self._lock:
            return {
                "esp32_url": self._esp32_url,
                "active_url": self._active_url,
                "pump_state": self._pump_state,
                "pump_known": self._pump_known,
                "candidates": self._candidate_urls(),
            }

    def set_esp32_url(self, url: str) -> dict[str, Any]:
        norm = _normalize_url(url)
        with self._lock:
            self._esp32_url = norm
            self._active_url = None
            self.config_path.write_text(
                json.dumps({"esp32_url": norm}, indent=2),
                encoding="utf-8",
            )
        self._wake_event.set()
        return self.get_config()

    def _candidate_urls(self) -> list[str]:
        candidates: list[str] = []
        if self._esp32_url:
            candidates.append(self._esp32_url)
        for default in ("http://agrimind.local", "http://esp32.local"):
            if default not in candidates:
                candidates.append(default)
        return candidates

    def get_soil_reading(self) -> dict[str, Any]:
        with self._lock:
            return dict(self._reading)

    def get_pump_info(self) -> tuple[str, bool]:
        with self._lock:
            return self._pump_state, self._pump_known

    def get_pump_state(self) -> str:
        with self._lock:
            return self._pump_state

    def set_pump_state(self, state: str, known: bool = True) -> None:
        with self._lock:
            self._pump_state = state
            self._pump_known = known

    @staticmethod
    def parse_esp32_status(data: dict[str, Any]) -> tuple[dict[str, Any], str | None]:
        """Parse either rich AgriMind ESP32 telemetry OR simple wifi_switch.ino JSON."""
        now = dt.datetime.now().astimezone()
        pump_state: str | None = None
        if "pump" in data or "pump_state" in data:
            p = data.get("pump", data.get("pump_state", "off"))
            pump_state = "on" if (p is True or str(p).lower() == "on") else "off"
        elif "state" in data and isinstance(data["state"], bool):
            pump_state = "on" if data["state"] else "off"

        if "soil_raw" in data or "soil_percent" in data:
            raw = int(data.get("soil_raw", SOIL_DRY_ADC))
            pct = max(0, min(100, int(data.get("soil_percent", 0))))
            cat = data.get("category") or ("dry" if pct < 20 else ("moist" if pct < 70 else "wet"))
            reading = {
                "state": "fresh",
                "reason": None,
                "raw_adc": raw,
                "estimated_percent": pct,
                "category": cat,
                "updated_at": now.isoformat(timespec="seconds"),
                "age_seconds": 1,
                "calibration": {"wet_adc": SOIL_WET_ADC, "dry_adc": SOIL_DRY_ADC},
                "source": "esp32-live-hardware",
            }
            return reading, pump_state

        return _unavailable_reading("relay_only_no_soil_sensor"), pump_state

    def _poll_once(self) -> tuple[dict[str, Any], str | None, bool, str | None]:
        # 1. Local serial soil dashboard on loopback 5000 if active
        try:
            req = urllib.request.Request("http://127.0.0.1:5000/api/data", headers={"Accept": "application/json"})
            with _DIRECT_OPENER.open(req, timeout=0.35) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            if data.get("connected") and data.get("raw") is not None:
                raw = int(data.get("raw", SOIL_DRY_ADC))
                pct = max(0, min(100, int(data.get("moisture_percent", 0))))
                now = dt.datetime.now().astimezone()
                return (
                    {
                        "state": "fresh",
                        "reason": None,
                        "raw_adc": raw,
                        "estimated_percent": pct,
                        "category": "dry" if pct < 20 else ("moist" if pct < 70 else "wet"),
                        "updated_at": now.isoformat(timespec="seconds"),
                        "age_seconds": 1,
                        "calibration": {"wet_adc": SOIL_WET_ADC, "dry_adc": SOIL_DRY_ADC},
                        "source": "esp32-serial-dashboard",
                    },
                    None,
                    False,
                    "http://127.0.0.1:5000",
                )
        except Exception:
            pass

        # 2. HTTP polling against configured / mDNS ESP32 hosts
        for host in self._candidate_urls():
            try:
                req = urllib.request.Request(f"{host}/status", headers={"Accept": "application/json"})
                with _DIRECT_OPENER.open(req, timeout=0.6) as resp:
                    data = json.loads(resp.read().decode("utf-8"))
                if isinstance(data, dict):
                    reading, pump = self.parse_esp32_status(data)
                    return reading, pump, (pump is not None), host
            except Exception:
                continue

        return _unavailable_reading("esp32_unreachable"), None, False, None

    def _node_headers(self, *, mutate: bool = False) -> dict[str, str]:
        headers = {"Accept": "application/json"}
        token = os.getenv("AGRIMIND_ESP32_TOKEN", "").strip()
        if mutate and token:
            headers["X-Node-Token"] = token
            headers["Content-Type"] = "application/json"
        return headers

    def send_pump_action(self, command: str) -> tuple[bool, str, str]:
        """Execute start/stop on the commissioned ESP32 node.

        Mutations are POST-only and carry the shared node token, matching the
        hardened firmware. A missing token is reported instead of silently
        failing against an unauthenticated endpoint.
        """
        action = "on" if command == "start" else "off"
        if not os.getenv("AGRIMIND_ESP32_TOKEN", "").strip():
            return False, self.get_pump_state(), "esp32_token_not_configured"
        for host in self._candidate_urls():
            try:
                req = urllib.request.Request(
                    f"{host}/pump/{action}",
                    data=b"{}",
                    headers=self._node_headers(mutate=True),
                    method="POST",
                )
                with _DIRECT_OPENER.open(req, timeout=1.8) as resp:
                    if resp.status == HTTPStatus.OK:
                        self.set_pump_state(action, True)
                        return True, action, f"pump_{'started' if action == 'on' else 'stopped'}"
            except Exception:
                pass

            # Fallback for wifi_switch.ino (/status + /toggle)
            try:
                req_s = urllib.request.Request(f"{host}/status", headers={"Accept": "application/json"})
                with _DIRECT_OPENER.open(req_s, timeout=1.2) as resp_s:
                    cur = json.loads(resp_s.read().decode("utf-8"))
                if isinstance(cur, dict) and isinstance(cur.get("state"), bool):
                    want = command == "start"
                    if cur["state"] == want:
                        self.set_pump_state(action, True)
                        return True, action, f"pump_{'started' if action == 'on' else 'stopped'}"
                    req_t = urllib.request.Request(
                        f"{host}/toggle", data=b"{}", headers=self._node_headers(mutate=True), method="POST"
                    )
                    with _DIRECT_OPENER.open(req_t, timeout=1.5) as resp_t:
                        after = json.loads(resp_t.read().decode("utf-8"))
                    actual = "on" if after.get("state") else "off"
                    self.set_pump_state(actual, True)
                    return actual == action, actual, f"pump_{'started' if actual == 'on' else 'stopped'}"
            except Exception:
                continue

        return False, self.get_pump_state(), "controller_unreachable"

    def _loop(self) -> None:
        while self._running:
            self._wake_event.clear()
            try:
                reading, pump, known, active = self._poll_once()
                with self._lock:
                    self._active_url = active
                    self._reading = reading
                    self._pump_known = known
                    if pump is not None:
                        self._pump_state = pump
            except Exception:
                pass
            self._wake_event.wait(2.5)
