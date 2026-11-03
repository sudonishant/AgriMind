import logging
from unittest.mock import Mock

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

import captcha_security as captcha


TEST_CONFIG = captcha.TurnstileConfig(
    mode="test",
    site_key="1x00000000000000000000AA",
    secret_key="1x0000000000000000000000000000000AA",
)
PROD_CONFIG = captcha.TurnstileConfig(
    mode="production",
    site_key="real-public-site-key",
    secret_key="real-private-secret",
    expected_hostname="farm.example.org",
    expected_action="enroll",
)


def siteverify_response(payload, status=200):
    response = Mock()
    response.status_code = status
    response.json.return_value = payload
    return response


def test_verified_claims_are_checked_and_siteverify_is_secure(monkeypatch, caplog):
    post = Mock(return_value=siteverify_response({
        "success": True, "hostname": "FARM.EXAMPLE.ORG", "action": "enroll"
    }))
    monkeypatch.setattr(captcha.requests, "post", post)
    with caplog.at_level(logging.CRITICAL):
        result = captcha.verify_turnstile("opaque-client-token", config=TEST_CONFIG)
    assert result == captcha.VerificationResult(True, "verified")
    args, kwargs = post.call_args
    assert args == (captcha.SITEVERIFY_URL,)
    assert kwargs["json"] == {"secret": TEST_CONFIG.secret_key, "response": "opaque-client-token"}
    assert kwargs["verify"] is True
    assert kwargs["allow_redirects"] is False
    assert kwargs["timeout"] == captcha.SITEVERIFY_TIMEOUT
    assert "TEST MODE ACTIVE" in caplog.text
    assert "opaque-client-token" not in caplog.text


def test_production_rejects_known_test_secret_and_requires_pins(monkeypatch):
    post = Mock()
    monkeypatch.setattr(captcha.requests, "post", post)
    bad = captcha.TurnstileConfig(
        mode="production", site_key="real-sitekey",
        secret_key=next(iter(captcha.TEST_SECRET_KEYS)),
        expected_hostname="farm.example.org", expected_action="enroll",
    )
    assert captcha.verify_turnstile("token", config=bad).code == "configuration_error"
    assert captcha.verify_turnstile(
        "token", config=captcha.TurnstileConfig(
            mode="production", site_key="real-sitekey", secret_key="real-secret"
        )
    ).code == "configuration_error"
    assert post.call_count == 0


@pytest.mark.parametrize("payload,expected", [
    ({"success": False, "error-codes": ["invalid-input-response"]}, "rejected"),
    ({"success": False, "error-codes": ["timeout-or-duplicate"]}, "expired_or_duplicate"),
    ({"success": True, "hostname": "other.example.org", "action": "enroll"}, "rejected"),
    ({"success": True, "hostname": "farm.example.org", "action": "other"}, "rejected"),
])
def test_provider_result_and_claim_mismatch_are_safe(monkeypatch, payload, expected):
    monkeypatch.setattr(captcha.requests, "post", Mock(return_value=siteverify_response(payload)))
    assert captcha.verify_turnstile("opaque", config=PROD_CONFIG).code == expected


def test_transport_and_provider_errors_fail_closed(monkeypatch):
    monkeypatch.setattr(captcha.requests, "post", Mock(side_effect=captcha.requests.Timeout()))
    assert captcha.verify_turnstile("opaque", config=PROD_CONFIG).code == "unavailable"
    monkeypatch.setattr(captcha.requests, "post", Mock(return_value=siteverify_response({}, status=302)))
    assert captcha.verify_turnstile("opaque", config=PROD_CONFIG).code == "unavailable"
    malformed = siteverify_response({})
    malformed.json.side_effect = ValueError("bad JSON")
    monkeypatch.setattr(captcha.requests, "post", Mock(return_value=malformed))
    assert captcha.verify_turnstile("opaque", config=PROD_CONFIG).code == "unavailable"


def test_disabled_unknown_and_invalid_tokens_do_not_call_provider(monkeypatch):
    post = Mock()
    monkeypatch.setattr(captcha.requests, "post", post)
    assert captcha.verify_turnstile("token", config=captcha.TurnstileConfig("disabled")).code == "disabled"
    assert captcha.verify_turnstile("token", config=captcha.TurnstileConfig("bogus")).code == "configuration_error"
    assert captcha.verify_turnstile("x" * 2049, config=TEST_CONFIG).code == "rejected"
    assert post.call_count == 0


def test_probe_returns_only_generic_result_and_never_echoes_token(monkeypatch):
    app = FastAPI()
    app.include_router(captcha.router)
    monkeypatch.setattr(captcha, "verify_turnstile", lambda token: captcha.VerificationResult(False, "rejected"))
    client = TestClient(app)
    token = "opaque-never-echo-this"
    response = client.post("/api/captcha/verify", json={"token": token})
    assert response.status_code == 200
    assert response.json() == {"valid": False, "code": "rejected"}
    assert token not in response.text
    assert client.post("/api/captcha/verify", json={"token": token, "secret": "bad"}).json() == {
        "valid": False, "code": "invalid_request"
    }
    assert token not in client.post("/api/captcha/verify", json={"token": "x" * 3000}).text
