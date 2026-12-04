#!/bin/sh
# Review and execute manually ON the Raspberry Pi; never run remotely/automatically.
#
# Installs the complete Pi_Backend package (agrimind_pi.py plus the modules it
# imports) so the systemd service can actually start. The previous version copied
# only agrimind_pi.py, which crashed with ModuleNotFoundError: bluetooth_manager.
set -eu

PREFIX=${PREFIX:-/opt/agrimind_pi}
SERVICE_DIR=/etc/systemd/system
ENV_DIR=/etc/agrimind
STATE_DIR=/var/lib/agrimind
HISTORY_DIR="$STATE_DIR/safety-history"
SERVICE_USER=${SERVICE_USER:-agrimind}

HERE=$(cd "$(dirname "$0")/.." && pwd)

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root on the Pi: sudo sh deploy/install.sh" >&2
  exit 1
fi

# Dedicated unprivileged account (no login shell).
if ! getent passwd "$SERVICE_USER" >/dev/null; then
  useradd --system --home-dir "$STATE_DIR" --shell /usr/sbin/nologin "$SERVICE_USER"
fi

install -d -m 0755 "$PREFIX" "$ENV_DIR"
install -d -o "$SERVICE_USER" -g "$SERVICE_USER" -m 0750 "$STATE_DIR" "$HISTORY_DIR"

# Install every runtime module the service imports, not just the entry point.
for module in agrimind_pi.py bluetooth_manager.py safety_history.py; do
  [ -f "$HERE/$module" ] || { echo "Missing $module in $HERE" >&2; exit 1; }
  install -m 0644 "$HERE/$module" "$PREFIX/$module"
done
[ -f "$HERE/README.md" ] && install -m 0644 "$HERE/README.md" "$PREFIX/README.md"

# Optional AI provider module lives in the sibling backend/ directory.
if [ -f "$HERE/../backend/gemini_provider.py" ]; then
  install -m 0644 "$HERE/../backend/gemini_provider.py" "$PREFIX/gemini_provider.py"
fi
# Bundled detector model, when present in the checkout.
if [ -f "$HERE/../backend/models/yolox_nano.onnx" ]; then
  install -d -m 0755 "$PREFIX/models"
  install -m 0644 "$HERE/../backend/models/yolox_nano.onnx" "$PREFIX/models/yolox_nano.onnx"
fi

install -m 0644 "$HERE/deploy/agrimind-pi.service" "$SERVICE_DIR/agrimind-pi.service"

if [ ! -f "$ENV_DIR/pi.env" ]; then
  umask 077
  TOKEN=$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')
  cat > "$ENV_DIR/pi.env" <<EOF
# Owner API token for the app/dashboard. Keep this secret; rotate if leaked.
AGRIMIND_PI_TOKEN=$TOKEN
AGRIMIND_PI_DEVICE_ID=pi-field-01
# Loopback by default. Put a private HTTPS reverse proxy in front for remote use.
AGRIMIND_PI_HOST=127.0.0.1
AGRIMIND_PI_PORT=8080
AGRIMIND_CAMERA_DEVICE=/dev/video0
EDGE_SAFETY_HISTORY_DIR=$HISTORY_DIR

# Irrigation stays FAIL-CLOSED until you commission an ESP32 node.
# Set both values only after wiring and physically testing the relay.
# AGRIMIND_ESP32_URL=http://agrimind.local
# AGRIMIND_ESP32_TOKEN=
EOF
  chmod 0600 "$ENV_DIR/pi.env"
  chown root:"$SERVICE_USER" "$ENV_DIR/pi.env"
  echo "Created $ENV_DIR/pi.env with a random token. Review it before enabling the service." >&2
else
  echo "Keeping existing $ENV_DIR/pi.env" >&2
fi

systemctl daemon-reload
cat <<EOF

Installed to $PREFIX (service user: $SERVICE_USER).

Next steps (manual review required):
  1. sudo systemctl start agrimind-pi.service
  2. curl -H "Authorization: Bearer \$(grep AGRIMIND_PI_TOKEN $ENV_DIR/pi.env | cut -d= -f2)" \\
       http://127.0.0.1:8080/api/status
  3. Enable on boot only after verifying: sudo systemctl enable agrimind-pi.service

Pump commands are rejected until AGRIMIND_ESP32_URL and AGRIMIND_ESP32_TOKEN are set.
EOF
