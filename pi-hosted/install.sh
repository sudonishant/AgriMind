#!/usr/bin/env bash
# Run on the target Pi only. Does not install/enroll a VPN or enable public access.
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run: sudo bash pi-hosted/install.sh'; exit 1; }
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SOURCE=$(dirname "$HERE")/backend
[[ -f /proc/device-tree/model ]] && grep -aq 'Raspberry Pi' /proc/device-tree/model || { echo 'Target must be a Raspberry Pi; no changes made.'; exit 1; }
[[ $(uname -m) == aarch64 ]] || { echo 'Requires 64-bit Raspberry Pi OS (aarch64).'; exit 1; }
. /etc/os-release
[[ ${VERSION_CODENAME:-} == bookworm ]] || { echo 'This installer targets Raspberry Pi OS Bookworm only. Other releases need a dependency review.'; exit 1; }
[[ $(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")') == 3.11 ]] || { echo 'Requires the system Python 3.11.'; exit 1; }
[[ ! -e /opt/agrimind/backend ]] || { echo 'Existing installation found. Back up and review an upgrade; refusing to overwrite.'; exit 1; }
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y python3-venv python3-pip python3-numpy python3-opencv python3-picamera2 python3-gpiozero openssl ca-certificates curl
getent passwd agrimind >/dev/null || useradd --system --home-dir /var/lib/agrimind --shell /usr/sbin/nologin agrimind
for group in video render; do getent group "$group" >/dev/null && usermod -aG "$group" agrimind; done
install -d -m 0755 /opt/agrimind
install -d -o root -g agrimind -m 0750 /etc/agrimind
install -d -o agrimind -g agrimind -m 0750 /var/lib/agrimind /var/lib/agrimind-edge
cp -a "$SOURCE" /opt/agrimind/backend
find /opt/agrimind/backend -type d -name __pycache__ -prune -exec rm -rf {} +
chown -R root:root /opt/agrimind/backend
python3 -m venv --system-site-packages /opt/agrimind/venv
/opt/agrimind/venv/bin/pip install -r "$HERE/requirements-pi.txt"
/opt/agrimind/venv/bin/python -c 'import cv2,numpy,onnxruntime,picamera2; from pathlib import Path; assert Path("/opt/agrimind/backend/models/yolox_nano.onnx").is_file()'
install -m 0755 "$HERE/local-tls.sh" /opt/agrimind/local-tls.sh
install -m 0755 "$HERE/backup.py" /opt/agrimind/backup.py
install -m 0755 "$HERE/check.py" /opt/agrimind/check.py
install -m 0600 "$HERE/agrimind.env.example" /etc/agrimind/agrimind.env
python3 - <<'PY'
from pathlib import Path
import secrets
p=Path('/etc/agrimind/agrimind.env')
s=p.read_text().replace('__API_TOKEN__',secrets.token_urlsafe(48)).replace('__EDGE_TOKEN__',secrets.token_urlsafe(48))
p.write_text(s)
p.chmod(0o600)
PY
/opt/agrimind/local-tls.sh
install -m 0644 "$HERE"/systemd/* /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now agrimind-monitor.service agrimind-edge.service agrimind-api.service agrimind-backup.timer agrimind-local-tls.timer
printf '\nInstalled locally. No public URL or cloud account was created.\n'
printf 'Camera default: CSI/Picamera2. For USB edit /etc/agrimind/agrimind.env, then restart all three services.\n'
printf 'Check: sudo /opt/agrimind/venv/bin/python /opt/agrimind/check.py\n'
printf 'Do NOT connect pump/horn/relay outputs. See pi-hosted/README.md for private HTTPS and SMTP commissioning.\n'
