# Optional Raspberry Pi hardware adapters

The Python module `hardware_adapter.py` provides opt-in GPIO pump control and real JPEG capture. The ordinary backend remains safe without these optional hardware dependencies. **No pump output is enabled by default.** Missing GPIO, sensor source, safe limits, or camera configuration yields unavailable behavior rather than simulated measurements or images.

The callable API lives in [`hardware_adapter.py`](hardware_adapter.py); the HTTP integration contract (`GET /status`, `POST /pump`) is implemented by [`pi_edge_script.py`](pi_edge_script.py) and exercised by the backend test suite.

## Pump setup

Install/configure `gpiozero` for the target Pi (it is an optional runtime dependency), then explicitly provide these environment variables in the service environment:

| Variable | Requirement | Meaning |
|---|---|---|
| `AGRIMIND_GPIO_ENABLED` | Must be `true` | Explicitly opts into GPIO initialization. Default false. |
| `AGRIMIND_PUMP_GPIO_PIN` | Required integer GPIO pin | Pin mapping must be established for the actual board and interface circuit; none is assumed. |
| `AGRIMIND_PUMP_ACTIVE_HIGH` | `true` or `false` | Energized output polarity of the verified interface circuit. Default true is not a wiring recommendation. |
| `AGRIMIND_SENSOR_JSON_PATH` | Required unless caller injects `telemetry_reader` | Path to a local JSON object containing timestamp and four sensor readings. |
| `AGRIMIND_PUMP_PRESSURE_MIN_BAR`, `AGRIMIND_PUMP_PRESSURE_MAX_BAR` | Both required | Installation/calibration-specific pressure envelope. |
| `AGRIMIND_PUMP_CURRENT_MIN_A`, `AGRIMIND_PUMP_CURRENT_MAX_A` | Both required | Installation/calibration-specific motor-current envelope. |
| `AGRIMIND_PUMP_VOLTAGE_MIN_V`, `AGRIMIND_PUMP_VOLTAGE_MAX_V` | Both required | Installation/calibration-specific supply-voltage envelope. |
| `AGRIMIND_PUMP_FLOW_MIN_LPM`, `AGRIMIND_PUMP_FLOW_MAX_LPM` | Both required | Installation/calibration-specific flow envelope. |
| `AGRIMIND_SENSOR_MAX_AGE_SECONDS` | Positive seconds; default 5 | Maximum telemetry age allowed for operation/reset. |
| `AGRIMIND_PUMP_MAX_RUNTIME_SECONDS` | `0 < value <= 3600`; default 60 | Maximum continuous ON duration; duplicate ON requests do not restart this timer. |
| `AGRIMIND_PUMP_STARTUP_GRACE_SECONDS` | `0 <= value <= 60`; default 3 | Bounded period after energizing during which operating minimums are deferred; never defers voltage, upper bounds, freshness, or runtime cutoff. |
| `AGRIMIND_SENSOR_READ_TIMEOUT_SECONDS` | `0 < value <= 30`; default 1 | Upper bound for each sensor callback/read; a timed-out or stuck reader fails closed. |

All eight sensor envelope limits must be finite and each minimum must be lower than its maximum. **There are no recommended or implied calibration values.** Set each `*_MIN_*` and `*_MAX_*` to the installation-specific allowed operating envelope derived from actual pump/motor/supply/sensor specifications and qualified site commissioning; do not copy generic values. Pressure, current and flow minimums are running thresholds, not OFF-state readings. Verify priming/spin-up duration before setting `AGRIMIND_PUMP_STARTUP_GRACE_SECONDS`; choose `AGRIMIND_SENSOR_READ_TIMEOUT_SECONDS` from measured worst-case local reader latency, keeping it finite and suitably short. Never use grace to mask dry-run conditions.

Example sensor file structure (field values shown as placeholders, not operating values):

```json
{
  "timestamp": "<fresh timezone-aware ISO-8601 timestamp>",
  "pressure_bar": 0.0,
  "motor_current_a": 0.0,
  "supply_voltage_v": 0.0,
  "flow_rate_lpm": 0.0
}
```

The timestamp must include a UTC offset (`Z` accepted); readings must be finite numbers (booleans/strings are rejected). The configured limits are applied inclusively. The file must be atomically updated by the trusted sensor producer so readers do not observe partial JSON. A callback supplied as `telemetry_reader` takes precedence over the JSON file and is intended for trusted local sensor integrations, not untrusted HTTP input.

### Safety behavior

- Startup explicitly commands GPIO output OFF and starts in a latched `BOOT_INTERLOCK_RESET_REQUIRED` state. Each process restart requires an explicit `reset_trip()` after a fresh safe OFF-state preflight reading before the first `start()`; restarting the service is not a reset.
- Sensor read/parse/range/freshness failures, output-start failures, watchdog-detected unsafe/stale telemetry, and maximum runtime cause an OFF attempt and **latched trip**.
- OFF-state preflight requires finite, fresh, non-negative readings within every configured upper bound; supply voltage must also satisfy its minimum and maximum. Zero flow and zero motor current are valid while OFF. Pressure/current/flow operating minimums are enforced after startup grace. A bad operating minimum, including zero flow/dry run after grace, trips OFF. Grace is capped at 60 seconds and must reflect validated priming/spin-up behavior; use zero unless a longer period is justified.
- `stop()` is idempotent, responsive during telemetry reads, and never clears a trip. Only explicit `reset_trip()` can clear one, and only after a new fresh safe OFF-state preflight reading; reset leaves output OFF.
- Sensor callbacks run on one dedicated daemon reader thread and callers wait at most the configured read timeout. A permanently hung callback can occupy that daemon reader and subsequent reads fail closed. A separate runtime-cutoff daemon is independent of sensor reads. Duplicate ON while already running is idempotent and cannot extend maximum runtime.
- `close()` attempts OFF and closes the GPIO device. Software cannot guarantee OFF after host/OS/power failure, GPIO/OFF failure, or a welded relay. Use independent appropriately rated electrical interlocks, overload protection, emergency stop and watchdog; software must not be the sole safety layer.
- Status always reports `physical_output_verified: false`. The library does not detect contactor state and is not an independent safety-rated protection.

## Camera snapshot setup

Camera operation is separate from pump GPIO. Install only the optional library for the actual camera path and set:

- `AGRIMIND_CAMERA_BACKEND=picamera2` for a supported Raspberry Pi camera, or
- `AGRIMIND_CAMERA_BACKEND=v4l2` and `AGRIMIND_CAMERA_DEVICE` to an integer index or device path for an OpenCV/V4L2 camera.

`CameraSnapshotAdapter.from_env().capture_jpeg()` captures a live frame and returns JPEG bytes. If the device, optional package, or capture is unavailable/invalid, it raises `HardwareUnavailable`; it does not return a placeholder. Call `close()` when shutting down.

## Commissioning before any pump connection

This adapter is development-grade software, not a wiring plan or certified motor control. Before operating a connected load, obtain qualified electrical/controls review. First validate output behavior with the pump disconnected. Verify board/pin numbering, interface isolation, energized polarity, boot and restart defaults, relay/contactor behavior, independent local watchdog and normally-safe interlocks, overload and electrical protection, emergency stop, sensor type/wiring/calibration and safe thresholds, stale-data behavior, power-loss behavior, outdoor enclosure, and camera permissions. Test adverse/failure cases onsite. Never rely on a software watchdog alone to protect people or equipment.

## Tests

From the repository source directory run:

```sh
PYTHONPATH=backend /tmp/agrimind-venv/bin/python -m pytest -q backend/tests
```

The test suite injects fake GPIO and telemetry and does not access or actuate physical hardware. It is not evidence of wiring correctness or field safety.
