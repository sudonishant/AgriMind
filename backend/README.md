# AgriMind backend — HTTPS deployment

Yeh FastAPI backend farm telemetry, owner-authenticated controls, Gemini chat/photo/live sessions, periodic camera email alerts ke liye hai. **Default mode `hardware` hai, lekin edge URL/token unset hain, isliye real status/commands/camera fail closed as unavailable. Public server is build ke saath deploy nahi hua hai.** Hardware ko separately commission karein; default kisi physical output ko enable nahi karta. Simulation sirf explicit local development/test configuration ke liye hai.

Detailed, Hinglish deployment steps, read-only HTTPS smoke check, and the optional Render Free demo caveats: [DEPLOYMENT_HTTPS.md](DEPLOYMENT_HTTPS.md).

## Server par deploy karein

Python image 3.12 use karti hai. Docker + Compose, apna domain aur server chahiye.

1. `.env.example` se private `.env` banayein, ya supplied private owner config ko yahan restore karein. `.env` ko public source/Git mein commit na karein.
2. `AGRIMIND_HOSTNAME` ko actual domain set karein; DNS server ke IP par point karein. `AGRIMIND_API_TOKEN` ek long random owner credential hona chahiye. TCP 80/443 inbound allow karein; UDP 443 optional hai.
3. `docker compose up --build -d` run karein. `docker compose ps` aur `docker compose logs --tail=100 backend caddy` se readiness check karein. Logs share karne se pehle secrets ke liye inspect karein.
4. Caddy public HTTPS terminate karta hai; backend sirf internal container network par hai. App mein `https://your-domain` + `AGRIMIND_API_TOKEN` configure karein. Alert recipient ko owner auth ke saath save/enable karein aur periodic snapshot consent dein; email OTP nahi hai.

Database `agrimind-db` named volume mein persist hota hai. SQLite ka consistent backup banayein. `docker compose down` volumes preserve karta hai; **`docker compose down -v` data delete karta hai**. Ek backend worker/replica hi chalayein: periodic alert monitor aur conservative Live issuance limits process-local hain.

## Free-only Gemini configuration

```dotenv
AGRIMIND_AI_PROVIDER=gemini
GEMINI_API_KEY=your-private-key
GEMINI_TEXT_MODEL=gemini-3.1-flash-lite
GEMINI_LIVE_MODEL=gemini-3.1-flash-live-preview
GEMINI_LIVE_ENABLED=true
```

Billing-disabled Google AI Studio project use karein. Selected models allowlisted/free-tier eligible hain; generic key se billing state verify nahi hoti. Quotas, availability aur Google free-tier data-use terms apply hote hain. Failure par automatic paid/model/OpenRouter fallback nahi hai. Legacy OpenRouter code sirf explicit owner provider selection par use hota hai; supplied configuration ko `gemini` hi rakhein.

Chat aur leaf-photo requests server-side key use karti hain. Leaf endpoint Gemini mode mein actual JPEG/PNG upload (maximum 5 MiB) leta hai; model suggestions confirmed diagnosis nahi hain. Live voice/camera phone ko short-lived single-use token deta hai, permanent key nahi. [Live setup](GEMINI_LIVE_SETUP.md) aur [Email alerts](ALERTS_SETUP.md) mein detail hai. Weather ke liye separate `WEATHER_API_KEY` chahiye; Gemini forecast source nahi hai.

## Authentication aur real hardware

Protected reads/writes/provider routes `X-API-Key` require karte hain. Missing server token par protected endpoints unavailable aur invalid client key par 401 milta hai. Owner key APK mein embedded nahi hai; trusted owner device par configure karke secure storage mein save hoti hai. Email address verification/ownership ka koi claim nahi kiya jata; owner API key trusted single-owner authorization hai, public login system ya independent pump authorization nahi. Public multi-tenant release ke liye per-user identity/roles/gateway add karein.

Hardware mode ke liye [HARDWARE_SETUP.md](HARDWARE_SETUP.md) follow karein. Edge requests distinct `Authorization: Bearer` credential aur HTTPS use karti hain. Localhost HTTP exception sirf local development/edge reverse-proxy ke liye hai; Android release cleartext HTTP allow nahi karti. Missing edge/camera/sensors par hardware route fail hoti hai, fake success nahi milta. SQLite history aur telemetry source/freshness flags ko actual measurements ka proof tabhi maanein jab commissioned sensor adapter valid fresh observations de.

## Local development

```sh
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
# Private .env edit karein; set owner token and writable AGRIMIND_DB_PATH.
set -a; . ./.env; set +a
uvicorn main:app --host 127.0.0.1 --port 8000
```

Local HTTP address production APK mein use nahi hoga; actual HTTPS endpoint chahiye. Tests: `pip install -r requirements-dev.txt` aur `pytest -q tests`. Provider tests network/email calls mock karte hain; real phone/hardware/deployed-server acceptance alag hai. Docker manifests supplied hain, lekin is environment mein Docker image build/run karke validate nahi hui hai.
