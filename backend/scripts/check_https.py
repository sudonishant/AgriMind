#!/usr/bin/env python3
"""Read-only HTTPS smoke check for an AgriMind API deployment.

Only GETs the public root endpoint (the existing unauthenticated health shape).
Never sends API/provider credentials and never calls actuator or provider routes.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit, urlunsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener


class SmokeCheckError(Exception):
    """Expected, safe-to-display deployment check failure."""


class _NoRedirect(HTTPRedirectHandler):
    """Do not follow redirects, including HTTPS-to-HTTP downgrade redirects."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def normalize_base_url(value: str) -> str:
    """Validate an HTTPS origin/root URL and normalize it to a trailing slash."""
    try:
        parsed = urlsplit(value.strip())
        # Accessing .port validates malformed/out-of-range port strings.
        _ = parsed.port
    except (ValueError, AttributeError):
        raise SmokeCheckError("invalid URL") from None
    if (parsed.scheme.lower() != "https" or not parsed.hostname
            or parsed.username is not None or parsed.password is not None
            or parsed.query or parsed.fragment or parsed.path not in ("", "/")):
        raise SmokeCheckError("provide an HTTPS origin only (for example https://api.example.com)")
    return urlunsplit(("https", parsed.netloc, "/", "", ""))


def validate_health(status: int, content_type: str, body: bytes) -> dict:
    """Check HTTP status and the backend's existing, unauthenticated root shape."""
    if status != 200:
        raise SmokeCheckError(f"root endpoint returned HTTP {status}, expected 200")
    if "application/json" not in content_type.lower():
        raise SmokeCheckError("root endpoint did not return JSON")
    try:
        payload = json.loads(body)
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise SmokeCheckError("root endpoint returned invalid JSON") from None
    if (not isinstance(payload, dict)
            or payload.get("service") != "AgriMind API"
            or payload.get("status") != "online"
            or not isinstance(payload.get("version"), str)
            or payload.get("mode") not in ("simulation", "hardware")
            or not isinstance(payload.get("simulated"), bool)):
        raise SmokeCheckError("response JSON does not match the AgriMind root health shape")
    return payload


def check_https_url(value: str, timeout: float = 10.0) -> dict:
    """Make one certificate-verified, redirect-disabled GET to the root endpoint."""
    base_url = normalize_base_url(value)
    if not math.isfinite(timeout) or timeout <= 0:
        raise SmokeCheckError("timeout must be greater than zero")
    request = Request(base_url, headers={"Accept": "application/json", "User-Agent": "AgriMind-HTTPS-SmokeCheck/1.0"}, method="GET")
    opener = build_opener(_NoRedirect)
    try:
        with opener.open(request, timeout=timeout) as response:
            return validate_health(response.status, response.headers.get("Content-Type", ""), response.read(64 * 1024 + 1))
    except HTTPError as exc:
        # Do not print exception text: it may contain a URL or response detail.
        raise SmokeCheckError(f"root endpoint returned HTTP {exc.code}; redirects are not followed") from None
    except (URLError, TimeoutError, OSError):
        # Keep output free of request URLs, response bodies, and any incidental secrets.
        raise SmokeCheckError("HTTPS request failed (DNS, TLS certificate, connectivity, or timeout)") from None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Read-only HTTPS health check; no credentials or actuator routes are used.")
    parser.add_argument("url", help="Public HTTPS origin, e.g. https://api.example.com")
    parser.add_argument("--timeout", type=float, default=10.0, help="request timeout in seconds (default: 10)")
    args = parser.parse_args(argv)
    try:
        payload = check_https_url(args.url, args.timeout)
    except SmokeCheckError as exc:
        print(f"HTTPS smoke check FAILED: {exc}", file=sys.stderr)
        return 1
    print("HTTPS smoke check PASSED: AgriMind API root is online "
          f"(version={payload['version']}, mode={payload['mode']}, simulated={str(payload['simulated']).lower()}).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
