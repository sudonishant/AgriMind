# HTTPS deployment — backend only

Yeh guide **sirf backend** ke liye hai. Backend code Docker + Compose ke saath deploy ho sakta hai, lekin is workspace mein abhi koi domain, VPS, DNS, TLS certificate, ya public host configured nahin hai. Isliye koi live deployment nahin hua. Pehle owner-controlled hosting/domain authorize aur configure karna zaroori hai; koi paid resource yahan provision nahin kiya gaya.

## Production ke liye: apna VPS + Caddy + persistent SQLite volume

Maujooda `compose.yaml` do services banata hai: FastAPI backend internal network par (port 8000 host par publish nahin hota) aur Caddy public ports 80/443 par. Caddy domain ke liye automatic HTTPS certificate obtain/renew karta hai, HTTP ko HTTPS par redirect karta hai, aur WebSocket upgrade ko reverse-proxy karta hai. SQLite `agrimind-db` named Docker volume mein rahega; Caddy ka certificate/config state bhi named volumes mein hai. Caddy API responses par HSTS aur basic browser security headers lagata hai.

1. Linux VPS par supported Docker Engine + Docker Compose plugin install karein. Domain ka DNS `A`/`AAAA` record server IP par point ho; firewall mein TCP `80` aur `443` allow karein. UDP `443` optional (HTTP/3) hai. Host par ek hi backend replica/worker chalayein.
2. Backend directory mein private `.env` banayein: `cp .env.example .env`. `AGRIMIND_HOSTNAME` ko actual DNS name se badlein. `AGRIMIND_API_TOKEN` ko securely locally generate karein, jaise `openssl rand -hex 32`; file permissions restrict karein (`chmod 600 .env`). `.env` ko commit, image, ticket ya chat mein share na karein. API token ke alawa optional service credentials sirf tab set karein jab owner ne unhe authorize kiya ho.
3. Production `.env` mein `AGRIMIND_MODE=hardware` rakhein; `.env.example` mein edge URL/token blank chhodein. Missing edge ke saath hardware routes unavailable/fail closed hain, fake status/camera/actuator success nahi dikhate. Simulation ko sirf explicit local development/test configuration mein use karein. Gemini use karna ho to sirf owner ke billing-disabled Google AI Studio project ki key set karein; `AGRIMIND_AI_PROVIDER=gemini` hi rakhein. Code mein automatic paid/model fallback nahin hai, lekin API-key ki billing/quota settings owner ko khud verify karni hongi. Gemini Live ko kaam ke liye zaroorat ho tabhi enable karein. SMTP Gmail app-password bhi `.env` mein hi backend-only rahe.
4. `docker compose config --quiet` se compose syntax check karein; phir `docker compose up --build -d`. `docker compose ps` aur `docker compose logs --tail=100 backend caddy` inspect karein. Logs share karne se pehle secrets hataayein. Is environment mein Docker CLI available nahin tha, isliye image/compose run validate nahin ho saka.
5. Public domain + certificate active hone ke baad neeche wala smoke checker chalayein. App/API client mein `https://<domain>` configure karein, HTTP URL nahin. Client par owner API token alag se securely configure karein. Smoke checker kisi token ki zaroorat nahin karta.
6. `agrimind-db` volume ka regular, restore-tested SQLite backup/retention plan banayein. `docker compose down` named data preserve karta hai; `docker compose down -v` **database aur Caddy volumes mita deta hai**. Backups aur recovery ko deploy se pehle test karein.

### Safe HTTPS preflight / smoke check

Python 3 standard library par chalne wala `scripts/check_https.py` ek hi unauthenticated `GET /` karta hai. Yeh certificate verification karta hai, redirect follow nahin karta, HTTPS ke alawa URL reject karta hai, aur existing public root JSON health shape check karta hai (`service=AgriMind API`, `status=online`, version/mode/simulated fields). Ismein API token nahin bheja jata. Koi pump/status-control, Gemini, alert email, camera ya provider endpoint call nahin hota.

```sh
python3 scripts/check_https.py https://api.example.com
# Optional timeout:
python3 scripts/check_https.py https://api.example.com --timeout 15
```

Successful check sirf TLS + public API liveness batata hai; auth, database durability, AI quotas, email, sensor freshness, real pump, ya hardware commissioning ka proof nahin hai. Test/preflight mein HTTP ya localhost URL use na karein.

### Physical pump / hardware safety

VPS deployment se hardware commissioning automatic nahin hoti. Deployment default `AGRIMIND_MODE=hardware` aur edge URL/token absent rakhein; is state mein all hardware operations fail closed as unavailable. Physical operation tab tak configure na karein jab tak edge controller, unique edge credential, sensor provenance/freshness, fail-closed interlocks, electrical isolation, watchdog, manual stop, aur on-site supervised commissioning independently verify na hon. Simulation explicit local testing ke liye hi hai. Production single-process/single-replica mode rakhein: alert monitor aur kuch protective limits process-local hain. Backend API internet par rakhna single-owner authenticated control plane hai, public multi-tenant identity/roles nahin; token ko private rakhein. Real field control ke liye free/sleeping platform ka use na karein.

## Render Free suitability — demo only; no Blueprint included

Free-tier hosting ka option investigate kiya gaya, lekin is backend ke liye deployable Render Free Blueprint **jaan-bujhkar include nahin** kiya: isse durable farm service samajhne ka risk hai, jabki local SQLite persistence/uptime guarantee nahin hai. Render Free ko explore karna ho to sirf disposable simulation demo ke roop mein, owner ki alag se manzoori se karein; production database, persistent farm records, alerts ya physical pump se kabhi na jodein. Koi Render deployment/secret entry nahin ki gayi.

**Free Render production-safe nahin hai:** official docs ke mutabik Free web service 15 minute inbound inactivity par sleep hoti hai, wake-up mein lagbhag ek minute ho sakta hai, restart kabhi bhi ho sakta hai, aur local filesystem (SQLite sahit) sleep/restart/redeploy par lose hota hai. Free service persistent disk attach nahin kar sakti. Free Postgres alag se available hai, lekin 30 din baad expire hota hai (aur backups nahin), isliye yeh bhi durable production database ka substitute nahin. Free service outbound SMTP ports `25`, `465`, `587` par traffic nahin bhej sakti; is backend ka SMTP alert delivery wahan unavailable ho sakta hai. Free instance-hours khatam hon to services suspend ho sakti hain. Sleep, ephemeral DB, quota/suspension, process restarts aur SMTP restriction ke kaaran yeh **sirf disposable demo/preview** hai—continuous farm monitoring, alerts, audit history ya actuator control ke liye nahin. Paid plan ka koi fallback/upgrade automatically nahin kiya jayega.

Render Free facts (official docs): [Deploy for Free](https://render.com/docs/free), [Persistent Disks](https://render.com/docs/disks). Details waqt ke saath badal sakti hain; deploy se pehle source docs dobara check karein.

## Verification

```sh
pip install -r requirements-dev.txt
pytest -q tests
python3 scripts/check_https.py --help
```

Local tests backend contract aur checker ke URL/response handling ko verify karte hain; woh public HTTPS deployment ya Docker runtime acceptance ka replacement nahin hain.

## Continuous Pi OpenCV live video

Phone ka explicit Start live video scan authenticated `GET /api/pi/camera/scan/stream` kholta hai. Backend configured Pi ke verified-HTTPS `/camera/scan/stream` ko Bearer credential se connect karta hai. Pi ko sirf local Wi-Fi IP dene se public cloud backend use reach nahi kar sakta: owner-controlled secure tunnel/VPN ya reachable HTTPS edge gateway separately configure karna hoga. Pi token ya owner key URL/query string mein na rakhein; unauthenticated camera port internet par expose na karein.

Caddy configuration mein `flush_interval -1` continuous multipart frames ko promptly forward karta hai; backend `Cache-Control: no-store` aur `X-Accel-Buffering: no` deta hai. Kisi additional CDN/proxy par response buffering/cache disable aur streaming/read timeouts configure karein. Latest preview RAM-backed `/run/agrimind-edge/scan.json` par hota hai; API process ko reviewed group/read access chahiye. Durable metadata outbox alag `/var/lib/agrimind-edge` mein rehta hai.

Pi maximum two simultaneous scan viewers aur ten-minute stream sessions allow karta hai; expiry par phone se explicitly Start dobara karein. Five seconds tak naya camera frame na mile to live status expire hota hai. Real FPS Pi model inference, camera aur network se limited hai; 25/30 FPS ka promise nahi. Video bandwidth/mobile-data use karega, lekin is local-vision/video route mein Gemini ya paid AI fallback call nahi hoti. Optional still JSON route diagnostics ke liye hai, primary phone mode continuous video hai.

Deployment par actual Pi ke saath boxes ko visible scene se compare karein, two-viewer limit aur session expiry verify karein, camera unplug/network loss/background transitions test karein, aur ensure karein ki streaming stop hone par upstream connection close hota hai aur Pi local detection/sound independently continue karte hain. Source tests ya release APK in physical acceptance checks ka replacement nahi hain.
