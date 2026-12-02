#!/bin/sh
# Review and execute manually on the Raspberry Pi; never run remotely or automatically.
set -eu

PREFIX=${PREFIX:-/opt/agrimind_pi}
SERVICE_DIR=/etc/systemd/system
ENV_DIR=/etc/agrimind

install -d -m 0755 "$PREFIX" "$ENV_DIR"
install -m 0755 agrimind_pi.py "$PREFIX/agrimind_pi.py"
install -m 0644 README.md "$PREFIX/README.md"
install -m 0644 deploy/agrimind-pi.service "$SERVICE_DIR/agrimind-pi.service"
if [ ! -f "$ENV_DIR/pi.env" ]; then
  umask 077
  cat > "$ENV_DIR/pi.env" <<'EOF'
# Set a long random token before starting the service.
AGRIMIND_PI_TOKEN=
AGRIMIND_PI_DEVICE_ID=pi-unconfigured
AGRIMIND_PI_HOST=127.0.0.1
AGRIMIND_PI_PORT=8080
EOF
  echo "Created $ENV_DIR/pi.env; set AGRIMIND_PI_TOKEN, then review the unit before enabling it." >&2
fi
systemctl daemon-reload
