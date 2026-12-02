"""OpenRouter multi-key rotation & fast free model engine for AgriMind AI.

Never hardcodes API secrets in source files. Keys are loaded strictly from:
1. Environment variables: OPENROUTER_API_KEYS (comma/newline separated) or OPENROUTER_API_KEY
2. Optional runtime-saved secret file (mode 0600, git-ignored) configured via UI/API
"""
from __future__ import annotations

import base64
import json
import logging
import os
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

OPENROUTER_CHAT_URL = "https://openrouter.ai/api/v1/chat/completions"

DEFAULT_TEXT_MODELS: list[str] = [
    "nvidia/nemotron-3.5-lightning:free",
    "baidu/ernie-5.5-flash-preview:free",
    "google/gemma-4-26b-a4b-it:free",
    "openrouter/free",
]

DEFAULT_VISION_MODELS: list[str] = [
    "google/gemma-4-26b-a4b-it:free",
    "nvidia/nemotron-3.5-super-vl:free",
    "google/gemma-4-31b-it:free",
    "openrouter/free",
]

DEFAULT_SECRETS_FILE = Path(
    "/home/neeshant/Desktop/project/wifi switch/laptop_hub/data/ai_secrets.json"
)


def _split_keys(raw: str) -> list[str]:
    out: list[str] = []
    for part in raw.replace("\n", ",").replace(";", ",").split(","):
        cleaned = part.strip()
        if cleaned and cleaned not in out:
            out.append(cleaned)
    return out


def _mask_key(key: str) -> str:
    k = key.strip()
    if len(k) <= 10:
        return "***"
    return f"{k[:9]}...{k[-4:]}"


class OpenRouterPool:
    """Thread-safe multi-key + fast free model failover client."""

    def __init__(self, secrets_file: Path | str | None = None) -> None:
        self.secrets_file = Path(secrets_file or DEFAULT_SECRETS_FILE)
        self._lock = threading.Lock()
        self._runtime_keys: list[str] = []
        self._key_index = 0
        self._cooldowns: dict[str, float] = {}
        self.last_used_model: str | None = None
        self.last_error: str | None = None
        self._load_runtime_keys()

    def _load_runtime_keys(self) -> None:
        if not self.secrets_file.is_file():
            return
        try:
            data = json.loads(self.secrets_file.read_text(encoding="utf-8"))
            keys = data.get("openrouter_keys")
            if isinstance(keys, list):
                self._runtime_keys = [str(k).strip() for k in keys if str(k).strip()]
        except Exception:
            pass

    def get_keys(self) -> list[str]:
        """Collect configured OpenRouter keys without duplicating entries."""
        env_multi = _split_keys(os.getenv("OPENROUTER_API_KEYS", ""))
        env_single = _split_keys(os.getenv("OPENROUTER_API_KEY", ""))
        combined: list[str] = []
        with self._lock:
            candidates = env_multi + env_single + list(self._runtime_keys)
        for item in candidates:
            if item and item not in combined:
                combined.append(item)
        return combined

    def save_runtime_keys(self, raw_keys: str | list[str]) -> dict[str, Any]:
        """Persist runtime keys into 0600 file (excluded from source code)."""
        parsed = (
            _split_keys(raw_keys)
            if isinstance(raw_keys, str)
            else _split_keys(",".join(str(x) for x in raw_keys))
        )
        with self._lock:
            self._runtime_keys = parsed
            self.secrets_file.parent.mkdir(parents=True, exist_ok=True)
            self.secrets_file.write_text(
                json.dumps({"openrouter_keys": parsed}, indent=2),
                encoding="utf-8",
            )
            try:
                os.chmod(self.secrets_file, 0o600)
            except OSError:
                pass
        return self.get_public_status()

    def get_public_status(self) -> dict[str, Any]:
        keys = self.get_keys()
        return {
            "configured": bool(keys),
            "key_count": len(keys),
            "key_previews": [_mask_key(k) for k in keys],
            "text_models": list(DEFAULT_TEXT_MODELS),
            "vision_models": list(DEFAULT_VISION_MODELS),
            "last_used_model": self.last_used_model,
            "last_error": self.last_error,
        }

    def _ordered_keys(self) -> list[str]:
        keys = self.get_keys()
        if not keys:
            return []
        now = time.monotonic()
        with self._lock:
            start = self._key_index % len(keys)
            rotated = keys[start:] + keys[:start]
            self._key_index = (start + 1) % len(keys)
        ready = [k for k in rotated if self._cooldowns.get(f"key:{k}", 0.0) <= now]
        cooling = [k for k in rotated if k not in ready]
        return ready + cooling

    def _post_completion(
        self,
        api_key: str,
        model: str,
        messages: list[dict[str, Any]],
        *,
        max_tokens: int = 550,
        temperature: float = 0.3,
        timeout: float = 22.0,
    ) -> tuple[int, str, str]:
        body = json.dumps({
            "model": model,
            "messages": messages,
            "temperature": temperature,
            "max_tokens": max_tokens,
            "stream": False,
        }).encode("utf-8")
        req = urllib.request.Request(
            OPENROUTER_CHAT_URL,
            data=body,
            method="POST",
            headers={
                "Content-Type": "application/json",
                "Accept": "application/json",
                "Authorization": f"Bearer {api_key}",
                "HTTP-Referer": "https://agrimind.local",
                "X-Title": "AgriMind AI Edge Hub",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                raw = resp.read().decode("utf-8", errors="replace")
                return int(resp.status), raw, ""
        except urllib.error.HTTPError as exc:
            err_raw = exc.read().decode("utf-8", errors="replace") if exc.fp else ""
            return int(exc.code), err_raw, f"HTTP {exc.code}"
        except Exception as exc:
            return 0, "", str(exc)

    def _extract_answer(self, raw_json: str) -> str:
        payload = json.loads(raw_json)
        choices = payload.get("choices") or []
        if not choices:
            return ""
        msg = choices[0].get("message") or {}
        content = msg.get("content")
        if isinstance(content, str):
            return content.strip()
        if isinstance(content, list):
            parts = [str(p.get("text", "")) for p in content if isinstance(p, dict)]
            return "\n".join(x for x in parts if x).strip()
        return ""

    def _run_waterfall(
        self,
        models: list[str],
        messages: list[dict[str, Any]],
        *,
        max_tokens: int = 550,
        timeout: float = 20.0,
    ) -> dict[str, Any]:
        keys = self._ordered_keys()
        if not keys:
            return {
                "ok": False,
                "error": "openrouter_key_missing",
                "reply": "",
                "model": None,
            }
        errors: list[str] = []
        now = time.monotonic()
        for model in models:
            if self._cooldowns.get(f"model:{model}", 0.0) > now and model != "openrouter/free":
                continue
            for key in keys:
                status, raw, exc_msg = self._post_completion(
                    key, model, messages, max_tokens=max_tokens, timeout=timeout
                )
                if 200 <= status < 300:
                    try:
                        answer = self._extract_answer(raw)
                        if answer:
                            self.last_used_model = model
                            self.last_error = None
                            return {
                                "ok": True,
                                "reply": answer,
                                "model": model,
                                "key_preview": _mask_key(key),
                            }
                    except Exception as parse_exc:
                        errors.append(f"{model}: parse {parse_exc}")
                        continue
                # Rotate cleanly on rate-limit, quota, auth failure, or upstream error
                if status in (401, 402, 429):
                    self._cooldowns[f"key:{key}"] = time.monotonic() + (90.0 if status == 429 else 300.0)
                elif status in (404, 502, 503):
                    self._cooldowns[f"model:{model}"] = time.monotonic() + 60.0
                    break
                errors.append(f"{_mask_key(key)}/{model}: {exc_msg or status}")
        err_summary = "; ".join(errors[-4:]) or "all_openrouter_models_failed"
        self.last_error = err_summary
        logging.getLogger("agrimind-laptop").warning("OpenRouter failover exhausted: %s", err_summary)
        return {"ok": False, "error": err_summary, "reply": "", "model": None}

    def chat(
        self,
        prompt: str,
        *,
        farm_context: str = "",
        language: str = "hi",
        history: list[dict[str, str]] | None = None,
    ) -> dict[str, Any]:
        lang_hint = (
            "Reply concisely in clear Roman Hinglish / easy Hindi so an Indian farmer understands in 2-4 crisp sentences."
            if language != "en"
            else "Reply concisely in clear, practical English in 2-4 crisp sentences."
        )
        sys_prompt = (
            "You are AgriMind AI (voice & farm companion like Alexa/Hermes). "
            + lang_hint
            + " Never invent sensor values; use provided live farm telemetry when relevant."
        )
        msgs: list[dict[str, Any]] = [{"role": "system", "content": sys_prompt}]
        if farm_context.strip():
            msgs.append({"role": "system", "content": f"Live Farm Telemetry:\n{farm_context.strip()}"})
        for h in (history or [])[-8:]:
            role = "assistant" if h.get("role") == "assistant" else "user"
            content = str(h.get("content", "")).strip()
            if content:
                msgs.append({"role": role, "content": content})
        msgs.append({"role": "user", "content": prompt.strip()})
        return self._run_waterfall(DEFAULT_TEXT_MODELS, msgs, max_tokens=450, timeout=18.0)

    def analyze_image(
        self,
        image_bytes: bytes,
        *,
        prompt: str = "",
        leaf_metrics: dict[str, Any] | None = None,
        detections: list[dict[str, Any]] | None = None,
        language: str = "hi",
    ) -> dict[str, Any]:
        if not image_bytes:
            return {"ok": False, "error": "empty_image"}
        b64 = base64.b64encode(image_bytes).decode("ascii")
        cv_context = []
        if detections:
            cv_context.append(
                "Local YOLOX objects: "
                + ", ".join(f"{d['label']} ({int(d.get('confidence', 0) * 100)}%)" for d in detections[:6])
            )
        if leaf_metrics:
            cv_context.append(
                f"Local Leaf HSV Metrics: leaf_detected={leaf_metrics.get('leaf_detected')}, "
                f"health_score={leaf_metrics.get('health_score')}/100, "
                f"yellow_pct={leaf_metrics.get('chlorosis_yellow_pct')}%, "
                f"brown_lesion_pct={leaf_metrics.get('lesion_brown_pct')}%"
            )
        user_q = prompt.strip() or (
            "Inspect everything in this farm/leaf photo: "
            "1) Identify any plant leaf health, yellowing, spots/fungus/pest disease and simple organic/spray care. "
            "2) Identify any humans, wild/domestic animals, birds, tools, or objects seen. "
            "Keep answer short and helpful in Roman Hinglish + Hindi."
            if language != "en"
            else "Inspect everything in this farm/leaf photo: leaf health/disease, animals/people threats, and visible objects. Keep concise."
        )
        if cv_context:
            user_q += "\n\nLocal OpenCV pre-check:\n" + "\n".join(cv_context)
        msgs = [
            {
                "role": "user",
                "content": [
                    {"type": "text", "text": user_q},
                    {"type": "image_url", "image_url": {"url": f"data:image/jpeg;base64,{b64}"}},
                ],
            }
        ]
        return self._run_waterfall(DEFAULT_VISION_MODELS, msgs, max_tokens=500, timeout=25.0)
