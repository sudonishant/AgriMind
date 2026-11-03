import base64

import pytest
import requests

from gemini_provider import (
    GEMINI_ENDPOINT,
    MAX_IMAGE_BYTES,
    GeminiProvider,
    GeminiProviderError,
)


class FakeResponse:
    def __init__(self, status_code=200, payload=None, error=None):
        self.status_code = status_code
        self.payload = payload
        self.error = error

    def json(self):
        if self.error:
            raise self.error
        return self.payload


class FakeHTTP:
    def __init__(self, response=None, exception=None):
        self.response = response or FakeResponse(payload={
            "candidates": [{"content": {"parts": [{"text": "ok"}]}}]
        })
        self.exception = exception
        self.calls = []

    def post(self, url, **kwargs):
        self.calls.append((url, kwargs))
        if self.exception:
            raise self.exception
        return self.response


def error_code(call, code):
    with pytest.raises(GeminiProviderError) as exc:
        call()
    assert exc.value.code == code


def test_configured_requires_key_and_allowlisted_model():
    assert not GeminiProvider(api_key="", model="gemini-3.1-flash-lite").configured
    assert not GeminiProvider(api_key="key", model="gemini-3.1-pro").configured
    assert GeminiProvider(api_key="key", model="gemini-3.1-flash-lite").configured


def test_text_request_wire_format_has_key_only_in_header():
    http = FakeHTTP()
    result = GeminiProvider(api_key="secret-test-key", session=http).generate(
        "Give concise advice", max_output_tokens=200
    )
    assert result == "ok"
    url, kwargs = http.calls[0]
    assert url == GEMINI_ENDPOINT
    assert "secret-test-key" not in url
    assert kwargs["headers"]["x-goog-api-key"] == "secret-test-key"
    assert "secret-test-key" not in str(kwargs["json"])
    assert kwargs["timeout"] == (5, 30)
    assert kwargs["allow_redirects"] is False
    assert kwargs["json"] == {
        "contents": [{"role": "user", "parts": [{"text": "Give concise advice"}]}],
        "generationConfig": {"maxOutputTokens": 200, "temperature": 0.2},
    }


def test_json_output_and_max_tokens_are_bounded():
    http = FakeHTTP()
    GeminiProvider(api_key="k", session=http).generate("Return JSON", json_output=True, max_output_tokens=99999)
    config = http.calls[0][1]["json"]["generationConfig"]
    assert config["responseMimeType"] == "application/json"
    assert config["maxOutputTokens"] == 8192


def test_jpeg_and_png_are_base64_encoded_with_declared_mime_type():
    for mime, image in (("image/jpeg", b"\xff\xd8\xffsample"), ("image/png", b"\x89PNG\r\n\x1a\nsample")):
        http = FakeHTTP()
        GeminiProvider(api_key="k", session=http).generate("Inspect", jpeg=image, mime_type=mime)
        inline = http.calls[0][1]["json"]["contents"][0]["parts"][1]["inlineData"]
        assert inline == {"mimeType": mime, "data": base64.b64encode(image).decode("ascii")}


def test_image_validation_rejects_non_image_and_oversize():
    provider = GeminiProvider(api_key="k", session=FakeHTTP())
    error_code(lambda: provider.generate("inspect", jpeg=b"not jpeg"), "invalid_image")
    error_code(lambda: provider.generate("inspect", jpeg=b"\xff\xd8\xff", mime_type="image/gif"), "unsupported_image_type")
    error_code(lambda: provider.generate("inspect", jpeg=b"\xff\xd8\xff" + b"x" * MAX_IMAGE_BYTES), "invalid_image")


def test_unsupported_paid_model_fails_without_http_call():
    http = FakeHTTP()
    provider = GeminiProvider(api_key="k", model="gemini-3.1-pro", session=http)
    assert not provider.configured
    error_code(lambda: provider.generate("hello"), "unsupported_model")
    assert http.calls == []


def test_403_and_429_are_generic_rejections_without_body_leak():
    for status in (403, 429):
        http = FakeHTTP(FakeResponse(status, {"error": {"message": "secret-test-key private detail"}}))
        with pytest.raises(GeminiProviderError) as exc:
            GeminiProvider(api_key="secret-test-key", session=http).generate("hi")
        assert exc.value.code == "provider_rejected"
        assert "secret-test-key" not in str(exc.value)
        assert "private detail" not in str(exc.value)


def test_safety_block_promptfeedback_and_candidate_finish_reason():
    blocked_payloads = (
        {"promptFeedback": {"blockReason": "SAFETY"}, "candidates": []},
        {"candidates": [{"finishReason": "SAFETY", "content": {"parts": []}}]},
    )
    for payload in blocked_payloads:
        http = FakeHTTP(FakeResponse(payload=payload))
        error_code(lambda: GeminiProvider(api_key="k", session=http).generate("hi"), "safety_blocked")


def test_malformed_and_textless_responses_are_not_invented():
    for payload, code in ((None, "invalid_response"), ({"candidates": []}, "invalid_response"),
                          ({"candidates": [{"content": {"parts": [{"inlineData": {}}]}}]}, "empty_response")):
        http = FakeHTTP(FakeResponse(payload=payload))
        error_code(lambda: GeminiProvider(api_key="k", session=http).generate("hi"), code)


def test_thought_part_is_not_returned_as_answer():
    http = FakeHTTP(FakeResponse(payload={"candidates": [{"content": {"parts": [
        {"text": "private reasoning", "thought": True}, {"text": "User-facing answer"}
    ]}}]}))
    assert GeminiProvider(api_key="k", session=http).generate("hi") == "User-facing answer"


def test_transport_exception_is_redacted_and_no_retry():
    http = FakeHTTP(exception=requests.ConnectionError("secret-test-key detail"))
    with pytest.raises(GeminiProviderError) as exc:
        GeminiProvider(api_key="secret-test-key", session=http).generate("hi")
    assert exc.value.code == "provider_unavailable"
    assert "secret-test-key" not in str(exc.value)
    assert len(http.calls) == 1
