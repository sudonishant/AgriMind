import importlib.util
from pathlib import Path
from unittest.mock import Mock, patch

import pytest


SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "check_https.py"
spec = importlib.util.spec_from_file_location("check_https", SCRIPT)
check_https = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check_https)


def test_normalize_only_https_origin_urls():
    assert check_https.normalize_base_url(" https://api.example.test ") == "https://api.example.test/"
    assert check_https.normalize_base_url("https://api.example.test:8443/") == "https://api.example.test:8443/"
    for url in (
        "http://api.example.test",
        "api.example.test",
        "https://user:password@api.example.test",
        "https://api.example.test/private",
        "https://api.example.test/?token=not-allowed",
        "https://api.example.test/#fragment",
        "https://api.example.test:bad",
    ):
        with pytest.raises(check_https.SmokeCheckError):
            check_https.normalize_base_url(url)


def test_validate_existing_public_root_health_shape():
    payload = {
        "service": "AgriMind API",
        "version": "2.0.0",
        "status": "online",
        "mode": "simulation",
        "simulated": True,
        "hardware_actuation_available": False,
    }
    assert check_https.validate_health(200, "application/json", __import__("json").dumps(payload).encode()) == payload
    for status, content_type, body in (
        (503, "application/json", b"{}"),
        (200, "text/plain", b"online"),
        (200, "application/json", b"not json"),
        (200, "application/json", b'{"service":"different"}'),
    ):
        with pytest.raises(check_https.SmokeCheckError):
            check_https.validate_health(status, content_type, body)


def test_check_makes_one_unauthenticated_get_to_root():
    payload = b'{"service":"AgriMind API","version":"2.0.0","status":"online","mode":"simulation","simulated":true}'
    response = Mock()
    response.status = 200
    response.headers = {"Content-Type": "application/json"}
    response.read.return_value = payload
    response.__enter__ = Mock(return_value=response)
    response.__exit__ = Mock(return_value=False)
    opener = Mock()
    opener.open.return_value = response
    with patch.object(check_https, "build_opener", return_value=opener):
        result = check_https.check_https_url("https://api.example.test")
    assert result["status"] == "online"
    request = opener.open.call_args.args[0]
    assert request.full_url == "https://api.example.test/"
    assert request.get_method() == "GET"
    assert request.get_header("X-api-key") is None
    assert not hasattr(request, "data") or request.data is None
    assert opener.open.call_args.kwargs["timeout"] == 10.0


@pytest.mark.parametrize("timeout", [0, -1, float("nan"), float("inf")])
def test_invalid_timeout_is_rejected_before_network(timeout):
    with pytest.raises(check_https.SmokeCheckError, match="timeout must be greater than zero"):
        check_https.check_https_url("https://api.example.test", timeout=timeout)


def test_redirects_and_transport_errors_are_safe_failures():
    from urllib.error import HTTPError, URLError

    redirecting_opener = Mock()
    redirecting_opener.open.side_effect = HTTPError("https://api.example.test/", 302, "Found", {}, None)
    with patch.object(check_https, "build_opener", return_value=redirecting_opener):
        with pytest.raises(check_https.SmokeCheckError, match="redirects are not followed"):
            check_https.check_https_url("https://api.example.test")
    failing_opener = Mock()
    failing_opener.open.side_effect = URLError("secret-ish detail")
    with patch.object(check_https, "build_opener", return_value=failing_opener):
        with pytest.raises(check_https.SmokeCheckError, match="HTTPS request failed") as error:
            check_https.check_https_url("https://api.example.test")
    assert "secret-ish" not in str(error.value)
