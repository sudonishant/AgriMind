#!/usr/bin/env python3
"""AgriMind Pi edge API. Outputs default OFF; commands require a Bearer token.

Simulation is the default even when gpiozero is installed. Set
AGRIMIND_PI_SIMULATION=false only after physical wiring, failsafe and local
network security have been independently validated. The service binds loopback
by default; do not expose it to the public internet.
"""
from __future__ import annotations

import base64
import hmac
import os
import threading
import time
import atexit
from datetime import datetime, timezone
from typing import Optional

from flask import Flask, Response, jsonify, request

try:
    from edge_offline_monitor import read_status
    from scan_preview import read_scan
except ImportError:
    read_status = lambda _path: {"available": False, "reason": "offline monitor module unavailable"}
    read_scan = None

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = 1024 * 1024
SIMULATION = os.getenv("AGRIMIND_PI_SIMULATION", "true").strip().lower() not in {"0", "false", "no"}
OUTPUTS_ENABLED = os.getenv("AGRIMIND_PI_OUTPUTS_ENABLED", "false").strip().lower() in {"1", "true", "yes", "on"}
CAMERA_FROM_SCAN = os.getenv("AGRIMIND_CAMERA_FROM_SCAN", "false").strip().lower() in {"1", "true", "yes", "on"}
TOKEN = os.getenv("AGRIMIND_PI_TOKEN", "")

try:
    from hardware_adapter import CameraSnapshotAdapter, HardwareUnavailable, create_pump_adapter
except ImportError:  # edge remains safely available in simulation if optional adapter is not deployed
    CameraSnapshotAdapter = None
    HardwareUnavailable = RuntimeError
    create_pump_adapter = None

strobe_dev = None
horn_dev = None
GPIO_AVAILABLE = False
if not SIMULATION and OUTPUTS_ENABLED:
    try:
        from gpiozero import LED
        strobe_dev = LED(18, initial_value=False)
        horn_dev = LED(17, initial_value=False)
        strobe_dev.off()
        horn_dev.off()
        GPIO_AVAILABLE = True
    except Exception as exc:
        # Hardware mode must fail closed rather than report simulated output.
        print(f"GPIO initialization failed; commands disabled and outputs were not enabled: {exc}")

pump_adapter = None
camera_adapter = None
if not SIMULATION and OUTPUTS_ENABLED and create_pump_adapter is not None:
    pump_adapter = create_pump_adapter()
if not SIMULATION and not CAMERA_FROM_SCAN and CameraSnapshotAdapter is not None:
    camera_adapter = CameraSnapshotAdapter.from_env()

pi_lock = threading.RLock()
sequence_lock = threading.Lock()
_scan_viewers = threading.BoundedSemaphore(2)
OUTPUT_MAX_ON_SECONDS = min(120.0, max(1.0, float(os.getenv("AGRIMIND_PI_OUTPUT_MAX_ON_SECONDS", "30"))))
_output_timers = {"strobe": None, "horn": None}
state = {"mode": "simulation" if SIMULATION else ("hardware" if OUTPUTS_ENABLED else "camera_only"),
         "gpio_available": GPIO_AVAILABLE, "strobe_light_on": False,
         "strobe_mode": "MANUAL", "ultrasonic_horn_on": False,
         "last_detection": None, "last_event_time": None}


def auth_error():
    if not TOKEN:
        return jsonify(error="AUTH_NOT_CONFIGURED", message="Commands disabled until AGRIMIND_PI_TOKEN is configured"), 503
    supplied = request.headers.get("Authorization", "")
    prefix = "Bearer "
    if not supplied.startswith(prefix) or not hmac.compare_digest(supplied[len(prefix):], TOKEN):
        return jsonify(error="UNAUTHORIZED", message="Valid Bearer token required"), 401
    return None


def require_auth(fn):
    from functools import wraps
    @wraps(fn)
    def wrapped(*args, **kwargs):
        err = auth_error()
        if err is not None:
            return err
        return fn(*args, **kwargs)
    return wrapped


def set_output(name: str, enabled: bool) -> None:
    """Set an output only in explicitly enabled hardware mode; state tracks confirmed command."""
    if name not in _output_timers:
        raise ValueError("Unknown GPIO output")
    enabled = bool(enabled)
    device = strobe_dev if name == "strobe" else horn_dev
    with pi_lock:
        timer = _output_timers[name]
        if timer is not None:
            timer.cancel()
            _output_timers[name] = None
        if not SIMULATION:
            if not OUTPUTS_ENABLED or not GPIO_AVAILABLE or device is None:
                raise RuntimeError("Hardware outputs are unavailable")
            if enabled:
                device.on()
            else:
                device.off()
        key = "strobe_light_on" if name == "strobe" else "ultrasonic_horn_on"
        state[key] = enabled if not SIMULATION else False
        if enabled and not SIMULATION:
            timer = threading.Timer(OUTPUT_MAX_ON_SECONDS, _watchdog_off, args=(name,))
            timer.daemon = True
            _output_timers[name] = timer
            timer.start()


def _watchdog_off(name: str) -> None:
    """Best-effort software maximum-on-time guard; not a certified safety interlock."""
    try:
        set_output(name, False)
    except Exception as exc:
        print(f"CRITICAL: watchdog failed to switch {name} OFF: {exc}")


def all_outputs_off() -> None:
    for output in ("strobe", "horn"):
        try:
            set_output(output, False)
        except Exception as exc:
            print(f"Failed to command {output} OFF: {exc}")


@app.get("/status")
@require_auth
def get_status():
    with pi_lock:
        pump_status = pump_adapter.status() if pump_adapter is not None else {
            "connected": False, "configured": False, "is_running": False,
            "has_tripped": False, "physical_output_verified": False,
            "unavailable_reason": "simulation mode" if SIMULATION else "hardware adapter unavailable"}
        sensor_status = pump_adapter.telemetry_status() if pump_adapter is not None else {
            "available": False, "fresh": False, "observed_at": None, "source": None}
        return jsonify({"connected": not SIMULATION and GPIO_AVAILABLE,
                        "mode": state["mode"], "simulated": SIMULATION,
                        "gpio_available": GPIO_AVAILABLE,
                        "strobe_light_on": state["strobe_light_on"],
                        "strobe_mode": state["strobe_mode"],
                        "ultrasonic_horn_on": state["ultrasonic_horn_on"],
                        "pump": pump_status, "sensor_telemetry": sensor_status,
                        "camera": {"connected": bool(camera_adapter and camera_adapter.available),
                                   "configured": bool(camera_adapter and camera_adapter.available)},
                        "local_detection": read_status(os.getenv("EDGE_STATUS_PATH", "/var/lib/agrimind-edge/status.json")),
                        "last_detection": state["last_detection"],
                        "last_event_time": state["last_event_time"],
                        "physical_output_verification": False})


def parse_boolean(data, key: str) -> Optional[bool]:
    value = data.get(key)
    return value if isinstance(value, bool) else None


@app.post("/strobe/toggle")
@require_auth
def toggle_strobe():
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or parse_boolean(data, "enable") is None:
        return jsonify(error="INVALID_REQUEST", message="JSON boolean 'enable' is required"), 422
    try:
        set_output("strobe", data["enable"])
    except Exception:
        all_outputs_off()
        return jsonify(error="HARDWARE_COMMAND_FAILED", strobe_light_on=False), 503
    with pi_lock:
        state["strobe_mode"] = "MANUAL"
        return jsonify(strobe_light_on=state["strobe_light_on"], mode="MANUAL",
                       simulated=SIMULATION, physical_output_verified=False)


@app.post("/strobe/mode")
@require_auth
def set_strobe_mode():
    data = request.get_json(silent=True)
    modes = {"MANUAL", "AUTOMATIC", "STROBE_BURST"}
    if not isinstance(data, dict) or not isinstance(data.get("mode"), str) or data["mode"].upper() not in modes:
        return jsonify(error="INVALID_REQUEST", allowed_modes=sorted(modes)), 422
    with pi_lock:
        state["strobe_mode"] = data["mode"].upper()
        return jsonify(mode=state["strobe_mode"], simulated=SIMULATION)


@app.post("/horn/toggle")
@require_auth
def toggle_horn():
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or parse_boolean(data, "enable") is None:
        return jsonify(error="INVALID_REQUEST", message="JSON boolean 'enable' is required"), 422
    try:
        set_output("horn", data["enable"])
    except Exception:
        all_outputs_off()
        return jsonify(error="HARDWARE_COMMAND_FAILED", ultrasonic_horn_on=False), 503
    with pi_lock:
        return jsonify(ultrasonic_horn_on=state["ultrasonic_horn_on"], simulated=SIMULATION,
                       physical_output_verified=False)


@app.post("/pump")
@require_auth
def control_pump():
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or not isinstance(data.get("is_running"), bool):
        return jsonify(error="INVALID_REQUEST", message="JSON boolean 'is_running' is required"), 422
    if SIMULATION:
        return jsonify(error="SIMULATION_ONLY", message="Pump output is not connected", simulated=True), 503
    if pump_adapter is None:
        return jsonify(error="HARDWARE_UNAVAILABLE", message="Pump adapter is not initialized"), 503
    try:
        result = pump_adapter.start() if data["is_running"] else pump_adapter.stop()
    except HardwareUnavailable as exc:
        return jsonify(error="PUMP_COMMAND_REJECTED", message=str(exc), **pump_adapter.status()), 409
    return jsonify(**result, simulated=False)


@app.post("/pump/reset")
@require_auth
def reset_pump_trip():
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or data.get("confirm") is not True:
        return jsonify(error="CONFIRMATION_REQUIRED", message="Explicit confirm=true is required"), 422
    if SIMULATION or pump_adapter is None:
        return jsonify(error="HARDWARE_UNAVAILABLE", message="Pump reset is unavailable"), 503
    try:
        return jsonify(**pump_adapter.reset_trip(), simulated=False)
    except HardwareUnavailable as exc:
        return jsonify(error="UNSAFE_RESET", message=str(exc), **pump_adapter.status()), 409


@app.get("/camera/frame")
@require_auth
def camera_frame():
    if SIMULATION:
        return jsonify(error="CAMERA_UNAVAILABLE", message="No configured real camera; no fixture is served"), 503
    if CAMERA_FROM_SCAN:
        if read_scan is None:
            return jsonify(error="CAMERA_UNAVAILABLE", message="Validated local camera preview is unavailable"), 503
        try:
            preview = read_scan(os.getenv("EDGE_SCAN_PATH", "/run/agrimind-edge/scan.json"))
            jpeg = base64.b64decode(preview["image_base64"], validate=True)
        except Exception:
            return jsonify(error="CAMERA_UNAVAILABLE", message="No fresh valid local camera preview"), 503
    else:
        if camera_adapter is None:
            return jsonify(error="CAMERA_UNAVAILABLE", message="No configured real camera; no fixture is served"), 503
        try:
            jpeg = camera_adapter.capture_jpeg()
        except HardwareUnavailable as exc:
            return jsonify(error="CAMERA_UNAVAILABLE", message=str(exc)), 503
    if not isinstance(jpeg, (bytes, bytearray)) or len(jpeg) < 4 or len(jpeg) > 5 * 1024 * 1024 or not jpeg.startswith(b"\xff\xd8") or not jpeg.endswith(b"\xff\xd9"):
        return jsonify(error="INVALID_CAMERA_FRAME"), 502
    return Response(jpeg, mimetype="image/jpeg", headers={"Cache-Control": "no-store"})


@app.get("/camera/scan")
@require_auth
def camera_scan():
    response_headers = {"Cache-Control": "no-store"}
    if SIMULATION or read_scan is None:
        return jsonify(error="CAMERA_SCAN_UNAVAILABLE", message="Live local detector preview unavailable"), 503, response_headers
    path = os.getenv("EDGE_SCAN_PATH", "/run/agrimind-edge/scan.json")
    try:
        preview = read_scan(path)
    except Exception:
        return jsonify(error="CAMERA_SCAN_UNAVAILABLE", message="No fresh valid local detector preview"), 503, response_headers
    return jsonify(preview), 200, response_headers


@app.get("/camera/scan/stream")
@require_auth
def camera_scan_stream():
    if SIMULATION or read_scan is None:
        return jsonify(error="CAMERA_SCAN_UNAVAILABLE", message="Live local detector preview unavailable"), 503, {"Cache-Control": "no-store"}
    if not _scan_viewers.acquire(blocking=False):
        return jsonify(error="CAMERA_SCAN_BUSY", message="Two live viewers are already connected"), 429, {"Cache-Control": "no-store"}
    scan_path = os.getenv("EDGE_SCAN_PATH", "/run/agrimind-edge/scan.json")
    started = time.monotonic()
    start_utc = datetime.now(timezone.utc)
    def frames():
        last_capture = start_utc
        last_frame_at = started
        try:
            while time.monotonic() - started < 600:
                try:
                    preview = read_scan(scan_path)
                    captured = datetime.fromisoformat(preview["captured_at"].replace("Z", "+00:00")).astimezone(timezone.utc)
                    now = datetime.now(timezone.utc)
                    if (now - captured).total_seconds() > 5 or captured <= last_capture:
                        raise ValueError("not a new live frame")
                    jpeg = __import__("base64").b64decode(preview["image_base64"], validate=True)
                    last_capture = captured
                    last_frame_at = time.monotonic()
                    headers = ("--agrimindframe\r\nContent-Type: image/jpeg\r\nContent-Length: %d\r\nX-Captured-At: %s\r\n\r\n" % (len(jpeg), preview["captured_at"])).encode("ascii")
                    yield headers + jpeg + b"\r\n"
                except Exception:
                    if time.monotonic() - last_frame_at >= 5:
                        break
                time.sleep(0.1)
        finally:
            _scan_viewers.release()
    from flask import stream_with_context
    return Response(stream_with_context(frames()), mimetype="multipart/x-mixed-replace; boundary=agrimindframe", headers={"Cache-Control": "no-store", "X-Accel-Buffering": "no"})


@app.post("/detect/trigger")
@require_auth
def trigger_detection():
    """Record a caller-provided simulation scenario; this route is not a detector."""
    data = request.get_json(silent=True)
    animal = data.get("animal") if isinstance(data, dict) else None
    if not isinstance(animal, str) or not animal.strip() or len(animal) > 80:
        return jsonify(error="INVALID_REQUEST", message="animal scenario must be 1-80 characters"), 422
    if not SIMULATION:
        return jsonify(error="DETECTOR_UNAVAILABLE", message="No camera inference adapter is configured"), 503
    with pi_lock:
        state["last_detection"] = {"scenario": animal.strip(), "confidence": None,
                                    "detected": False, "simulated": True}
        state["last_event_time"] = datetime.now(timezone.utc).isoformat()
    return jsonify(status="SIMULATION_ONLY", animal=animal.strip(), simulated=True,
                   detected=False, deterrent_activated=False, physical_output_verified=False)


@app.errorhandler(413)
def too_large(_error):
    return jsonify(error="REQUEST_TOO_LARGE"), 413


if __name__ == "__main__":
    # Do not bind all interfaces unless an administrator explicitly configures it.
    host = os.getenv("AGRIMIND_PI_HOST", "127.0.0.1")
    port = int(os.getenv("AGRIMIND_PI_PORT", "8080"))
    print(f"AgriMind Pi edge API on {host}:{port}; mode={'simulation' if SIMULATION else 'hardware'}; outputs default OFF")
    try:
        app.run(host=host, port=port, threaded=True, debug=False, use_reloader=False)
    finally:
        all_outputs_off()
        if pump_adapter is not None:
            pump_adapter.close()
        if camera_adapter is not None:
            camera_adapter.close()
