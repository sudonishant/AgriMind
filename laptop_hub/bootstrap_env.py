"""Create ``laptop_hub/.env.laptop`` with a random secret token on first run.

Shared by ``start_laptop_hub.sh`` (Linux/Pi/macOS) and ``start_laptop_hub.bat``
(Windows) so both platforms generate an identical, fail-closed configuration.
Idempotent: an existing file is never overwritten. The file is written with
owner-only permissions where the OS supports it.
"""
from __future__ import annotations

import os
import secrets
from pathlib import Path

TEMPLATE = """AGRIMIND_PI_HOST=0.0.0.0
AGRIMIND_PI_PORT=8080
AGRIMIND_PI_DEVICE_ID={device_id}
AGRIMIND_PI_TOKEN={token}

# Irrigation: set BOTH after wiring + physically testing the ESP32 relay.
# AGRIMIND_ESP32_URL=http://agrimind.local
# AGRIMIND_ESP32_TOKEN=

# WhatsApp remote control is FAIL-CLOSED until these are set.
# WHATSAPP_OWNER_PHONE=+91XXXXXXXXXX
# WHATSAPP_ALLOWED_PHONES=+91XXXXXXXXXX
# WHATSAPP_APP_SECRET=
# WHATSAPP_VERIFY_TOKEN=
# WHATSAPP_TWILIO_AUTH_TOKEN=

# Public origin of this hub (used to validate provider webhook signatures).
# AGRIMIND_PUBLIC_URL=https://your-hub.example.com
# AGRIMIND_TUNNEL_URL=https://your-hub.example.com
"""


def bootstrap(env_path: Path, device_id: str = "laptop-hub-01") -> bool:
    """Write the env file if absent. Return True if a new file was created."""
    env_path = Path(env_path)
    if env_path.exists():
        return False
    env_path.parent.mkdir(parents=True, exist_ok=True)
    content = TEMPLATE.format(device_id=device_id, token=secrets.token_urlsafe(32))
    env_path.write_text(content, encoding="utf-8")
    try:
        os.chmod(env_path, 0o600)  # best-effort; a no-op-ish on Windows
    except OSError:
        pass
    return True


if __name__ == "__main__":
    import sys

    target = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent / ".env.laptop"
    device = sys.argv[2] if len(sys.argv) > 2 else "laptop-hub-01"
    created = bootstrap(target, device)
    print(f"[INIT] {'Created' if created else 'Already exists:'} {target}")
