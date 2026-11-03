import os
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest.mock import Mock

import pytest
from fastapi.testclient import TestClient

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))
import gemini_live
import main


@pytest.fixture
def client(monkeypatch):
    monkeypatch.setenv("AGRIMIND_API_TOKEN", "unit-api-key")
    monkeypatch.setenv("GEMINI_API_KEY", "server-only-test-key")
    monkeypatch.setenv("GEMINI_LIVE_ENABLED", "true")
    monkeypatch.setenv("GEMINI_LIVE_MODEL", gemini_live.MODEL)
    with gemini_live._lock:
        gemini_live._attempts.clear()
        gemini_live._last_request.clear()
        gemini_live._active = 0
    with TestClient(main.app) as test_client:
        yield test_client


def auth():
    return {"X-API-Key": "unit-api-key"}


def body(**changes):
    value = {"language": "hi", "context": "Wheat field; farmer says leaves look yellow.", "consent": True}
    value.update(changes)
    return value


def fake_response(token="auth_tokens/temporary-session-token", expires_at=None, status=200):
    response = Mock()
    response.status_code = status
    response.json.return_value = {"name": token, **({"expireTime": expires_at} if expires_at else {})}
    return response


def test_auth_strict_request_and_consent_without_email_verification(client, monkeypatch):
    route = "/api/gemini/live/session"
    assert client.post(route, json=body()).status_code == 401
    headers = auth()
    denied = client.post(route, headers=headers, json=body(consent=False))
    assert denied.status_code == 400 and denied.json()["detail"]["code"] == "CONSENT_REQUIRED"
    assert client.post(route, headers=headers, json=body(email="not-an-email")).status_code == 422
    assert client.post(route, headers=headers, json=body(unknown=True)).status_code == 422
    assert client.post(route, headers=headers, json=body(context="x" * 3001)).status_code == 422
    assert client.post(route, headers=headers, json=body(language="fr")).status_code == 422


def test_missing_key_and_nonallowlisted_paid_model_fail_without_provider_call(client, monkeypatch):
    called = []
    monkeypatch.setattr(gemini_live.requests, "post", lambda *a, **k: called.append(1))
    monkeypatch.delenv("GEMINI_API_KEY")
    response = client.post("/api/gemini/live/session", headers=auth(), json=body())
    assert response.status_code == 503 and response.json()["detail"]["code"] == "GEMINI_NOT_CONFIGURED"
    monkeypatch.setenv("GEMINI_API_KEY", "server-only-test-key")
    monkeypatch.setenv("GEMINI_LIVE_MODEL", "gemini-3.1-pro-preview")
    response = client.post("/api/gemini/live/session", headers=auth(), json=body())
    assert response.status_code == 503 and response.json()["detail"]["code"] == "GEMINI_MODEL_NOT_ALLOWED"
    assert called == []


def test_token_request_shape_setup_cache_control_and_no_api_key_leak(client, monkeypatch):
    response_obj = fake_response()
    calls = []

    def post(*args, **kwargs):
        calls.append((args, kwargs))
        return response_obj

    monkeypatch.setattr(gemini_live.requests, "post", post)
    response = client.post("/api/gemini/live/session", headers=auth(), json=body())
    assert response.status_code == 200
    assert response.headers["cache-control"] == "no-store"
    result = response.json()
    assert set(result) == {"token", "model", "websocket_url", "expires_at", "new_session_expires_at", "max_session_seconds", "setup"}
    assert result["model"] == gemini_live.MODEL
    assert result["token"] == "auth_tokens/temporary-session-token"
    assert "?" not in result["websocket_url"] and result["websocket_url"].startswith("wss://")
    assert result["max_session_seconds"] == 300
    setup = result["setup"]
    assert setup["model"] == "models/" + gemini_live.MODEL
    assert setup["generationConfig"]["responseModalities"] == ["AUDIO"]
    assert setup["inputAudioTranscription"] == {} and setup["outputAudioTranscription"] == {}
    prompt = setup["systemInstruction"]["parts"][0]["text"]
    assert "<user_context>" in prompt and "Wheat field" in prompt
    assert "simple Hindi" in prompt and "never claim to control a pump" in prompt
    args, kwargs = calls[0]
    assert args[0] == gemini_live.TOKEN_URL
    assert kwargs["headers"]["x-goog-api-key"] == "server-only-test-key"
    assert kwargs["timeout"] == (3, 12) and kwargs["allow_redirects"] is False
    assert kwargs["json"]["uses"] == 1
    constraints = kwargs["json"]["bidiGenerateContentSetup"]
    assert constraints["model"] == "models/" + gemini_live.MODEL
    assert constraints["generationConfig"]["responseModalities"] == ["AUDIO"]
    assert constraints == setup
    assert "server-only-test-key" not in response.text
    assert "server-only-test-key" not in result["websocket_url"]
    expiry = datetime.fromisoformat(result["expires_at"].replace("Z", "+00:00"))
    session_expiry = datetime.fromisoformat(result["new_session_expires_at"].replace("Z", "+00:00"))
    assert expiry <= session_expiry + timedelta(minutes=4) + timedelta(seconds=5)
    assert session_expiry <= datetime.now(timezone.utc) + timedelta(minutes=1, seconds=5)


def test_provider_errors_redacted_and_expiry_capped(client, monkeypatch):
    monkeypatch.setattr(gemini_live.requests, "post", lambda *a, **k: fake_response(status=403))
    failed = client.post("/api/gemini/live/session", headers=auth(), json=body())
    assert failed.status_code == 503
    assert "server-only-test-key" not in failed.text
    assert "quota" in failed.text.lower()

    monkeypatch.setattr(gemini_live.requests, "post", lambda *a, **k: fake_response(token="auth_tokens/tok", expires_at="2099-01-01T00:00:00Z"))
    with gemini_live._lock:
        gemini_live._last_request.clear()
    success = client.post("/api/gemini/live/session", headers=auth(), json=body())
    assert success.status_code == 200
    expiry = datetime.fromisoformat(success.json()["expires_at"].replace("Z", "+00:00"))
    assert expiry <= datetime.now(timezone.utc) + timedelta(minutes=5, seconds=2)


def test_rate_limit_applies_per_owner_and_disabled_route_fails_closed(client, monkeypatch):
    monkeypatch.setattr(gemini_live.requests, "post", lambda *a, **k: fake_response())
    route = "/api/gemini/live/session"
    assert client.post(route, headers=auth(), json=body()).status_code == 200
    limited = client.post(route, headers=auth(), json=body())
    assert limited.status_code == 429
    monkeypatch.setenv("GEMINI_LIVE_ENABLED", "false")
    disabled = client.post(route, headers=auth(), json=body())
    assert disabled.status_code == 503
    assert disabled.json()["detail"]["code"] == "GEMINI_LIVE_DISABLED"
