# AgriMind AI — Smart Farm Hub (No Raspberry Pi Needed)

Run the entire AgriMind AI edge vision, ESP32 irrigation, live camera feed, and WhatsApp remote control system natively on your laptop + web (Zoho Catalyst Slate / Cloudflare HTTPS).

## Key Features Implemented

- **Pi-Free Modern Command Center (`/` & `slate_app/`):** Dark-emerald UI without Virtual ST7735 or Raspberry Pi dependencies. Features live SVG Soil Moisture gauge, Motor Pump controls, Live Camera HUD (`Live: ON`, `AI Boxes: ON`, `FPS` readout, `Snapshot`), WhatsApp QR pairing, **"Hey AgriMind" Alexa-style voice control**, and Deterrent Speaker pad.
- **Enhanced OpenCV YOLOX-80 + Leaf Health + 70-80% Siren Gate (`vision_engine.py`):** Captures from `/dev/video0`, detects all 80 COCO classes (`person`, animals, plants, objects), scores plant leaf health (chlorophyll green vs yellowing/blight spots), serves live annotated frames (`/api/camera/annotated-frame`) and MJPEG streaming (`/api/camera/stream`), and only fires automated deterrent sirens (`voice_siren_sweep`) when threats reach confirmed `70%–80%+` confidence (`siren_min_confidence`, default `72%`).
- **OpenRouter Multi-Key Pool + Fast Free Models (`openrouter_ai.py`):** Automatic key/model failover (`OPENROUTER_API_KEYS` env var or runtime `0600` key manager via `/api/ai/config` — never hardcoded in source files).
- **Hermes-Style WhatsApp Remote Control (`wa_qr_bridge/` + `whatsapp_bot.py`):**
  - Scan QR via WhatsApp **Linked Devices** directly inside the dashboard or Flutter app (`GET /api/whatsapp/qr-status`, `POST /api/whatsapp/qr-connect`).
  - Handles Baileys v7 `@lid`, self-chat ("Message Yourself"), incoming chats on the connected WhatsApp number (`reply_all_chats`), and leaf/object photo messages.
  - Supports Meta Cloud API & Twilio webhooks (`GET`/`POST /api/whatsapp/webhook`) and interactive command console (`POST /api/whatsapp/command`).
  - Commands (Hindi / Hinglish / English): `STATUS` / `HALAT`, `PHOTO` / `CAMERA` / `SCAN` (replies with live webcam photo!), `LEAF` / `PATTI`, `PUMP ON` / `MOTOR CHALU`, `PUMP OFF` / `MOTOR BAND`, `SIREN` / `TIGER` / `HAWK` / `STOP SOUND`, `AUTO ON` / `AUTO OFF`, `HELP`, plus natural AI Q&A.
  - Optional automatic WhatsApp photo push when a confirmed threat is detected (`auto_alert_enabled`).
- **Updated Flutter Android App (`lib/`, `android/`):**
  - Updated `SetupScreen` & `PiApiClient` to connect from anywhere via HTTPS (`https://...trycloudflare.com` / Zoho Catalyst) or LAN IP without Pi/Tailscale restrictions.
  - Added hands-free **"Hey AgriMind"** voice wakeup bar (`VoiceAssistantController`), `WhatsAppControlScreen` (`lib/whatsapp_control_screen.dart`), OpenRouter multi-key & 70–80% siren gate controls, smooth annotated camera preview polling, and `AgriMind-2.4.0+10.apk` build support.

## Quick Start

```bash
git clone <your-repo-url> AgriMind && cd AgriMind
./laptop_hub/start_laptop_hub.sh
```

The script creates `.venv-laptop`, installs `laptop_hub/requirements.txt`, and
generates `laptop_hub/.env.laptop` (mode `0600`) with a random `AGRIMIND_PI_TOKEN`
on first run. All paths are resolved relative to the checkout, so it works on any
Linux computer or Raspberry Pi — no developer-specific directories.

This creates `laptop_hub/.env.laptop` (`chmod 600`) with `AGRIMIND_PI_TOKEN`, starts the Cloudflare Quick HTTPS Tunnel (`data/tunnel_url.txt`), launches the WhatsApp QR Bridge (`127.0.0.1:8095`), and runs `laptop_server.py` (`0.0.0.0:8080`).

## Zoho Catalyst Slate Bundle

Generate the static web bundle + ZIP for Zoho Catalyst Slate (`slate_app/` & `agrimind-slate-app.zip`):

```bash
.venv-laptop/bin/python laptop_hub/build_slate_bundle.py
```

Upload `agrimind-slate-app.zip` under **Deploy By Direct Upload -> Select File** in Zoho Catalyst Slate (`Development`), then paste your Cloudflare HTTPS Hub URL and `AGRIMIND_PI_TOKEN` (from `laptop_hub/.env.laptop`) in the top bar of the hosted web app.

## Run Tests

```bash
PYTHONPATH=Pi_Backend:laptop_hub .venv-laptop/bin/python -m pytest -q laptop_hub
```

## Security defaults (fail-closed)

Remote control is **disabled until configured**. See [SECURITY.md](../SECURITY.md).

| Variable | Purpose |
|---|---|
| `AGRIMIND_PI_TOKEN` | Owner API token (auto-generated on first run) |
| `AGRIMIND_ESP32_URL` / `AGRIMIND_ESP32_TOKEN` | Commission the pump node; unset = pump commands rejected |
| `WHATSAPP_OWNER_PHONE` / `WHATSAPP_ALLOWED_PHONES` | Only these numbers may send commands |
| `WHATSAPP_APP_SECRET` | Meta webhook signature verification |
| `WHATSAPP_TWILIO_AUTH_TOKEN` | Twilio webhook signature verification |
| `AGRIMIND_PUBLIC_URL` | Exact public origin used to validate webhook signatures |
| `AGRIMIND_TUNNEL_URL` | Your own HTTPS hostname (no personal domain is baked in) |
| `AGRIMIND_SOUND_DIR` | Override the deterrent sound pack location |

Command parsing uses word boundaries, so a question like
"bandar ko kaise bhagaye?" is answered by AI chat instead of switching the pump
off (the old substring matcher treated "bandar" as "band" = OFF).
