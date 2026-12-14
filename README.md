# AgriMind AI (`v2.4.0+10`) — Edge-AI Smart Crop Protection & Fail-Closed Smart Irrigation Hub

**AgriMind AI** is an open-source, local-first **Edge-AI precision agriculture & smart farm security system** designed and built by **sudonishant**.

It combines **YOLOX-S (`640x640`) computer vision**, **HSV crop leaf stress detection**, **species-specific bio-acoustic wildlife deterrence + Neural Hindi AI voices**, **live phone-to-speaker walkie-talkie streaming**, **fail-closed ESP32 soil-moisture pump automation**, **WhatsApp photo & reason alerts**, and **Cloudflare HTTP/2 remote HTTPS access** with a pre-built **Flutter Android App (`v2.4.0+10`)**.

---

## Project Presentation (14-Slide Deck & Vector PDF)

- **PowerPoint Deck (`.pptx`):** [`Presentations/AgriMind_AI_Modern_English_School_Nawada_Aryan_Raj_Prem_Akhilesh_Lav.pptx`](Presentations/AgriMind_AI_Modern_English_School_Nawada_Aryan_Raj_Prem_Akhilesh_Lav.pptx) (`14` widescreen slides, `38` embedded diagrams/captures)
- **PDF Version (`.pdf`):** [`Presentations/AgriMind_AI_Modern_English_School_Nawada_Aryan_Raj_Prem_Akhilesh_Lav.pdf`](Presentations/AgriMind_AI_Modern_English_School_Nawada_Aryan_Raj_Prem_Akhilesh_Lav.pdf) (`14` vector pages)

## Drawings & Design Diagrams

| Diagram | Description | Preview |
|---|---|---|
| **Field Controller Wiring Diagram** | Raspberry Pi 5 + ESP32 + Camera + Auto Cracker Machine + Audio + Soil Sensor + Pump Relay | ![Field Controller Wiring](docs/images/agrimind_field_controller_wiring.jpg) |
| **Full Pi + ESP32 Circuit (SVG)** | Complete Raspberry Pi 5 + ESP32 + Webcam + Soil + Relay + Pump + App & WhatsApp diagram | ![Full Pi & ESP32 Circuit](docs/images/agrimind_full_pi_circuit_diagram.svg) |
| **Hardware Circuit Diagram (SVG)** | Classic ESP32 + Soil Sensor + Active-LOW Relay + Water Pump schematic | ![Hardware Circuit Diagram](docs/images/agrimind_circuit_diagram.svg) |
| **Exploded Hardware & Wiring (SVG)** | Full exploded view & pin-to-pin color-coded wire schematic | ![Exploded Wiring SVG](docs/images/agrimind_exploded_wiring_detailed.svg) |
| **Working Prototype Flow** | Physical testbed (water bucket, soil probe, Crossbeats Bluetooth speaker) -> Edge Hub -> App screens | ![Working Prototype Flow](docs/images/prototype_demo_diagram.png) |
| **System Architecture** | End-to-End Edge Hub, ESP32, Cloudflare Tunnel & Mobile/WhatsApp flow | ![System Architecture](docs/images/arch_v24_diagram.png) |
| **ESP32 Wiring Schematic** | Pin-to-pin Soil Moisture (`GPIO 34`) & Active-LOW Pump Relay (`GPIO 26`) | ![ESP32 Wiring](docs/images/esp32_wiring_diagram.png) |
| **Bio-Acoustic Deterrents** | Species-to-sound escalation matrix & Hindi AI voices | ![Bio-Acoustic Matrix](docs/images/species_deterrent_diagram.png) |
| **Action & Reason Audit** | `LaptopEventJournal` `action_taken` + `reason` pipeline | ![Audit Trail](docs/images/action_reason_audit_diagram.png) |
| **Security & Cloud Layers** | Cloudflare HTTP/2, fail-closed pump lock & secret hygiene | ![Security Layers](docs/images/security_cloud_diagram.png) |
| **Future: Night & Multi-Cam** | Solar-pole IR Night Vision & Multi-Camera Perimeter Mesh | ![Future Night Vision](docs/images/future_night_multicam.jpg) |
| **Future: IITK–ScaNxt Soil Tech** | Portable NIR Soil Nutrient Sensing (*Bhu-Parikshak*) integration | ![Future IITK Soil Tech](docs/images/future_iitk_soil_spectrometer.jpg) |

---

## Real-World Farming Problems Solved

1. **Nocturnal Wildlife & Bird Crop Raids:** Automated 24x7 perimeter monitoring deters cattle, wild boars, nilgai, dogs, and bird flocks without requiring farmers to guard open fields overnight.
2. **Animal Misclassification & Habituation:** Replaces low-resolution `416x416` YOLO Nano `"cat"` false triggers with **`YOLOX-S (640x640)` + cross-class NMS (`_suppress_overlapping_classes`, `IoU >= 0.62`) + `70%–85%` confirmation gate**, firing real CC0/CC-BY-SA predator/bee/cracker audio instead of robotic Python beeps.
3. **Pump Dry-Run & Over-Irrigation:** ESP32 `GPIO 34` (`ADC1`) reads soil moisture on a `3.3V` rail while `GPIO 26` (`Active-LOW`) keeps pumps **fail-closed (`Latched`)** whenever the node is offline.
4. **Silent Disease & Blind Automation:** Real-time HSV chlorophyll/yellowing/blight scoring (`health_score`) + OpenRouter vision consult, paired with full **`action_taken` + `reason`** logging and saved JPEG evidence photos.

---

## 🚀 Quick Setup Guide (Pi / Windows / Linux)

Neeche **simple step-by-step** setup hai — Raspberry Pi, Windows, ya Linux laptop,
jis par bhi hub chalana ho. Pehle diagram dekhein, phir apna platform chunein.

### System diagram — kaun kis se judta hai

```mermaid
flowchart LR
    subgraph FIELD["🌾 Khet (Field)"]
        ESP["ESP32 Node<br/>Soil sensor + Pump relay"]
        CAM["📷 USB Camera"]
        SPK["🔊 Speaker / Siren"]
    end
    subgraph HUB["🖥️ Hub — Pi / Windows / Linux"]
        SRV["AgriMind Server<br/>port 8080"]
        AI["YOLOX AI + Leaf health"]
        SRV --- AI
    end
    PHONE["📱 Android App"]
    WA["💬 WhatsApp"]
    CF["☁️ Cloudflare Tunnel<br/>(remote HTTPS)"]

    CAM -->|USB video| SRV
    SRV -->|deterrent sound| SPK
    SRV <-->|Wi-Fi HTTP + token| ESP
    PHONE <-->|LAN HTTP / HTTPS| SRV
    WA <-->|QR bridge / webhook| SRV
    SRV <--> CF
    CF <-->|internet se| PHONE
```

<details>
<summary>📐 Simple text diagram (agar Mermaid render na ho)</summary>

```
                 ┌──────────────────────────────┐
   📷 Camera ───▶│                              │◀──▶  WhatsApp
   (USB)         │   HUB  (Pi/Windows/Linux)    │     (QR / webhook)
                 │   AgriMind Server :8080      │
   🔊 Speaker ◀──│   + YOLOX AI + Leaf health   │◀──▶ ️ Cloudflare
   (deterrent)   │                              │     Tunnel (HTTPS)
                 └──────────────┬───────────────┘          │
                                │ Wi-Fi HTTP + token       │ internet
                                ▼                          ▼
                        ┌───────────────┐          ┌───────────────┐
                        │  ESP32 Node   │          │  📱 Android App │
                        │ Soil + Pump   │          │  (phone)      │
                        └───────────────┘          └───────────────┘
```
</details>

### Kya kahan chalta hai (platform support)

| Feature |  Raspberry Pi |  Windows | 🐧 Linux laptop |
|---|:---:|:---:|:---:|
| Hub server + Dashboard (`:8080`) | ✅ | ✅ | ✅ |
| ESP32 pump + soil control | ✅ | ✅ | ✅ |
| WhatsApp remote control | ✅ | ✅ | ✅ |
| AI chat (OpenRouter/Gemini) | ✅ | ✅ | ✅ |
| Phone app connection | ✅ | ✅ | ✅ |
| USB camera + YOLOX detection | ✅ | ⚠️ WSL2 chahiye | ✅ |
| Speaker / siren deterrent audio | ✅ | ⚠️ WSL2 chahiye | ✅ |

> **Windows note:** Camera (V4L2) aur speaker (PipeWire/Bluetooth) Linux features
> hain. Windows par hub `--no-camera` ke saath chalta hai — dashboard, WhatsApp,
> ESP32 pump/soil, aur AI chat sab kaam karte hain. Live camera + audio ke liye
> **Raspberry Pi** ya **WSL2** use karein.

### Step 0 — Cheezein ready karein

- **Hardware:** ESP32 board, soil-moisture sensor, relay module, USB camera (optional), speaker (optional).
- **Ek computer:** Raspberry Pi (4/5), Windows 10/11 PC, ya Linux laptop — jo same Wi-Fi par ho.
- **Software:** Python 3.10+ ([python.org](https://www.python.org/downloads/) — Windows par *"Add python.exe to PATH"* tick karein). Node.js sirf WhatsApp QR bridge ke liye (optional).
- **Phone:** Android app (APK) — [neeche](#android-apk) dekhein.

### Step 1 — ESP32 flash karein (sab platforms ke liye same)

1. Arduino IDE me [`agrimind_esp32_node/agrimind_esp32_node.ino`](agrimind_esp32_node/agrimind_esp32_node.ino) kholein.
2. `NODE_TOKEN` me ek long random secret daalein, `home_ssid`/`home_pass` me apna Wi-Fi.
3. Wiring + flash karein — detail [Step 1 (ESP32)](#1-esp32-hardware-wiring--firmware-soil-sensor--pump-switch) me hai.
4. **Abhi pump connect na karein** — pehle hub se test karenge.

### Step 2 — Hub chalayein (apna platform chunein)

#### 🍓 A) Raspberry Pi

```bash
# Pi par (Raspberry Pi OS / Ubuntu):
sudo apt update && sudo apt install -y python3-venv python3-pip git v4l-utils
git clone <your-repo-url> AgriMind && cd AgriMind
./laptop_hub/start_laptop_hub.sh
```

Pehli baar me script khud venv banata hai, dependencies install karta hai, aur ek
**random secret token** ke saath `laptop_hub/.env.laptop` likhta hai. Camera +
speaker Pi par full chalte hain. Hamesha ke liye boot par chalana ho to
`Pi_Backend/deploy/install.sh` (systemd service) use karein.

#### 🪟 B) Windows

1. Python install karein (PATH me add karein), phir repo clone/download karein.
2. File Explorer me `laptop_hub\start_laptop_hub.bat` par **double-click** karein
   (ya `cmd` me chalayein):

   ```bat
   cd AgriMind\laptop_hub
   start_laptop_hub.bat
   ```

Ye khud venv banata hai, dependencies install karta hai, random token ke saath
`.env.laptop` likhta hai, aur server `--no-camera` ke saath start karta hai.
Browser me `http://127.0.0.1:8080` kholein. Phone ke liye PC ka LAN IP `ipconfig`
se nikaalein (e.g. `http://192.168.1.50:8080`).

> Windows Firewall pehli baar "Allow access" poochhega — **Private networks** ke
> liye allow karein taaki phone connect ho sake.

#### 🐧 C) Linux laptop

```bash
git clone <your-repo-url> AgriMind && cd AgriMind
./laptop_hub/start_laptop_hub.sh
```

Pi jaisa hi — camera + speaker full chalte hain.

### Step 3 — Phone app connect karein

1. APK install karein ([Android APK](#android-apk) section).
2. App ke **Setup** me:
   - **Hub URL:** same Wi-Fi par `http://<HUB-LAN-IP>:8080` (Pi/Linux/Windows ka LAN IP).
   - **Access Token:** `laptop_hub/.env.laptop` ka `AGRIMIND_PI_TOKEN`.
3. **Connect** dabayein — status, soil, pump controls aa jayenge.

### Step 4 — ESP32 pump commission karein (jab wiring test ho jaye)

`laptop_hub/.env.laptop` me ye **dono** set karein, phir hub restart karein:

```dotenv
AGRIMIND_ESP32_URL=http://agrimind.local
AGRIMIND_ESP32_TOKEN=<wahi NODE_TOKEN jo ESP32 me flash kiya tha>
```

Inke bina pump **fail-closed** rehta hai (commands reject hote hain) — yahi safe
default hai. Relay physically test karne ke baad hi enable karein.

### Step 5 — WhatsApp (optional)

- **QR bridge (personal number):** `cd laptop_hub/wa_qr_bridge && npm install`,
  phir hub restart karein aur dashboard se QR scan karein.
- **Business API (Meta/Twilio):** `.env.laptop` me `WHATSAPP_ALLOWED_PHONES` +
  provider secret set karein. Dono **fail-closed** hain — set kiye bina koi remote
  command nahi chalti. Detail [SECURITY.md](SECURITY.md) me.

### Step 6 — Remote access (optional, bahar se control)

Ghar ke Wi-Fi ke bahar se phone chalana ho to Cloudflare Tunnel lagayein
([Step 3 detail](#3-permanent-https-domain-via-cloudflare-named-tunnel)), phir app
me Hub URL ki jagah apna `https://...` domain daalein.

### ✅ Verify — sab chal raha hai?

```bash
# Hub ke computer par:
curl http://127.0.0.1:8080/                      # dashboard HTML (200)
curl -H "Authorization: Bearer <TOKEN>" http://127.0.0.1:8080/api/status
```

`/api/status` me `pump.state_known: false` + `safety.latched: true` dikhe to woh
**sahi** hai (ESP32 commission nahi hua). Token ke bina `401` aana chahiye.

---

## Android APK

Release binaries ab Git me track nahi hote (54 MB APK history ko bloat karta tha). APK do tarah se milega:

1. **GitHub Releases** se signed APK download karein (maintainer `./scripts/build_release.sh` chala kar release attach karta hai), ya
2. **Khud build karein** — `android/key.properties` (see `key.properties.example`) ke saath:
   ```bash
   ./scripts/build_release.sh
   # APK: build/app/outputs/flutter-apk/app-release.apk
   ```

Purana `Builds/AgriMind-2.4.0+10.apk` (SHA-256 `9439047ab5f82a88b7246ab9649b68e6bb94409b39376e896c4261a6b8a78457`) sirf historical reference hai; naye security fixes ke baad fresh build hi use karein.

### Quick Phone Install (`adb`)
1. Phone me **Developer Options -> USB Debugging ON** karein aur data cable se connect karein (`Allow USB debugging`).
2. Install aur launch karein:
   ```bash
   adb install -r build/app/outputs/flutter-apk/app-release.apk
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
| **Pi Standalone Backend** | [`Pi_Backend/`](Pi_Backend/) | Direct-to-app `/api/*` contract: SQLite safety capture store (`SafetyHistoryStore`), Bluetooth audio sink manager, fail-closed ESP32 pump client |
| **Cloud Backend + Edge** | [`backend/`](backend/) | FastAPI cloud service (`X-API-Key`) jo apne edge script [`pi_edge_script.py`](backend/pi_edge_script.py) se `GET /status` / `POST /pump` contract par baat karta hai — yeh Pi Standalone Backend se **alag** deployment hai |

> **Do alag backend contracts:** Flutter app seedha `Pi_Backend`/Laptop Hub ke `/api/*` endpoints se connect hoti hai. `backend/` wala FastAPI cloud deployment apne `pi_edge_script.py` edge (`/status`, `/pump`) se baat karta hai. Dono ke tests alag hain; ek ko doosre ke URL par point na karein.

---

## Step-by-Step Setup Processes

### 1. ESP32 Hardware Wiring & Firmware (Soil Sensor + Pump Switch)

Flash [`agrimind_esp32_node/agrimind_esp32_node.ino`](agrimind_esp32_node/agrimind_esp32_node.ino) via Arduino IDE. **Commissioning se pehle ye values set karein:**

- `NODE_TOKEN` — long random secret (placeholder rakhne par relay **disabled** rehta hai)
- `home_ssid` / `home_pass` — aapka Wi-Fi
- `AP_PASS` — strong password; `ENABLE_FALLBACK_AP` default `false`

Pump commands **POST-only** hain aur `X-Node-Token` maangte hain. Firmware boot par relay OFF rakhta hai aur `MAX_PUMP_ON_MS` (15 min) ke baad pump khud band kar deta hai — hub crash ya Wi-Fi drop hone par bhi khet nahi doobta.

Hub side par `AGRIMIND_ESP32_URL` **aur** `AGRIMIND_ESP32_TOKEN` dono set karein; warna pump commands fail-closed reject hote hain.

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
- `POST /pump/on`, `POST /pump/off`, `POST /toggle` — `X-Node-Token: <NODE_TOKEN>` required
- `GET /status` ab `max_on_seconds_remaining` aur `token_configured` bhi deta hai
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
# 0. One-time setup (any Linux computer or Raspberry Pi)
python3 -m venv .venv-laptop
.venv-laptop/bin/pip install -r laptop_hub/requirements-dev.txt
python3 -m venv .venv-backend
.venv-backend/bin/pip install -r backend/requirements-dev.txt

# 1. Laptop Hub suite (HTTP contract, auth, intents, vision gate)
PYTHONPATH=Pi_Backend:laptop_hub .venv-laptop/bin/python -m pytest -q laptop_hub

# 2. Pi backend suite (hermetic: no BlueZ/camera/ESP32 needed)
(cd Pi_Backend && ../.venv-laptop/bin/python -m pytest -q)

# 3. FastAPI backend suite
.venv-backend/bin/python -m pytest -q backend/tests tests

# 4. Flutter unit & widget suite
flutter test --reporter compact

# 5. Rebuild Zoho Catalyst Slate bundle (`slate_app/` & `agrimind-slate-app.zip`)
.venv-laptop/bin/python laptop_hub/build_slate_bundle.py

# 6. Build release Android APK (JDK 21 + Android SDK on PATH)
#    Requires android/key.properties — release builds never fall back to debug signing.
./scripts/build_release.sh
```

All six run automatically on every push via [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

---

## Security Hygiene Checklist

- Never commit `.env.laptop`, `laptop_hub/data/` (runtime safety photos, `history.sqlite3`, `ai_secrets.json`, `wa_session/`), `~/.cloudflared/cert.pem`, or `wifi_switch.ino` containing real Wi-Fi credentials.
- All protected API endpoints (`/api/status`, `/api/events`, `/api/pump/command`, `/api/safety/history`, `/api/audio/talk`, `/api/ai/*`, `/api/whatsapp/*`) require `Authorization: Bearer <AGRIMIND_PI_TOKEN>`. Koi fallback/backdoor token nahi hai, aur serve kiya gaya HTML me koi token embed nahi hota.
- WhatsApp remote control **fail-closed** hai: `WHATSAPP_ALLOWED_PHONES` set hone tak koi remote sender trusted nahi, aur webhook signature (`WHATSAPP_APP_SECRET` / `WHATSAPP_TWILIO_AUTH_TOKEN`) verify hoti hai.
- Release APK ke liye `android/key.properties` zaroori hai — debug signing par build fail hota hai.
- **Purane revisions ka hardcoded token public Git history me hai: sabhi deployed tokens rotate karein.** Steps: [SECURITY.md](SECURITY.md).

> **Note:** [`VERIFICATION.md`](VERIFICATION.md) aur [`RELEASE_GUIDE.md`](RELEASE_GUIDE.md) original **v1.2.0** release ke historical record hain (package `com.agrimind.ai.agrimind_app`). Current build `v2.4.0+10` / `com.agrimind.agrimind_v2` hai — un documents ke claims current tree par apply nahi hote.

---

## 🙏 Author & Maintainer

- **sudonishant** — design, development, and maintenance of AgriMind.

### 🧰 Built with

- **[Flutter](https://flutter.dev/)** (Android app) · **[Python](https://www.python.org/)** (hub + backends)
- **[OpenCV](https://opencv.org/)** + **[YOLOX](https://github.com/Megvii-BaseDetection/YOLOX)** (on-device animal/object detection)
- **[ESP32](https://www.espressif.com/)** (soil moisture + pump relay field node)
- **[Baileys](https://github.com/WhiskeySockets/Baileys)** (WhatsApp QR bridge) · **[Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/)** (remote HTTPS)
- **[Open-Meteo](https://open-meteo.com/)** (weather, no API key) · **[OpenRouter](https://openrouter.ai/)** / **[Google Gemini](https://ai.google.dev/)** (AI chat)

### 🔊 Sound & voice assets

- Wildlife / predator calls: **Wikimedia Commons** (CC0 / CC-BY-SA).
- Firecracker bursts: **CC0**.
- Neural Hindi alert voices: **edge-tts**.

> Har asset ka license uske source ke saath attributed hai. Kisi asset ka credit
> reh gaya ho to issue kholein — hum turant add karenge.

---

## Future Scope & Made-in-Bharat Innovation Roadmap

1. **Dedicated Infrared (IR) Night Vision Cameras:** Integrate 850nm IR illuminators & NoIR camera optics on top of our existing CLAHE low-light CV pipeline for clear zero-lux midnight animal recognition.
2. **Synchronized Multi-Camera Perimeter Mesh:** Wire multiple corner RTSP/USB cameras into one central Laptop Edge Hub with zone-tagged WhatsApp photo alerts and directional speaker routing.
3. **IIT Kanpur -> ScaNxt Soil Nutrient Sensing Integration (*Bhu-Parikshak*):** Inspired by **IIT Kanpur** (Prof. Jayant Kumar Singh & team, Dept. of Chemical Engineering) transferring `"Soil Nutrient Sensing Device"` technology to **ScaNxt Scientific Technologies** to take Made-in-Bharat innovation to global markets — combining rapid, chemical-free **Near-Infrared (NIR) Spectroscopy + ML/AI** soil nutrient testing (N, P, K, organic carbon & crop-wise fertilizer guidance) with AgriMind's live ESP32 moisture & fail-closed pump automation.
