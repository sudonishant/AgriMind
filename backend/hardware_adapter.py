"""Optional, fail-closed local hardware adapters for AgriMind.

This module is deliberately independent of the web application. It is not a
certified safety controller: use appropriately rated external interlocks and
protection, and validate wiring and limits before connecting a load.
"""
from __future__ import annotations

import io
import json
import math
import os
import queue
import threading
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Mapping, Optional


class HardwareUnavailable(RuntimeError):
    """Requested hardware function is not safely configured or available."""


class TelemetryError(ValueError):
    """Sensor telemetry is malformed, stale, or outside configured bounds."""


_SENSOR_KEYS = ("pressure_bar", "motor_current_a", "supply_voltage_v", "flow_rate_lpm")


@dataclass(frozen=True)
class SafeLimits:
    pressure_bar: tuple[float, float]
    motor_current_a: tuple[float, float]
    supply_voltage_v: tuple[float, float]
    flow_rate_lpm: tuple[float, float]

    @classmethod
    def from_env(cls) -> Optional["SafeLimits"]:
        names = {
            "pressure_bar": ("AGRIMIND_PUMP_PRESSURE_MIN_BAR", "AGRIMIND_PUMP_PRESSURE_MAX_BAR"),
            "motor_current_a": ("AGRIMIND_PUMP_CURRENT_MIN_A", "AGRIMIND_PUMP_CURRENT_MAX_A"),
            "supply_voltage_v": ("AGRIMIND_PUMP_VOLTAGE_MIN_V", "AGRIMIND_PUMP_VOLTAGE_MAX_V"),
            "flow_rate_lpm": ("AGRIMIND_PUMP_FLOW_MIN_LPM", "AGRIMIND_PUMP_FLOW_MAX_LPM"),
        }
        if any(k not in os.environ for pair in names.values() for k in pair):
            return None
        try:
            vals = {field: (float(os.environ[low]), float(os.environ[high]))
                    for field, (low, high) in names.items()}
            if any(not all(math.isfinite(v) for v in pair) or pair[0] >= pair[1]
                   for pair in vals.values()):
                return None
            return cls(**vals)
        except (TypeError, ValueError, OverflowError):
            return None

    def validate(self, telemetry: Mapping[str, Any]) -> None:
        for field in _SENSOR_KEYS:
            value = telemetry[field]
            bounds = getattr(self, field)
            if value < 0 or value < bounds[0] or value > bounds[1]:
                raise TelemetryError(f"{field} outside configured safe range")

    def validate_preflight(self, telemetry: Mapping[str, Any]) -> None:
        """Validate safe OFF-state readings without requiring pump-on minima."""
        for field in _SENSOR_KEYS:
            value = telemetry[field]
            low, high = getattr(self, field)
            if value > high or value < 0:
                raise TelemetryError(f"{field} outside configured preflight safe range")
            if field == "supply_voltage_v" and value < low:
                raise TelemetryError("supply_voltage_v outside configured safe range")


def _parse_bool(value: str, *, default: bool = False) -> bool:
    lowered = value.strip().lower()
    if lowered in {"true", "1", "yes", "on"}:
        return True
    if lowered in {"false", "0", "no", "off"}:
        return False
    return default


def _read_json_sensor_file(path: str) -> Mapping[str, Any]:
    try:
        with open(path, "r", encoding="utf-8") as handle:
            value = json.load(handle, parse_constant=lambda value: (_ for _ in ()).throw(ValueError(value)))
    except (OSError, ValueError, TypeError) as exc:
        raise TelemetryError("sensor JSON file unavailable or invalid") from exc
    if not isinstance(value, dict):
        raise TelemetryError("sensor JSON must be an object")
    return value


class PumpAdapter:
    """Optional Raspberry Pi GPIO pump adapter.

    Constructing without all required configuration produces an unavailable,
    OFF adapter. GPIO is only initialized with explicit opt-in, a real sensor
    reader, all installation-specific bounds, and a validated runtime limit.
    ``gpio_factory`` exists for safe unit testing and dependency injection.
    """

    def __init__(self, *, enabled: bool = False, pin: Optional[int] = None,
                 active_high: bool = True,
                 telemetry_reader: Optional[Callable[[], Mapping[str, Any]]] = None,
                 limits: Optional[SafeLimits] = None,
                 max_runtime_seconds: float = 60.0,
                 sensor_max_age_seconds: float = 5.0,
                 startup_grace_seconds: float = 3.0,
                 sensor_read_timeout_seconds: float = 1.0,
                 gpio_factory: Optional[Callable[[int, bool], Any]] = None):
        self._lock = threading.RLock()
        self._reader_setup_lock = threading.Lock()
        self._reader_queue: queue.Queue = queue.Queue(maxsize=1)
        self._reader_thread: Optional[threading.Thread] = None
        self._device: Any = None
        self._running = False
        # Process restart must never restore permission to energize the pump.
        self._tripped = True
        self._fault: Optional[str] = "BOOT_INTERLOCK_RESET_REQUIRED"
        self._closed = False
        self._starting = False
        self._state_generation = 0
        self._stop_event: Optional[threading.Event] = None
        self._watchdog_thread: Optional[threading.Thread] = None
        self._runtime_thread: Optional[threading.Thread] = None
        self._started_monotonic: Optional[float] = None
        self._last_telemetry_at: Optional[str] = None
        self._unavailable_reason = "hardware is not configured"
        self._limits = limits
        self._reader = telemetry_reader
        self._max_runtime = float(max_runtime_seconds)
        self._sensor_max_age = float(sensor_max_age_seconds)
        self._startup_grace = float(startup_grace_seconds)
        self._sensor_read_timeout = float(sensor_read_timeout_seconds)
        if (not math.isfinite(self._max_runtime) or self._max_runtime <= 0 or self._max_runtime > 3600
                or not math.isfinite(self._sensor_max_age) or self._sensor_max_age <= 0
                or not math.isfinite(self._startup_grace) or self._startup_grace < 0
                or self._startup_grace > 60
                or not math.isfinite(self._sensor_read_timeout) or self._sensor_read_timeout <= 0
                or self._sensor_read_timeout > 30):
            self._unavailable_reason = "invalid runtime, startup grace, read timeout, or sensor freshness configuration"
            return
        if not enabled:
            return
        if isinstance(pin, bool) or not isinstance(pin, int) or pin < 0:
            self._unavailable_reason = "GPIO pin is not configured"
            return
        if self._reader is None or self._limits is None:
            self._unavailable_reason = "sensor reader and all explicit safe limits are required"
            return
        try:
            factory = gpio_factory
            if factory is None:
                from gpiozero import DigitalOutputDevice  # optional dependency, loaded only when enabled
                factory = lambda gpio_pin, polarity: DigitalOutputDevice(
                    gpio_pin, active_high=polarity, initial_value=False)
            self._device = factory(pin, active_high)
            # Explicitly command inactive after initialization; never assume device defaults.
            self._device.off()
            self._unavailable_reason = ""
        except Exception as exc:
            self._unavailable_reason = f"GPIO initialization failed ({type(exc).__name__})"
            if self._device is not None:
                try:
                    self._device.off()
                except Exception:
                    pass
                try:
                    self._device.close()
                except Exception:
                    pass
                self._device = None

    @classmethod
    def from_env(cls, *, telemetry_reader: Optional[Callable[[], Mapping[str, Any]]] = None,
                 gpio_factory: Optional[Callable[[int, bool], Any]] = None) -> "PumpAdapter":
        """Build from AGRIMIND_* environment; sensor callback overrides file config."""
        enabled = _parse_bool(os.getenv("AGRIMIND_GPIO_ENABLED", "false"))
        polarity_text = os.getenv("AGRIMIND_PUMP_ACTIVE_HIGH", "").strip().lower()
        if enabled and polarity_text not in {"true", "1", "yes", "on", "false", "0", "no", "off"}:
            # Never guess relay polarity when hardware has explicitly been enabled.
            enabled = False
        reader = telemetry_reader
        if reader is None:
            sensor_path = os.getenv("AGRIMIND_SENSOR_JSON_PATH", "").strip()
            if sensor_path:
                reader = lambda: _read_json_sensor_file(sensor_path)
        try:
            raw_pin = os.getenv("AGRIMIND_PUMP_GPIO_PIN", "")
            pin = int(raw_pin) if raw_pin else None
        except ValueError:
            pin = None
        try:
            max_runtime = float(os.getenv("AGRIMIND_PUMP_MAX_RUNTIME_SECONDS", "60"))
            max_age = float(os.getenv("AGRIMIND_SENSOR_MAX_AGE_SECONDS", "5"))
            startup_grace = float(os.getenv("AGRIMIND_PUMP_STARTUP_GRACE_SECONDS", "3"))
            read_timeout = float(os.getenv("AGRIMIND_SENSOR_READ_TIMEOUT_SECONDS", "1"))
        except ValueError:
            max_runtime, max_age, startup_grace, read_timeout = (float("nan"),) * 4
        return cls(enabled=enabled, pin=pin,
                   active_high=_parse_bool(os.getenv("AGRIMIND_PUMP_ACTIVE_HIGH", "true"), default=True),
                   telemetry_reader=reader, limits=SafeLimits.from_env(),
                   max_runtime_seconds=max_runtime, sensor_max_age_seconds=max_age,
                   startup_grace_seconds=startup_grace,
                   sensor_read_timeout_seconds=read_timeout,
                   gpio_factory=gpio_factory)

    @property
    def available(self) -> bool:
        with self._lock:
            return self._device is not None and not self._closed

    def _bounded_reader_call(self) -> Mapping[str, Any]:
        """Run at most one untrusted sensor callback on an isolated daemon worker."""
        if self._reader is None:
            raise TelemetryError("sensor reader is missing")
        with self._reader_setup_lock:
            if self._reader_thread is None:
                self._reader_thread = threading.Thread(
                    target=self._reader_worker, name="agrimind-sensor-reader", daemon=True)
                self._reader_thread.start()
        request = {"deadline": time.monotonic() + self._sensor_read_timeout,
                   "done": threading.Event(), "result": None, "error": None}
        try:
            self._reader_queue.put_nowait(request)
        except queue.Full as exc:
            raise TelemetryError("sensor reader is busy") from exc
        if not request["done"].wait(self._sensor_read_timeout):
            raise TelemetryError("sensor reader timed out")
        if request["error"] is not None:
            raise TelemetryError("sensor reader failed") from request["error"]
        return request["result"]

    def _reader_worker(self) -> None:
        while True:
            request = self._reader_queue.get()
            try:
                if time.monotonic() >= request["deadline"]:
                    request["error"] = TimeoutError("sensor request expired before execution")
                else:
                    try:
                        request["result"] = self._reader()
                    except Exception as exc:
                        request["error"] = exc
            finally:
                request["done"].set()
                self._reader_queue.task_done()

    def _validated_telemetry(self, *, operating: bool = True) -> Mapping[str, Any]:
        if self._reader is None or self._limits is None:
            raise TelemetryError("sensor reader or explicit safe limits are missing")
        try:
            data = self._bounded_reader_call()
        except TelemetryError:
            raise
        except Exception as exc:
            raise TelemetryError("sensor reader failed") from exc
        if not isinstance(data, Mapping):
            raise TelemetryError("sensor reading must be an object")
        if set(data.keys()) != {"timestamp", *_SENSOR_KEYS}:
            raise TelemetryError("sensor reading must contain exactly timestamp and the four required fields")
        timestamp = data.get("timestamp")
        if not isinstance(timestamp, str) or not timestamp.strip():
            raise TelemetryError("timezone-aware sensor timestamp is required")
        try:
            parsed = datetime.fromisoformat(timestamp.strip().replace("Z", "+00:00"))
        except (ValueError, OverflowError) as exc:
            raise TelemetryError("invalid sensor timestamp") from exc
        if parsed.tzinfo is None or parsed.utcoffset() is None:
            raise TelemetryError("sensor timestamp must include timezone")
        now = datetime.now(timezone.utc)
        age = (now - parsed.astimezone(timezone.utc)).total_seconds()
        if age < -1.0 or age > self._sensor_max_age:
            raise TelemetryError("sensor telemetry is future-dated or stale")
        normalized: dict[str, Any] = {"timestamp": parsed.astimezone(timezone.utc).isoformat()}
        for key in _SENSOR_KEYS:
            value = data.get(key)
            if isinstance(value, bool) or not isinstance(value, (int, float)):
                raise TelemetryError(f"{key} must be a numeric sensor value")
            try:
                number = float(value)
            except (ValueError, OverflowError) as exc:
                raise TelemetryError(f"{key} must be a finite sensor value") from exc
            if not math.isfinite(number):
                raise TelemetryError(f"{key} must be finite")
            normalized[key] = number
        if operating:
            self._limits.validate(normalized)
        else:
            self._limits.validate_preflight(normalized)
        with self._lock:
            self._last_telemetry_at = normalized["timestamp"]
        return normalized

    def _force_off_locked(self) -> None:
        self._running = False
        event = self._stop_event
        self._stop_event = None
        if event is not None:
            event.set()
        if self._device is not None:
            self._device.off()

    def _trip_locked(self, reason: str) -> None:
        # A failed OFF command is not hidden; trip remains latched regardless.
        self._tripped = True
        if not self._fault:
            self._fault = reason[:160]
        try:
            self._force_off_locked()
        except Exception:
            self._unavailable_reason = "GPIO OFF command failed"

    def _watchdog(self, stop_event: threading.Event, started: float) -> None:
        """Poll telemetry without holding the lock needed by OFF and status calls."""
        poll_interval = min(0.5, max(0.05, self._sensor_max_age / 4.0))
        while not stop_event.wait(poll_interval):
            with self._lock:
                if not self._running or self._stop_event is not stop_event:
                    return
                if time.monotonic() - started >= self._max_runtime:
                    self._trip_locked("MAX_RUNTIME_EXCEEDED")
                    return
                operating = time.monotonic() - started >= self._startup_grace
            reason: Optional[str] = None
            try:
                self._validated_telemetry(operating=operating)
            except TelemetryError as exc:
                reason = f"WATCHDOG_TELEMETRY: {exc}"
            with self._lock:
                if not self._running or self._stop_event is not stop_event:
                    return
                # A read that completes at/after the deadline cannot postpone the cutoff.
                if time.monotonic() - started >= self._max_runtime:
                    reason = "MAX_RUNTIME_EXCEEDED"
                if reason is not None:
                    self._trip_locked(reason)
                    return

    def _runtime_cutoff(self, stop_event: threading.Event, started: float) -> None:
        """Hard software deadline on a separate daemon, never dependent on sensor I/O."""
        if stop_event.wait(self._max_runtime):
            return
        with self._lock:
            if self._running and self._stop_event is stop_event:
                self._trip_locked("MAX_RUNTIME_EXCEEDED")

    def start(self) -> dict[str, Any]:
        with self._lock:
            if not self.available:
                raise HardwareUnavailable(self._unavailable_reason or "GPIO output unavailable")
            if self._tripped:
                raise HardwareUnavailable(f"pump trip latched: {self._fault}")
            if self._closed:
                raise HardwareUnavailable("adapter is closed")
            if self._running:
                # An idempotent ON request must not reset/extend the watchdog timer.
                return self.status()
            if self._starting:
                raise HardwareUnavailable("pump start is already in progress")
            self._starting = True
            generation = self._state_generation
        try:
            # OFF-state readings need only satisfy preflight bounds; flow/current/
            # pressure minima are enforced after the explicitly bounded grace.
            self._validated_telemetry(operating=False)
        except Exception as exc:
            with self._lock:
                if generation == self._state_generation:
                    self._starting = False
                    self._trip_locked(f"START_REJECTED: {exc}")
            raise HardwareUnavailable("pump start rejected; output commanded OFF and trip latched") from exc
        with self._lock:
            if generation != self._state_generation or self._tripped or self._closed:
                self._starting = False
                raise HardwareUnavailable("pump start canceled by OFF, reset, or shutdown")
            try:
                self._device.on()
            except Exception as exc:
                self._starting = False
                self._trip_locked(f"START_REJECTED: {exc}")
                raise HardwareUnavailable("pump start rejected; output commanded OFF and trip latched") from exc
            self._starting = False
            self._running = True
            started = time.monotonic()
            self._started_monotonic = started
            stop_event = threading.Event()
            self._stop_event = stop_event
            self._watchdog_thread = threading.Thread(target=self._watchdog,
                                                     args=(stop_event, started),
                                                     name="agrimind-pump-watchdog", daemon=True)
            self._watchdog_thread.start()
            self._runtime_thread = threading.Thread(target=self._runtime_cutoff,
                                                    args=(stop_event, started),
                                                    name="agrimind-pump-runtime-cutoff", daemon=True)
            self._runtime_thread.start()
            return self.status()

    def stop(self) -> dict[str, Any]:
        """Command OFF, even if not configured; never clears a trip."""
        with self._lock:
            self._state_generation += 1
            self._starting = False
            try:
                self._force_off_locked()
            except Exception as exc:
                self._tripped = True
                self._fault = self._fault or "GPIO_OFF_FAILED"
                self._unavailable_reason = "GPIO OFF command failed"
                raise HardwareUnavailable("failed to command pump OFF") from exc
            return self.status()

    def reset_trip(self) -> dict[str, Any]:
        """Clear a latch only after a fresh, safe OFF-state preflight reading."""
        with self._lock:
            if not self.available:
                raise HardwareUnavailable(self._unavailable_reason or "GPIO output unavailable")
            self._state_generation += 1
            generation = self._state_generation
            self._starting = False
            try:
                self._force_off_locked()
            except Exception as exc:
                self._trip_locked(f"RESET_REJECTED: {exc}")
                raise HardwareUnavailable("safe reset rejected; trip remains latched and output OFF") from exc
        try:
            self._validated_telemetry(operating=False)
        except Exception as exc:
            with self._lock:
                self._trip_locked(f"RESET_REJECTED: {exc}")
            raise HardwareUnavailable("safe reset rejected; trip remains latched and output OFF") from exc
        with self._lock:
            if generation != self._state_generation or self._closed:
                raise HardwareUnavailable("safe reset canceled by OFF or shutdown")
            try:
                self._force_off_locked()
            except Exception as exc:
                self._trip_locked(f"RESET_REJECTED: {exc}")
                raise HardwareUnavailable("safe reset rejected; trip remains latched and output OFF") from exc
            self._tripped = False
            self._fault = None
            return self.status()

    def telemetry_status(self) -> dict[str, Any]:
        """Return freshness metadata only from the configured trusted sensor reader."""
        try:
            with self._lock:
                operating = (self._running and self._started_monotonic is not None
                             and time.monotonic() - self._started_monotonic >= self._startup_grace)
            reading = self._validated_telemetry(operating=operating)
            return {"available": True, "fresh": True, "observed_at": reading["timestamp"],
                    "source": "trusted_sensor_reader"}
        except TelemetryError:
            return {"available": False, "fresh": False, "observed_at": None,
                    "source": None}

    def status(self) -> dict[str, Any]:
        with self._lock:
            return {"connected": self._device is not None and not self._closed,
                    "configured": self._device is not None,
                    "is_running": self._running,
                    "has_tripped": self._tripped,
                    "active_fault": self._fault,
                    "last_telemetry_at": self._last_telemetry_at,
                    "max_runtime_seconds": self._max_runtime,
                    "physical_output_verified": False,
                    "unavailable_reason": self._unavailable_reason or None}

    def close(self) -> None:
        """Thread-safe, best-effort OFF and GPIO cleanup; idempotent."""
        with self._lock:
            if self._closed:
                return
            self._state_generation += 1
            self._starting = False
            try:
                self._force_off_locked()
            except Exception:
                self._tripped = True
                self._fault = self._fault or "GPIO_OFF_FAILED_DURING_CLEANUP"
            device, self._device = self._device, None
            self._closed = True
            if device is not None:
                try:
                    device.close()
                except Exception:
                    self._unavailable_reason = "GPIO cleanup failed"


def create_pump_adapter(*, telemetry_reader: Optional[Callable[[], Mapping[str, Any]]] = None,
                        gpio_factory: Optional[Callable[[int, bool], Any]] = None) -> PumpAdapter:
    """Convenience integration factory; safe OFF/unavailable unless fully configured."""
    return PumpAdapter.from_env(telemetry_reader=telemetry_reader, gpio_factory=gpio_factory)


class CameraSnapshotAdapter:
    """Optional adapter that captures actual JPEGs using Picamera2 or OpenCV/V4L2."""

    def __init__(self, backend: Optional[str] = None, device: Optional[str] = None):
        self._lock = threading.RLock()
        self._backend = (backend or "").strip().lower()
        self._device_arg = device
        self._camera: Any = None
        self._cv2: Any = None
        self._available = False
        self._reason = "camera backend is not configured"
        if self._backend not in {"picamera2", "v4l2"}:
            return
        try:
            if self._backend == "picamera2":
                from picamera2 import Picamera2  # optional dependency
                camera = Picamera2()
                camera.configure(camera.create_still_configuration())
                camera.start()
                self._camera = camera
            else:
                if device is None or not str(device).strip():
                    self._reason = "V4L2 device is not configured"
                    return
                import cv2  # optional dependency
                source: Any = int(device) if str(device).isdigit() else str(device)
                camera = cv2.VideoCapture(source, cv2.CAP_V4L2)
                if not camera.isOpened():
                    camera.release()
                    self._reason = "V4L2 camera could not be opened"
                    return
                self._camera, self._cv2 = camera, cv2
            self._available = True
            self._reason = ""
        except Exception as exc:
            self._reason = f"camera initialization failed ({type(exc).__name__})"

    @classmethod
    def from_env(cls) -> "CameraSnapshotAdapter":
        return cls(os.getenv("AGRIMIND_CAMERA_BACKEND"), os.getenv("AGRIMIND_CAMERA_DEVICE"))

    @property
    def available(self) -> bool:
        with self._lock:
            return self._available

    def capture_jpeg(self) -> bytes:
        with self._lock:
            if not self._available:
                raise HardwareUnavailable(self._reason or "camera unavailable")
            try:
                if self._backend == "picamera2":
                    output = io.BytesIO()
                    self._camera.capture_file(output, format="jpeg")
                    encoded = output.getvalue()
                else:
                    ok, frame = self._camera.read()
                    if not ok or frame is None:
                        raise HardwareUnavailable("camera returned no frame")
                    ok, buffer = self._cv2.imencode(".jpg", frame)
                    if not ok:
                        raise HardwareUnavailable("camera JPEG encoding failed")
                    encoded = buffer.tobytes()
            except HardwareUnavailable:
                raise
            except Exception as exc:
                raise HardwareUnavailable("camera capture failed") from exc
            if len(encoded) < 4 or not encoded.startswith(b"\xff\xd8") or not encoded.endswith(b"\xff\xd9"):
                raise HardwareUnavailable("camera did not return valid JPEG data")
            return encoded

    def close(self) -> None:
        with self._lock:
            camera, self._camera = self._camera, None
            self._available = False
            if camera is not None:
                try:
                    camera.stop() if self._backend == "picamera2" else camera.release()
                except Exception:
                    pass
