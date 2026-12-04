# AgriMind Security Policy & Commissioning Checklist

AgriMind switches a **real irrigation pump** and plays **loud deterrent audio**.
Treat every credential and every actuator endpoint as safety-critical.

## Report a vulnerability

Open a private GitHub security advisory on this repository, or contact the
maintainer directly. Do not file public issues containing working exploits,
tokens, or farm locations.

## Mandatory rotation (historical credential exposure)

Earlier revisions of `Pi_Backend/agrimind_pi.py` contained a hardcoded
"secondary" API token that was accepted **in addition** to the configured owner
token, and the same string was embedded in the HTML served at `/ai`. That string
is public in Git history.

If you ever ran one of those revisions:

1. **Rotate `AGRIMIND_PI_TOKEN` on every Pi / laptop hub immediately.**
2. Rotate any `AGRIMIND_ESP32_TOKEN`, WhatsApp app secret, Twilio auth token,
   OpenRouter key, or Gemini key that was used on that host.
3. Re-flash ESP32 nodes with a fresh `NODE_TOKEN`.
4. Delete old browser `localStorage` entries (`agrimind_pi_token`,
   `agrimind_hub_token`) and re-enter the new token.

The current code has **no fallback credential**: authentication is a single
constant-time comparison against the configured token, and no served page
contains a token. CI fails the build if the legacy string reappears.

## Authentication model

| Surface | Credential | Notes |
|---|---|---|
| Hub / Pi HTTP API | `Authorization: Bearer $AGRIMIND_PI_TOKEN` | Required on all `/api/*` routes |
| ESP32 pump mutations | `X-Node-Token: $AGRIMIND_ESP32_TOKEN` | **POST only**; `/status` stays read-only |
| Meta WhatsApp webhook | `X-Hub-Signature-256` + `WHATSAPP_APP_SECRET` | Rejected when unconfigured |
| Twilio WhatsApp webhook | `X-Twilio-Signature` + `WHATSAPP_TWILIO_AUTH_TOKEN` | Rejected when unconfigured |
| FastAPI backend | `X-API-Key: $AGRIMIND_API_TOKEN` | Write routes disabled until configured |
| Cloud backup | `X-AgriMind-Backup-Key` | Per-user key; HTTPS only |

## Fail-closed defaults (do not weaken these)

* **Pump:** with no `AGRIMIND_ESP32_URL` / `AGRIMIND_ESP32_TOKEN`, every pump
  command is rejected and `/api/status` reports `pump.state_known: false`,
  `safety.latched: true`, `hardware.pump_output_verified: false`. The app must
  never display a verified pump that was not actually read back from hardware.
* **WhatsApp:** with no allowlist, **no** remote sender is trusted. Numbers are
  matched in full (≥10 digits), so a short suffix cannot impersonate the owner.
* **Webhooks:** an unconfigured provider secret returns `503`, never "allow".
* **Command intent:** only explicit orders actuate hardware. Questions such as
  "bandar ko kaise bhagaye?" go to AI chat, not to the pump relay.
* **ESP32 firmware:** boots with the relay OFF, refuses actuation while
  `NODE_TOKEN` is the placeholder, and force-stops the pump after
  `MAX_PUMP_ON_MS` (15 minutes) even if the hub disappears.

## Commissioning checklist

- [ ] Generate a unique token per host: `python3 -c "import secrets; print(secrets.token_urlsafe(32))"`
- [ ] Store secrets only in `laptop_hub/.env.laptop` or `/etc/agrimind/pi.env`, mode `0600`
- [ ] Set `WHATSAPP_OWNER_PHONE` **and** `WHATSAPP_ALLOWED_PHONES` before enabling remote control
- [ ] Set the provider secret for whichever webhook transport you actually use
- [ ] Set `AGRIMIND_PUBLIC_URL` to the exact public origin so signatures validate
- [ ] Flash the ESP32 with a real `NODE_TOKEN` and a strong `AP_PASS`; leave `ENABLE_FALLBACK_AP` false
- [ ] Physically test the relay, then set `AGRIMIND_ESP32_URL` + `AGRIMIND_ESP32_TOKEN`
- [ ] Verify the pump watchdog stops the motor unattended
- [ ] Prefer HTTPS (Cloudflare Tunnel / Tailscale Serve / Caddy) over LAN HTTP
- [ ] Confirm `android/key.properties` exists before shipping an APK — release builds fail without it

## Never commit

`.env*` (except `*.example`), `android/key.properties`, `*.jks` / `*.keystore`,
`laptop_hub/data/` (photos, SQLite, `ai_secrets.json`, `wa_session/`),
`~/.cloudflared/cert.pem`, or firmware containing real Wi-Fi credentials.
