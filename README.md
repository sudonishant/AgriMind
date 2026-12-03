  # AgriMind AI (`v2.4.0+10`)

Complete edge-AI farm security, irrigation automation, bio-acoustic wildlife deterrence, live phone-to-speaker megaphone, and WhatsApp bot platform built with **Flutter (Android)**, **Python OpenCV/YOLOX-S Laptop Hub**, **ESP32 (Soil Moisture + Water Pump Relay)**, **Baileys WhatsApp Bridge**, **Cloudflare Named Tunnel**, and **Zoho Catalyst Slate UI**.

---

## Pre-built Android APK

- **Latest Release APK:** [`Builds/AgriMind-2.4.0+10.apk`](Builds/AgriMind-2.4.0+10.apk) (`54.1 MB`, package `com.agrimind.agrimind_v2`)
- **SHA-256:** `9439047ab5f82a88b7246ab9649b68e6bb94409b39376e896c4261a6b8a78457`

### Quick Phone Install (`adb`)
1. Phone me **Developer Options -> USB Debugging ON** karein aur data cable se connect karein (`Allow USB debugging`).
2. Install aur launch karein:
   ```bash
   adb install -r Builds/AgriMind-2.4.0+10.apk
   adb reverse tcp:8080 tcp:8080
   adb shell monkey -p com.agrimind.agrimind_v2 -c android.intent.category.LAUNCHER 1
   ```
3. App khol kar **Setup** me daalein:
   - **Hub URL:** Aapka permanent Cloudflare HTTPS domain (e.g. `https://agrimind.example.com`), ya same Wi-Fi LAN IP (`http://<LAPTOP_LAN_IP>:8080`), ya USB par `http://127.0.0.1:8080`.
   - **Access Token:** `laptop_hub/.env.laptop` ka `AGRIMIND_PI_TOKEN`.

---

## Architecture & Key Features

| Module | Path | Capabilities |
|---|---|---|
| **Android Flutter App** | [`lib/`](lib/), [`android/`](android/) | Soil moisture, safe pump control, Saved Safety Pictures + **Save / Share Picture**, **Live Phone Mic (`AudioRecord` -> `/api/audio/talk`)**, `"Hey AgriMind"` voice assistant, WhatsApp/OpenRouter config, Activity log (**Action Taken + Why/Reason**) |
| **Laptop Edge Hub** | [`laptop_hub/`](laptop_hub/) | 80-class **YOLOX-S (`640x640`)** + cross-class NMS (`_suppress_overlapping_classes`), leaf HSV health analyzer, 70%–85% siren confirmation gate, species-specific audio deterrents, `/api/audio/talk`, `/api/events`, OpenRouter key-pool failover |
| **Sound Pack + AI Voices** | [`Bihar_Crop_Deterrent_Sound_Pack/`](Bihar_Crop_Deterrent_Sound_Pack/) | Wildlife/predator calls (Wikimedia CC0/CC-BY-SA), dense **CC0 real Firecracker bursts**, plus Neural Hindi AI human alert voices (`edge-tts`) |
| **ESP32 Field Node** | [`agrimind_esp32_node/`](agrimind_esp32_node/) | Soil Moisture ADC (`GPIO 34`) + Active-LOW Pump Relay (`GPIO 26`) in `WIFI_AP_STA` + `http://agrimind.local` mDNS |
| **Web Dashboard (Slate)** | [`slate_app/`](slate_app/), [`laptop_hub/dashboard_ui.py`](laptop_hub/dashboard_ui.py) | Standalone responsive web HUD with Live Mic browser streamer, activity log, camera stream, leaf diagnosis, QR link |
| **Pi Reference Backend** | [`Pi_Backend/`](Pi_Backend/), [`backend/`](backend/) | Local SQLite safety capture store (`SafetyHistoryStore`), Bluetooth audio sink manager, shared Pi contract |

---

## Step-by-Step Setup Processes

### 1. ESP32 Hardware Wiring & Firmware (Soil Sensor + Pump Switch)

Flash [`agrimind_esp32_node/agrimind_esp32_node.ino`](agrimind_esp32_node/agrimind_esp32_node.ino) via Arduino IDE (`home_ssid` aur `home_pass` me apna Wi-Fi SSID/password update karein):

| Hardware Module | Module Pin | ESP32 Pin | Notes |
|---|---|---|---|
| **Relay / Pump** | `VCC` | `VIN` (`5V`) | Power supply |
| **Relay / Pump** | `GND` | `GND` | Common ground |
| **Relay / Pump** | `IN` | **`GPIO 26`** | Active-LOW (`LOW = ON`, `HIGH = OFF`) |
| **Soil Moisture Sensor** | `VCC` | **`3.3V`** | Keeps ADC input safely in 0–3.3V range |
| **Soil Moisture Sensor** | `GND` | `GND` | Common ground |
| **Soil Moisture Sensor** | `AOUT` | **`GPIO 34`** | ADC1 channel (works reliably alongside Wi-Fi) |

Firmware endpoints exposed by ESP32:
- `GET /status` -> `{"state": false, "pump": "off", "soil_raw": 2400, "soil_percent": 55, "category": "moist"}`
- `GET /pump/on`, `GET /pump/off`, `GET /toggle`
- Auto-discovered by Laptop Hub via `http://agrimind.local` / `http://esp32.local` (or set custom IP in Dashboard / App).

---

### 2. Laptop Hub Installation & Launch

```bash
python3 -m venv .venv-laptop
.venv-laptop/bin/pip install opencv-python numpy edge-tts

# Create runtime secrets file (never commit .env.laptop!)
cp laptop_hub/.env.laptop.example laptop_hub/.env.laptop
chmod 600 laptop_hub/.env.laptop
```

Download **YOLOX-S (`640x640`)** ONNX model (`34.2 MB`, improves animal/object classification accuracy and fixes small-model animal confusion):
```bash
mkdir -p laptop_hub/models
curl -fSL -o laptop_hub/models/yolox_s.onnx \
  https://github.com/Megvii-BaseDetection/YOLOX/releases/download/0.1.1rc0/yolox_s.onnx
```

Install WhatsApp bridge dependencies (one-time) and start everything cleanly:
```bash
cd laptop_hub/wa_qr_bridge && npm install && cd ../..
./laptop_hub/start_laptop_hub.sh
```

> Note: If your shell exports an `HTTP_PROXY` / `HTTPS_PROXY`, run `env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy ./laptop_hub/start_laptop_hub.sh` so `cloudflared` and local loopback calls connect directly.

---

### 3. Permanent HTTPS Domain via Cloudflare Named Tunnel

To serve the Hub permanently over HTTPS (example `https://agrimind.<yourdomain>`):
1. Authenticate `cloudflared` once on the laptop (writes `~/.cloudflared/cert.pem`, never commit certificates or tokens):
   ```bash
   cloudflared tunnel login
   ```
2. Create a named tunnel (`agrimind-hub`), point DNS CNAME (`agrimind.<yourdomain> -> <TUNNEL_ID>.cfargotunnel.com`, proxied), and configure ingress to `http://127.0.0.1:8080`.
3. Alternatively, export `AGRIMIND_TUNNEL_TOKEN` inside `laptop_hub/.env.laptop` (`0600`).
4. [`laptop_hub/start_laptop_hub.sh`](laptop_hub/start_laptop_hub.sh) automatically launches `cloudflared tunnel --no-autoupdate --protocol http2 run` (HTTP/2 avoids UDP QUIC drops on mobile hotspots).

---

### 4. Species-Specific Deterrents, AI Human Voices & Live Mic

- **Per-Species Sound Mapping** (when confidence passes the `70%–85%` confirmation gate in [`laptop_hub/vision_engine.py`](laptop_hub/vision_engine.py)):
  - **`cat`** -> Real Dog Bark (`dog_bark_real_CC-BY-SA-3.0.ogg`) -> Firecracker -> Hindi AI Alert
  - **`dog`** -> Real Firecracker (`firecracker_bursts_CC0.ogg`) -> Tiger Growl -> Predator Roar
  - **`bird`** -> Sparrowhawk Call (`sparrowhawk_XC467097_CC-BY-SA-4.0.mp3`) -> House Crow Mob -> Firecracker
  - **`cow` / `horse` / `sheep`** -> Tiger Roar / Growl -> Dog Bark -> Dhol Drumbeat -> Firecracker
  - **`elephant`** -> Honeybee Hive Buzz -> Bee Swarm -> Elephant Trumpet
  - **`person`** -> Neural AI Hindi Intruder Alert (`AI_Human_Voices/voice_hi_intruder.mp3`) -> Firecracker -> Dog Bark
- **Live Mic Walkie-Talkie (`POST /api/audio/talk`):**
  - Tap **Live Mic** in the Android app top bar / Speaker screen (or **Live Mic: OFF/ON** in the Web Dashboard) to stream 16 kHz mono WAV speech live to the Hub / Bluetooth speaker.
- **Full Activity Accountability (`/api/events` & WhatsApp Captions):**
  - Every detection deterrent, live mic broadcast, pump action, and WhatsApp command logs **`action_taken`** + **`reason`** (why the action occurred), displayed in the App **Records / Events** tab, Web Dashboard **Activity Log**, and WhatsApp photo alerts.

---

## Development, Testing & APK Rebuild

```bash
# 1. Laptop Hub unit & integration suite (13 tests)
.venv-laptop/bin/python -m unittest discover -s laptop_hub -p "test_*.py" -v

# 2. Flutter unit & widget suite (55 tests)
NO_PROXY=127.0.0.1,localhost flutter test --reporter compact

# 3. Rebuild Zoho Catalyst Slate bundle (`slate_app/` & `agrimind-slate-app.zip`)
.venv-laptop/bin/python laptop_hub/build_slate_bundle.py

# 4. Build release Android APK (JDK 21 + Android SDK configured)
export JAVA_HOME=/home/neeshant/jdk-21 PATH="/home/neeshant/jdk-21/bin:$PATH"
flutter build apk --release --android-skip-build-dependency-validation
```

---

## Security Hygiene Checklist

- Never commit `.env.laptop`, `laptop_hub/data/` (runtime safety photos, `history.sqlite3`, `ai_secrets.json`, `wa_session/`), `~/.cloudflared/cert.pem`, or `wifi_switch.ino` containing real Wi-Fi credentials.
- All protected API endpoints (`/api/status`, `/api/events`, `/api/pump/command`, `/api/safety/history`, `/api/audio/talk`, `/api/ai/*`, `/api/whatsapp/*`) require `Authorization: Bearer <AGRIMIND_PI_TOKEN>`.
