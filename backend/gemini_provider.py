"""Minimal, fail-closed REST adapter for the free-tier Gemini text/vision model.

The caller owns rate limiting and provider selection. This module never retries,
falls back to another provider, logs credentials, or fabricates an answer.
"""
from __future__ import annotations

import base64
import os
from typing import Any

import requests

GEMINI_MODEL = "gemini-3.1-flash-lite"
ALLOWED_MODELS = frozenset({GEMINI_MODEL})
GEMINI_ENDPOINT = (
    "https://generativelanguage.googleapis.com/v1beta/models/"
    f"{GEMINI_MODEL}:generateContent"
)
MAX_IMAGE_BYTES = 5 * 1024 * 1024
MAX_OUTPUT_TOKENS = 8192


class GeminiProviderError(RuntimeError):
    """Safe, generic provider failure; ``code`` is suitable for caller mapping."""

    def __init__(self, code: str):
        self.code = code
        super().__init__(code)


class GeminiProvider:
    """Call Gemini 3.1 Flash-Lite via the official generateContent REST API."""

    def __init__(
        self,
        api_key: str | None = None,
        model: str | None = None,
        *,
        session: Any = requests,
    ) -> None:
        self._api_key = (os.getenv("GEMINI_API_KEY", "") if api_key is None else api_key).strip()
        self.model = (os.getenv("GEMINI_TEXT_MODEL", GEMINI_MODEL) if model is None else model).strip()
        self._session = session

    @property
    def configured(self) -> bool:
        """True only when a key is present and the model is explicitly allowlisted."""
        return bool(self._api_key and self.model in ALLOWED_MODELS)

    def generate(
        self,
        prompt: str,
        *,
        jpeg: bytes | None = None,
        mime_type: str = "image/jpeg",
        json_output: bool = False,
        max_output_tokens: int = 800,
    ) -> str:
        """Generate a text result, optionally grounded on one JPEG or PNG image.

        ``jpeg`` retains the existing caller-facing parameter name but accepts
        PNG bytes as well when ``mime_type='image/png'``. No HTTP work occurs
        until this method is called.
        """
        if self.model not in ALLOWED_MODELS:
            raise GeminiProviderError("unsupported_model")
        if not self._api_key:
            raise GeminiProviderError("not_configured")
        if not isinstance(prompt, str) or not prompt.strip():
            raise GeminiProviderError("invalid_request")
        if type(json_output) is not bool:
            raise GeminiProviderError("invalid_request")
        if isinstance(max_output_tokens, bool) or not isinstance(max_output_tokens, int):
            raise GeminiProviderError("invalid_request")
        token_limit = max(1, min(max_output_tokens, MAX_OUTPUT_TOKENS))

        parts: list[dict[str, Any]] = [{"text": prompt}]
        if jpeg is not None:
            if mime_type not in {"image/jpeg", "image/png"}:
                raise GeminiProviderError("unsupported_image_type")
            if not isinstance(jpeg, bytes) or not jpeg or len(jpeg) > MAX_IMAGE_BYTES:
                raise GeminiProviderError("invalid_image")
            if mime_type == "image/jpeg" and not jpeg.startswith(b"\xff\xd8\xff"):
                raise GeminiProviderError("invalid_image")
            if mime_type == "image/png" and not jpeg.startswith(b"\x89PNG\r\n\x1a\n"):
                raise GeminiProviderError("invalid_image")
            parts.append({
                "inlineData": {
                    "mimeType": mime_type,
                    "data": base64.b64encode(jpeg).decode("ascii"),
                }
            })
        elif mime_type != "image/jpeg":
            raise GeminiProviderError("invalid_request")

        generation_config: dict[str, Any] = {
            "maxOutputTokens": token_limit,
            "temperature": 0.2,
        }
        if json_output:
            generation_config["responseMimeType"] = "application/json"
        payload = {
            "contents": [{"role": "user", "parts": parts}],
            "generationConfig": generation_config,
        }
        try:
            response = self._session.post(
                GEMINI_ENDPOINT,
                headers={"x-goog-api-key": self._api_key, "Content-Type": "application/json"},
                json=payload,
                timeout=(5, 30),
                allow_redirects=False,
            )
        except requests.RequestException:
            raise GeminiProviderError("provider_unavailable") from None
        except Exception:
            # Do not leak arbitrary transport exceptions (which could embed headers).
            raise GeminiProviderError("provider_unavailable") from None

        status = getattr(response, "status_code", None)
        if status in (403, 429):
            raise GeminiProviderError("provider_rejected")
        if not isinstance(status, int) or status < 200 or status >= 300:
            raise GeminiProviderError("provider_error")
        try:
            data = response.json()
        except Exception:
            raise GeminiProviderError("invalid_response") from None
        if not isinstance(data, dict):
            raise GeminiProviderError("invalid_response")

        prompt_feedback = data.get("promptFeedback")
        if isinstance(prompt_feedback, dict) and prompt_feedback.get("blockReason"):
            raise GeminiProviderError("safety_blocked")
        candidates = data.get("candidates")
        if not isinstance(candidates, list) or not candidates or not isinstance(candidates[0], dict):
            raise GeminiProviderError("invalid_response")
        candidate = candidates[0]
        finish_reason = candidate.get("finishReason")
        if finish_reason in {"SAFETY", "BLOCKLIST", "PROHIBITED_CONTENT", "IMAGE_SAFETY"}:
            raise GeminiProviderError("safety_blocked")
        content = candidate.get("content")
        response_parts = content.get("parts") if isinstance(content, dict) else None
        if not isinstance(response_parts, list):
            raise GeminiProviderError("invalid_response")
        texts = [
            part["text"]
            for part in response_parts
            if isinstance(part, dict)
            and part.get("thought") is not True
            and isinstance(part.get("text"), str)
            and part["text"].strip()
        ]
        answer = "".join(texts).strip()
        if not answer:
            raise GeminiProviderError("safety_blocked" if finish_reason else "empty_response")
        return answer
