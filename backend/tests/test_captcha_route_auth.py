"""The optional CAPTCHA diagnostic never bypasses installation authentication."""
from fastapi.testclient import TestClient
import main


def test_captcha_diagnostic_requires_owner_auth(monkeypatch):
    monkeypatch.setenv("AGRIMIND_API_TOKEN", "test-owner-key")
    monkeypatch.setenv("TURNSTILE_MODE", "disabled")
    with TestClient(main.app) as client:
        assert client.post("/api/captcha/verify", json={"token": "not-a-provider-token"}).status_code == 401
        response = client.post("/api/captcha/verify", headers={"X-API-Key": "test-owner-key"}, json={"token": "not-a-provider-token"})
        assert response.status_code == 503
        assert response.json() == {"valid": False, "code": "disabled"}


def test_captcha_rejects_oversized_body_before_provider(monkeypatch):
    monkeypatch.setenv("AGRIMIND_API_TOKEN", "test-owner-key")
    with TestClient(main.app) as client:
        response = client.post("/api/captcha/verify", headers={"X-API-Key": "test-owner-key", "Content-Type": "application/json"}, content=b'{"token":"' + b'x' * 5000 + b'"}')
        assert response.status_code == 422
        assert response.json()["valid"] is False
