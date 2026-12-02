# AgriMind Pi safe baseline

This is a Python 3 standard-library-only HTTP backend for the AgriMind v2 contract. It has no GPIO, relay, motor, sensor, animal-detection, or interlock adapter. The only hardware-facing feature is an authenticated, read-only still-frame preview from a configured V4L2 device (default `/dev/video0`). `start` is unconditionally rejected, and `stop` is also rejected rather than falsely acknowledged because no safe hardware adapter exists.

## Run locally

```bash
cd /workspace/agrimind_pi
export AGRIMIND_PI_TOKEN='<SET_A_UNIQUE_TOKEN_SECURELY>'
export AGRIMIND_PI_DEVICE_ID='pi-field-01'
export AGRIMIND_CAMERA_DEVICE='/dev/video0'
python3 agrimind_pi.py
```

Defaults are `127.0.0.1:8080`. Override with `AGRIMIND_PI_HOST`, `AGRIMIND_PI_PORT`, or CLI flags. The token is required and is checked with a constant-time comparison. It is never logged or included in event responses. All `/api/*` routes require `Authorization: Bearer <token>`.

`GET /api/status` returns contract version 1 with a fresh UTC timestamp, unknown pump state, an empty sensors object, latched safety, and explicit unconfigured-hardware faults. `GET /api/events` returns a bounded in-memory journal. `POST /api/pump/command` accepts only a bounded JSON object containing `command` (`start` or `stop`) and a constrained `request_id`; valid commands return `accepted: false` with a clear reason. Duplicate request IDs replay the original response while the bounded journal is in memory. Restarting the process clears the local journal.

`GET /api/camera/frame` requires the same bearer token and lazily captures one JPEG from `AGRIMIND_CAMERA_DEVICE` (default `/dev/video0`) using `v4l2-ctl` in the device's existing mode. It never configures resolution, frame rate, or pixel format. Frames are validated and limited to 2 MiB, capture is timed out, and a short in-memory cache serializes access and limits capture rate. Missing devices, unavailable `v4l2-ctl`, timeout, or invalid frames return a generic `503` JSON error. This preview does not make camera connectivity or animal detection available in `/api/status`.

The route will only work after the actual API service's device sandbox and permissions for the configured node are reviewed and the service is explicitly permitted to read that camera. This source change does not modify Pi permissions, service units, or Tailscale routing.

## Tests

```bash
python3 -m unittest -v
```

## Install approach (not run here)

1. Copy this directory to a Raspberry Pi, create a dedicated unprivileged `agrimind` account, and store the token in a root-readable environment file such as `/etc/agrimind/pi.env` with mode `0600`.
2. Review `deploy/agrimind-pi.service`, set the environment file and working directory, then install it under `/etc/systemd/system/`.
3. Run `systemctl daemon-reload`, enable/start the service only after local review, and verify that it remains bound to localhost.
4. If private remote access is later approved, expose it through **Tailscale Serve HTTPS only**. Do not use Tailscale Funnel or public port forwarding. No Tailscale or deployment action is performed by this repository.

This baseline does not certify wiring, electrical isolation, relay ratings, motor behavior, camera operation, sensor readings, or interlocks. A separately reviewed hardware adapter and hardware-in-the-loop safety validation are required before any command could be accepted.
