#!/usr/bin/env bash
set -euo pipefail

HUB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$HUB_DIR")"
VENV_PY="$PROJECT_ROOT/.venv-laptop/bin/python"
ENV_FILE="$HUB_DIR/.env.laptop"
DATA_DIR="$HUB_DIR/data"
WA_DIR="$HUB_DIR/wa_qr_bridge"
mkdir -p "$DATA_DIR"

# Bootstrap the virtualenv on first run so a fresh clone works on any computer.
if [ ! -x "$VENV_PY" ]; then
  echo "[INIT] Creating Python virtualenv at $PROJECT_ROOT/.venv-laptop ..."
  python3 -m venv "$PROJECT_ROOT/.venv-laptop"
  "$VENV_PY" -m pip install --upgrade pip >/dev/null
  "$VENV_PY" -m pip install -r "$HUB_DIR/requirements.txt"
fi

if [ ! -f "$ENV_FILE" ]; then
  "$VENV_PY" "$HUB_DIR/bootstrap_env.py" "$ENV_FILE" laptop-hub-01
  chmod 600 "$ENV_FILE"
  echo "[INIT] Created secure local environment file at $ENV_FILE (mode 0600)."
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

PORT="${AGRIMIND_PI_PORT:-8080}"
export NO_PROXY="${NO_PROXY:+$NO_PROXY,}127.0.0.1,localhost,::1,esp32.local"
export no_proxy="$NO_PROXY"
LAN_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' || echo 127.0.0.1)"

rm -f "$DATA_DIR/tunnel_url.txt"
TUNNEL_PID=""
WA_PID=""
SERVER_PID=""

cleanup() {
  for p in "$SERVER_PID" "$WA_PID" "$TUNNEL_PID"; do
    if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then
      kill "$p" 2>/dev/null || true
    fi
  done
}
trap cleanup EXIT INT TERM

# Public tunnels are DISABLED by default to avoid unintended internet exposure.
# Set AGRIMIND_ENABLE_PUBLIC_TUNNEL=true explicitly to expose this hub publicly.
ENABLE_PUBLIC_TUNNEL="${AGRIMIND_ENABLE_PUBLIC_TUNNEL:-false}"
PERMANENT_URL="${AGRIMIND_TUNNEL_URL:-}"
PERMANENT_NAME="${AGRIMIND_TUNNEL_NAME:-agrimind-hub}"

if [ "$ENABLE_PUBLIC_TUNNEL" != "true" ]; then
  echo "[TUNNEL] Public tunnel disabled by default (set AGRIMIND_ENABLE_PUBLIC_TUNNEL=true to opt in)."
elif [ -n "${AGRIMIND_TUNNEL_TOKEN:-}" ] && command -v cloudflared >/dev/null 2>&1; then
  echo "[TUNNEL] Starting PERMANENT Cloudflare Named Tunnel ($PERMANENT_URL) -> http://127.0.0.1:$PORT ..."
  cloudflared tunnel --no-autoupdate --protocol http2 run --token "$AGRIMIND_TUNNEL_TOKEN" > "$DATA_DIR/cloudflared.log" 2>&1 &
  TUNNEL_PID=$!
  echo "$PERMANENT_URL" > "$DATA_DIR/tunnel_url.txt"
  echo "[TUNNEL] Permanent HTTPS URL: $PERMANENT_URL"
elif [ -f "$HOME/.cloudflared/cert.pem" ] && command -v cloudflared >/dev/null 2>&1; then
  echo "[TUNNEL] Fetching token for '$PERMANENT_NAME' ($PERMANENT_URL)..."
  CF_RUN_TOK="$(cloudflared tunnel token "$PERMANENT_NAME" 2>/dev/null || true)"
  if [ -n "$CF_RUN_TOK" ]; then
    cloudflared tunnel --no-autoupdate --protocol http2 run --token "$CF_RUN_TOK" > "$DATA_DIR/cloudflared.log" 2>&1 &
    TUNNEL_PID=$!
    echo "$PERMANENT_URL" > "$DATA_DIR/tunnel_url.txt"
    echo "[TUNNEL] Permanent HTTPS URL: $PERMANENT_URL"
  fi
elif [ -n "${NGROK_DOMAIN:-}" ] && command -v ngrok >/dev/null 2>&1; then
  echo "[TUNNEL] Starting PERMANENT Ngrok Static Domain ($NGROK_DOMAIN) -> http://127.0.0.1:$PORT ..."
  ngrok http "--url=$NGROK_DOMAIN" "$PORT" --log=stdout > "$DATA_DIR/cloudflared.log" 2>&1 &
  TUNNEL_PID=$!
  URL="https://${NGROK_DOMAIN#https://}"
  echo "$URL" > "$DATA_DIR/tunnel_url.txt"
  echo "[TUNNEL] Permanent HTTPS URL: $URL"
elif command -v tailscale >/dev/null 2>&1 && tailscale status >/dev/null 2>&1; then
  TS_HOST="$(tailscale status --json 2>/dev/null | "$VENV_PY" -c 'import json,sys; print((json.load(sys.stdin).get("Self",{}).get("DNSName","")).rstrip("."))' 2>/dev/null || true)"
  if [ -n "$TS_HOST" ]; then
    tailscale funnel --bg "$PORT" >/dev/null 2>&1 || true
    URL="https://$TS_HOST"
    echo "$URL" > "$DATA_DIR/tunnel_url.txt"
    echo "[TUNNEL] Permanent Tailscale Funnel URL: $URL"
  fi
elif command -v cloudflared >/dev/null 2>&1; then
  echo "[TUNNEL] Starting Cloudflare HTTPS Tunnel (HTTP/2 mode for mobile hotspots) -> http://127.0.0.1:$PORT ..."
  for attempt in 1 2 3; do
    cloudflared tunnel --no-autoupdate --protocol http2 --url "http://127.0.0.1:$PORT" > "$DATA_DIR/cloudflared.log" 2>&1 &
    TUNNEL_PID=$!
    URL=""
    for _ in $(seq 1 24); do
      URL="$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$DATA_DIR/cloudflared.log" | head -n 1 || true)"
      if [ -n "$URL" ]; then
        echo "$URL" > "$DATA_DIR/tunnel_url.txt"
        echo "[TUNNEL] Live HTTPS URL: $URL"
        break
      fi
      if ! kill -0 "$TUNNEL_PID" 2>/dev/null; then
        break
      fi
      sleep 0.5
    done
    if [ -n "$URL" ]; then
      break
    fi
    if [ -n "$TUNNEL_PID" ] && kill -0 "$TUNNEL_PID" 2>/dev/null; then
      kill "$TUNNEL_PID" 2>/dev/null || true
    fi
    TUNNEL_PID=""
    echo "[TUNNEL] Attempt $attempt timed out, retrying..."
    sleep 2
  done
fi

if command -v node >/dev/null 2>&1 && [ -d "$WA_DIR/node_modules" ]; then
  echo "[WA-BRIDGE] Starting Hermes-style WhatsApp QR bridge on http://127.0.0.1:8095 ..."
  WA_HUB_URL="http://127.0.0.1:$PORT" WA_BRIDGE_PORT=8095 node "$WA_DIR/bridge.mjs" > "$DATA_DIR/wa_bridge.log" 2>&1 &
  WA_PID=$!
fi

BIND_HOST="${AGRIMIND_PI_HOST:-127.0.0.1}"
echo "[SERVER] Dashboard: http://${BIND_HOST}:$PORT  |  (LAN IP detected: $LAN_IP; set AGRIMIND_PI_HOST=0.0.0.0 to bind all interfaces)"
"$VENV_PY" -u "$HUB_DIR/laptop_server.py" --host "$BIND_HOST" --port "$PORT" &
SERVER_PID=$!
wait "$SERVER_PID"
