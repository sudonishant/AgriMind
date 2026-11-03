# Gemini Live backend setup

AgriMind brokers **single-use ephemeral tokens** for native Flutter clients; the long-lived Google API key stays on the backend. This route allocates a session token only. The app must open the WebSocket, send `setup`, and wait for `setupComplete` before presenting itself as connected.

## Free-tier-only configuration

1. Create/use a Google AI Studio API key for a project whose billing is **disabled**. Google documents `gemini-3.1-flash-live-preview` as free-tier eligible (quotas apply; see [Gemini API pricing](https://ai.google.dev/gemini-api/docs/pricing)). A generic API key cannot prove which Google project it belongs to or whether that project has billing enabled. AgriMind therefore cannot enforce or attest the billing state: operator must supply a key from the intended billing-disabled project.
2. Set the server environment, not Flutter assets or the APK:

   ```dotenv
   GEMINI_API_KEY=<server-side key>
   GEMINI_LIVE_ENABLED=true
   GEMINI_LIVE_MODEL=gemini-3.1-flash-live-preview
   ```

   `GEMINI_LIVE_MODEL` is strictly allowlisted to that one model. A model override outside the allowlist fails closed; quota/permission errors are returned as unavailable, with **no alternate model or paid fallback**. The backend does not enable billing. Keep `AGRIMIND_API_TOKEN` separately configured and protect it as the API's installation credential. Do not commit real secrets.
3. Deploy the existing backend and provide the app with its HTTPS base URL and installation API token using the existing secure installation provisioning approach. Do not put `GEMINI_API_KEY` in the app.

Google states that free-tier data may be used to improve Google products. Obtain the user's informed consent before sharing audio/video or the supplied farm context with Google. Consent to starting an individual live session is separate from any periodic alerts consent.

## Session-token API

`POST /api/gemini/live/session` requires `X-API-Key` and this strict JSON body (unknown fields rejected):

```json
{"language":"hi","context":"User-provided farm details, if any","consent":true}
```

Email is not requested or used for Live sessions; email addresses belong only to detection-alert settings. `context` may be empty but must be included, with a maximum of 3,000 characters. The caller must send explicit `consent: true`. Requests use the existing provider-route IP throttling plus process-local limits shared by the authenticated installation owner: one allocation per 30 seconds, 20 per rolling 24 hours, and at most four simultaneous token issuances. These in-memory owner limits reset on process restart and are not a distributed quota system. Client-supplied email fields are rejected as unknown fields.

A successful response is `Cache-Control: no-store` and contains only:

```json
{
  "token":"auth_tokens/…",
  "model":"gemini-3.1-flash-live-preview",
  "websocket_url":"wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained",
  "expires_at":"2030-01-01T00:05:00Z",
  "new_session_expires_at":"2030-01-01T00:01:00Z",
  "max_session_seconds":300,
  "setup":{
    "model":"models/gemini-3.1-flash-live-preview",
    "generationConfig":{"responseModalities":["AUDIO"]},
    "systemInstruction":{"parts":[{"text":"…server-generated agriculture instructions…"}]},
    "inputAudioTranscription":{},
    "outputAudioTranscription":{}
  }
}
```

Expiry values are dynamic UTC timestamps: token expiration is requested within five minutes and new-session creation within one minute. The `setup` object follows the verified current Live WebSocket setup wire schema (`generationConfig.responseModalities`), including transcription configuration. Append the token as the `access_token` query parameter **locally in the client when connecting** to the returned base URL; never store, log, or forward a token in analytics. Use HTTPS for the API and WSS for Gemini. A token is single-use and should be discarded on failed setup or disconnect; request a new one subject to limits.

The Google auth-token request uses `bidiGenerateContentSetup` (model, AUDIO generationConfig, server instructions, transcription settings), `uses: 1`, and the short expiry values. Google API errors and exceptions are redacted. The token is not a Google API key and does not grant access to other routes.

## Safety, privacy and implementation notes

- The system prompt labels caller context as unverified, asks follow-up questions when unsure, avoids claiming unseen sensor/weather/image data, avoids definitive pesticide doses/diagnoses, and explicitly disallows pump/hardware tools or control. It requests simple Hindi when `language` is `hi`.
- No face identification is allowed. This is an audio/video agricultural assistant, not an identity-recognition service.
- The live client must require foreground, explicit user start/stop and camera opt-in; do not stream in background or silently record. For the Live API, send user camera frames no faster than one JPEG per second and bound their size. Show clear microphone/camera state, handle permission/connection errors, and stop streams on app lifecycle/background or user stop.
- The app must append the token only on the WSS connection and must not expose it in logs, crash reports, clipboard, or app storage. Do not display “connected” until the server sends `setupComplete`; handle interruption, transcript, disconnect and token expiry states.
- The API response only allocates credentials. It does not claim that a camera or microphone is active, that Google accepted setup, or that a conversation is connected. No pump control or agricultural outcome is represented as verified.
- Manual smoke-testing uses Google service calls and consumes quota; unit tests below mock all provider calls and never use a real API key. Test on a real device for permissions, audio routing, interruption, camera framing, lifecycle cleanup and network failure before release.
