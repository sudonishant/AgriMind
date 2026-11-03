"""Fail-closed Cloudflare Turnstile verification primitives for AgriMind.

This router is intentionally standalone: include it explicitly and protect it with
AgriMind's existing API-key dependency. It does not gate any existing app route.
"""
from __future__ import annotations

import logging
import os
from dataclasses import dataclass
from typing import Any, Literal

import requests
from fastapi import APIRouter, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, StrictStr, ValidationError, StringConstraints
from typing_extensions import Annotated

logger = logging.getLogger(__name__)
SITEVERIFY_URL = "https://challenges.cloudflare.com/turnstile/v0/siteverify"
SITEVERIFY_TIMEOUT = (2.0, 5.0)  # connect, read; bounded and deliberately no retry

# Cloudflare's documented dummy keys. Never use these for production protection.
TEST_SITE_KEYS = frozenset({
    "1x00000000000000000000AA",  # visible, always passes
    "2x00000000000000000000AB",  # visible, always fails
    "1x00000000000000000000BB",  # invisible, always passes
    "2x00000000000000000000BB",  # invisible, always fails
    "3x00000000000000000000FF",  # interactive challenge
})
TEST_SECRET_KEYS = frozenset({
    "1x0000000000000000000000000000000AA",  # always passes
    "2x0000000000000000000000000000000AA",  # always fails
    "3x0000000000000000000000000000000AA",  # token already spent
})

Mode = Literal["disabled", "test", "production"]


@dataclass(frozen=True)
class TurnstileConfig:
    mode: str
    site_key: str = ""
    secret_key: str = ""
    expected_hostname: str = ""
    expected_action: str = ""

    @classmethod
    def from_env(cls) -> "TurnstileConfig":
        return cls(
            mode=os.getenv("TURNSTILE_MODE", "disabled").strip().lower(),
            site_key=os.getenv("TURNSTILE_SITE_KEY", "").strip(),
            secret_key=os.getenv("TURNSTILE_SECRET_KEY", "").strip(),
            expected_hostname=os.getenv("TURNSTILE_EXPECTED_HOSTNAME", "").strip(),
            expected_action=os.getenv("TURNSTILE_EXPECTED_ACTION", "").strip(),
        )


@dataclass(frozen=True)
class VerificationResult:
    valid: bool
    code: Literal[
        "verified", "rejected", "expired_or_duplicate", "unavailable",
        "disabled", "configuration_error",
    ]


def _configuration_is_valid(config: TurnstileConfig) -> bool:
    if config.mode == "disabled":
        return True
    if config.mode == "test":
        # Test mode must be conspicuous and must use only Cloudflare's documented
        # dummy key pairs. This prevents test-mode typos from becoming fail-open.
        return config.site_key in TEST_SITE_KEYS and config.secret_key in TEST_SECRET_KEYS
    if config.mode == "production":
        return bool(
            config.site_key
            and config.secret_key
            and config.site_key not in TEST_SITE_KEYS
            and config.secret_key not in TEST_SECRET_KEYS
            and config.expected_hostname
            and config.expected_action
            and "." in config.expected_hostname
            and config.expected_hostname == config.expected_hostname.lower()
            and not config.expected_hostname.endswith(".")
        )
    return False


def verify_turnstile(token: str, *, config: TurnstileConfig | None = None) -> VerificationResult:
    """Verify one widget token with Cloudflare; never logs or returns token data."""
    cfg = config if config is not None else TurnstileConfig.from_env()
    if cfg.mode == "disabled":
        return VerificationResult(False, "disabled")
    if not _configuration_is_valid(cfg):
        return VerificationResult(False, "configuration_error")
    if cfg.mode == "test":
        logger.critical(
            "TURNSTILE TEST MODE ACTIVE: dummy keys provide no production CAPTCHA protection"
        )
    if not isinstance(token, str) or not token or len(token) > 2048:
        return VerificationResult(False, "rejected")

    try:
        response = requests.post(
            SITEVERIFY_URL,
            json={"secret": cfg.secret_key, "response": token},
            timeout=SITEVERIFY_TIMEOUT,
            verify=True,
            allow_redirects=False,
        )
        if response.status_code != 200:
            return VerificationResult(False, "unavailable")
        payload: Any = response.json()
        if not isinstance(payload, dict):
            return VerificationResult(False, "unavailable")
    except (requests.RequestException, ValueError, TypeError):
        return VerificationResult(False, "unavailable")
    except Exception:
        # Fail closed for transport adapters and unexpected JSON decoding errors;
        # the exception message can contain request details, so do not log it.
        return VerificationResult(False, "unavailable")

    if payload.get("success") is not True:
        error_codes = payload.get("error-codes", [])
        if isinstance(error_codes, list) and "timeout-or-duplicate" in error_codes:
            return VerificationResult(False, "expired_or_duplicate")
        return VerificationResult(False, "rejected")

    # Production validation always pins both claims to server-side configuration.
    # Test-mode claims are checked when supplied, supporting deterministic local tests.
    if cfg.mode == "production" or cfg.expected_hostname:
        received_hostname = payload.get("hostname")
        if not isinstance(received_hostname, str) or received_hostname.lower() != cfg.expected_hostname.lower():
            return VerificationResult(False, "rejected")
    if cfg.mode == "production" or cfg.expected_action:
        received_action = payload.get("action")
        if not isinstance(received_action, str) or received_action != cfg.expected_action:
            return VerificationResult(False, "rejected")
    return VerificationResult(True, "verified")


class _VerifyRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    token: Annotated[StrictStr, StringConstraints(min_length=1, max_length=2048)]


router = APIRouter(prefix="/api/captcha", tags=["captcha"])


@router.post("/verify")
async def verify_probe(request: Request) -> JSONResponse:
    """Optional diagnostic endpoint; inclusion does not enforce CAPTCHA globally."""
    try:
        chunks = []
        size = 0
        async for chunk in request.stream():
            size += len(chunk)
            if size > 4096:
                raise ValueError
            chunks.append(chunk)
        raw = b"".join(chunks)
        parsed = _VerifyRequest.model_validate_json(raw)
    except (ValidationError, ValueError, UnicodeDecodeError):
        return JSONResponse(status_code=422, content={"valid": False, "code": "invalid_request"})

    result = verify_turnstile(parsed.token)
    status = 200 if result.code in {"verified", "rejected", "expired_or_duplicate"} else 503
    return JSONResponse(status_code=status, content={"valid": result.valid, "code": result.code})
