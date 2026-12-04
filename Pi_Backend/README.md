# AgriMind Pi backend

Python 3 standard-library HTTP backend for the AgriMind v2 contract. It runs on a
Raspberry Pi **or any Linux computer** straight from a checkout: all module and
model paths are resolved relative to the repository (or `/opt/agrimind` when
installed), never a developer's home directory.

**Irrigation is fail-closed by default.** Until an ESP32 field node is explicitly
commissioned, every pump command is rejected and `/api/status` reports the pump as
unknown with the safety interlock latched. There is no GPIO adapter in this
process; actuation happens on the ESP32 node over Wi-Fi.

| Setting | Effect |
|---|---|
| unset `AGRIMIND_ESP32_URL` | Pump commands rejected (`hardware_not_configured` / `no_hardware_adapter`) |
| `AGRIMIND_ESP32_URL` + `AGRIMIND_ESP32_TOKEN` | Commands sent as authenticated **POST** to that node only |

Only the configured origin is contacted — there are no hardcoded LAN addresses.
The node client also runs a watchdog that force-stops the pump after
`ESP32_MAX_ON_SECONDS`, so a crashed hub cannot leave a motor running.

Authentication is a single constant-time comparison against `AGRIMIND_PI_TOKEN`.
There is **no secondary/legacy token**, and the `/ai` scanner page contains no
credential: the operator pastes their own token, which stays in their browser's
`localStorage`. See [SECURITY.md](../SECURITY.md) for mandatory rotation steps if
you ran an older revision.

## Run locally

```bash
cd Pi_Backend
export AGRIMIND_PI_TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
export AGRIMIND_PI_DEVICE_ID='pi-field-01'
export AGRIMIND_CAMERA_DEVICE='/dev/video0'
python3 agrimind_pi.py
```

Defaults are `127.0.0.1:8080`. Override with `AGRIMIND_PI_HOST`, `AGRIMIND_PI_PORT`, or CLI flags. The token is required and is checked with a constant-time comparison. It is never logged or included in event responses. All `/api/*` routes require `Authorization: Bearer <token>`.

`GET /api/status` returns contract version 1 with a fresh UTC timestamp. With no commissioned node it reports `pump.state_known: false`, `hardware.pump_output_verified: false`, `safety.latched: true`, and an `esp32_pump_not_verified` fault — hardware verification is never fabricated. `GET /api/events` returns a bounded in-memory journal. `POST /api/pump/command` accepts only a bounded JSON object containing `command` (`start` or `stop`) and a constrained `request_id`; valid commands return `accepted: false` with a clear reason unless an ESP32 node is commissioned, in which case the relay state is read back before acknowledging. Duplicate request IDs replay the original response while the bounded journal is in memory. Restarting the process clears the local journal.

`GET /api/camera/frame` requires the same bearer token and lazily captures one JPEG from `AGRIMIND_CAMERA_DEVICE` (default `/dev/video0`) using `v4l2-ctl` in the device's existing mode. It never configures resolution, frame rate, or pixel format. Frames are validated and limited to 2 MiB, capture is timed out, and a short in-memory cache serializes access and limits capture rate. Missing devices, unavailable `v4l2-ctl`, timeout, or invalid frames return a generic `503` JSON error. This preview does not make camera connectivity or animal detection available in `/api/status`.

The route will only work after the actual API service's device sandbox and permissions for the configured node are reviewed and the service is explicitly permitted to read that camera. This source change does not modify Pi permissions, service units, or Tailscale routing.

## Tests

The suite is hermetic: it injects fake executable finders and HTTP openers, so it
passes on a machine without BlueZ, a camera, or an ESP32.

```bash
python3 -m pytest -q          # from this directory
```

`test_security_contract.py` locks in the authentication and fail-closed guarantees
(legacy token rejected, no credential in served HTML, only the configured node
contacted, unreachable node clears verification).

## Install approach (not run here)

1. On the Pi, review then run `sudo sh deploy/install.sh`. It installs **all**
   runtime modules (`agrimind_pi.py`, `bluetooth_manager.py`, `safety_history.py`),
   creates the unprivileged `agrimind` account, prepares
   `/var/lib/agrimind/safety-history`, and writes `/etc/agrimind/pi.env` (mode
   `0600`) with a random token.
2. Review `deploy/agrimind-pi.service`; its `ReadWritePaths` matches the archive
   directory so captures can actually be saved under `ProtectSystem=strict`.
3. Start the service, verify `/api/status` with the token, then enable it on boot.
4. If private remote access is later approved, expose it through **Tailscale Serve HTTPS only**. Do not use Tailscale Funnel or public port forwarding. No Tailscale or deployment action is performed by this repository.

This baseline does not certify wiring, electrical isolation, relay ratings, motor behavior, camera operation, sensor readings, or interlocks. A separately reviewed hardware adapter and hardware-in-the-loop safety validation are required before any command could be accepted.
