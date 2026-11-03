# AgriMind CAPTCHA / Cloudflare Turnstile setup

## Current status

This is **prepared integration code**, not a deployed or globally enforced CAPTCHA. No Cloudflare keys or public production hostname were provided, so production validation is not activated. Existing endpoints continue to work as before and do not suddenly require a token. The optional `/api/captcha/verify` route is a diagnostic verifier only; verifying a token there does **not** protect a later form submission. A future sensitive form handler must call the reusable `verify_turnstile(token)` function on the same submission and proceed only when its result has `valid=True`.

Cloudflare states that server-side Siteverify validation is mandatory: browser widgets alone do not protect a form. Tokens expire after 300 seconds and are single-use. See the official [server-side validation documentation](https://developers.cloudflare.com/turnstile/get-started/server-side-validation/) and [testing guide](https://developers.cloudflare.com/turnstile/troubleshooting/testing/).

## Modes and environment variables

Configuration is loaded from these environment variables when verification is performed:

| Variable | Purpose |
| --- | --- |
| `TURNSTILE_MODE` | Explicit mode: `disabled` (default), `test`, or `production`. Unknown values fail closed. |
| `TURNSTILE_SITE_KEY` | Public widget sitekey. It is not a secret. |
| `TURNSTILE_SECRET_KEY` | **Server-only** Siteverify secret. Never expose it to Android, WebView, JavaScript, source control, or API responses. |
| `TURNSTILE_EXPECTED_HOSTNAME` | Production hostname configured for the actual challenge page (e.g. `farm.example.org`, no scheme/path/trailing dot). |
| `TURNSTILE_EXPECTED_ACTION` | Production action label configured identically by the widget and server (e.g. `enroll`). |

### Disabled (default)

`TURNSTILE_MODE=disabled` makes CAPTCHA verification return `disabled` without contacting Cloudflare. This preserves existing route behavior while production setup is pending. Do not represent this mode as CAPTCHA protection.

### Local/test only

Cloudflare's official dummy test sitekeys and secret keys are accepted only when `TURNSTILE_MODE=test`. The code emits a critical log warning each time this mode is used, and it cannot use arbitrary keys in this mode.

Official test sitekeys:

- `1x00000000000000000000AA` — visible, always passes
- `2x00000000000000000000AB` — visible, always fails
- `1x00000000000000000000BB` — invisible, always passes
- `2x00000000000000000000BB` — invisible, always fails
- `3x00000000000000000000FF` — interactive challenge

Official test secret keys:

- `1x0000000000000000000000000000000AA` — passes validation
- `2x0000000000000000000000000000000AA` — fails validation
- `3x0000000000000000000000000000000AA` — duplicate/spent-token failure

Test secret keys must never be used in production; test sitekeys/secret keys provide no real bot protection. See Cloudflare's [testing guide](https://developers.cloudflare.com/turnstile/troubleshooting/testing/) for behavior and test pairings.

### Production (not activated)

Before enabling production mode, create a real Turnstile widget in Cloudflare, configure only the intended public hostname, and provision the matching public sitekey and secret via the deployment's secret manager (never commit them). Set:

```dotenv
TURNSTILE_MODE=production
TURNSTILE_SITE_KEY=<real-public-sitekey>
TURNSTILE_SECRET_KEY=<real-server-only-secret>
TURNSTILE_EXPECTED_HOSTNAME=<real-widget-hostname>
TURNSTILE_EXPECTED_ACTION=enroll
```

Production mode refuses known Cloudflare test keys and refuses to run without a configured expected hostname and action. The verifier posts to Cloudflare's fixed HTTPS Siteverify URL with certificate verification enabled, redirects disabled, and bounded connect/read timeouts. It fails closed on transport/provider errors; verifies `success`, exact action and expected hostname; and gives only generic results for invalid tokens, expired/duplicate tokens, and provider unavailability. It does not log tokens or secrets, or echo a token/provider response.

## WebView / native Android

A sitekey is public; a secret key is server-side only. For native Android, render the official Cloudflare Turnstile widget in a WebView or an official web challenge hosted on the **actual registered domain**. Do not invent a native challenge or treat a local dummy key as protection. A challenge served on `localhost`, an app-local origin, or an unregistered domain will not satisfy a production hostname pin. Test keys work on local/dev hosts only for integration testing.

## Router integration and authorization

The router is deliberately not included in `main.py` by this change. When integrating, keep AgriMind's existing API-key authentication on the probe, for example alongside the existing `require_api_key` dependency:

```python
import captcha_security

app.include_router(
    captcha_security.router,
    dependencies=[Depends(require_api_key)],
)
```

The probe accepts only `{ "token": "..." }`, rejects extra fields, and responds with only `{ "valid": bool, "code": "..." }`. Its `/verify` success means only that this token passed Siteverify at this moment. It is **not** a site-wide gate, enrollment workflow, authorization decision, or protection for other API routes. To protect a real form, place verification inside that exact form handler before performing its side effect; decide separately whether that flow should be public or retain owner API-key auth. Do not send tokens in URLs or logs.

## Tests

The mocked tests in `tests/test_captcha_security.py` exercise server-side validation, configuration rejection, provider failure, hostname/action pins, test-mode warning, and token non-echo without making live requests:

```bash
pytest -q tests/test_captcha_security.py
```
