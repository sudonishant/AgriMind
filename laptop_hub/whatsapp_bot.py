"""WhatsApp remote control engine & webhook adapter for AgriMind Edge Hub.

Supports:
1. Meta WhatsApp Cloud API webhook verification (GET) and messages (POST JSON).
2. Twilio WhatsApp Sandbox / Business webhook (POST application/x-www-form-urlencoded) returning TwiML.
3. Direct authenticated command execution (POST /api/whatsapp/command) for the web UI & bridge tools.
"""
from __future__ import annotations

import base64
import datetime as dt
import hashlib
import hmac
import html
import json
import logging
import os
import threading
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

from hub_paths import DATA_DIR
from command_intent import (
    SOUND_KEYWORDS,
    detect_auto_toggle,
    detect_pump_command,
    detect_scan,
    detect_sound_command,
    detect_status,
    detect_stop_sound,
)

DEFAULT_WA_CONFIG = DATA_DIR / "whatsapp_config.json"


class WhatsAppController:
    """Parses Hindi/Hinglish/English WhatsApp commands and executes them on AgriMind state."""

    HELP_TEXT = (
        "*AgriMind AI — WhatsApp Commands*\n"
        "• *STATUS* / *HALAT* — Live sensor, pump, camera & threats report\n"
        "• *PUMP ON* / *MOTOR ON* — Start irrigation pump relay\n"
        "• *PUMP OFF* / *MOTOR OFF* — Stop irrigation pump relay\n"
        "• *SCAN* / *CAMERA* — Analyze live camera frame with AI\n"
        "• *LEAF* / *PATTI* — Inspect plant leaf health & spots\n"
        "• *SIREN* / *TIGER* / *HAWK* — Trigger deterrent sound on speaker\n"
        "• *STOP SOUND* — Silence active speaker playback\n"
        "• *AUTO ON* / *AUTO OFF* — Toggle automatic animal siren\n"
        "• *HELP* or ask any farming question!"
    )

    def __init__(self, config_path: Path | str | None = None) -> None:
        self.config_path = Path(config_path or DEFAULT_WA_CONFIG)
        self.config_path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self.history: list[dict[str, Any]] = []
        self._config: dict[str, Any] = {
            "owner_phone": os.getenv("WHATSAPP_OWNER_PHONE", "").strip(),
            "allowed_phones": os.getenv("WHATSAPP_ALLOWED_PHONES", "").strip(),
            "auto_alert_enabled": False,
            "reply_all_chats": True,
        }
        self._load()

    def _load(self) -> None:
        if self.config_path.is_file():
            try:
                saved = json.loads(self.config_path.read_text(encoding="utf-8"))
                if isinstance(saved, dict):
                    for k in ("owner_phone", "allowed_phones", "auto_alert_enabled", "reply_all_chats"):
                        if k in saved and saved[k] is not None:
                            self._config[k] = saved[k]
            except Exception:
                pass

    def get_public_config(self) -> dict[str, Any]:
        """Return safe WhatsApp configuration (never exposes secrets/tokens)."""
        with self._lock:
            return {
                "owner_phone": self._config.get("owner_phone", ""),
                "allowed_phones": self._config.get("allowed_phones", ""),
                "auto_alert_enabled": bool(self._config.get("auto_alert_enabled", False)),
                "reply_all_chats": bool(self._config.get("reply_all_chats", True)),
                "meta_cloud_configured": bool(
                    os.getenv("WHATSAPP_ACCESS_TOKEN", "").strip()
                    and os.getenv("WHATSAPP_PHONE_NUMBER_ID", "").strip()
                ),
                "verify_token_configured": bool(os.getenv("WHATSAPP_VERIFY_TOKEN", "").strip()),
                "recent_commands": list(self.history[-15:]),
            }

    def update_config(self, payload: dict[str, Any]) -> dict[str, Any]:
        with self._lock:
            if isinstance(payload.get("owner_phone"), str):
                self._config["owner_phone"] = payload["owner_phone"].strip()
            if isinstance(payload.get("allowed_phones"), str):
                self._config["allowed_phones"] = payload["allowed_phones"].strip()
            if "auto_alert_enabled" in payload:
                self._config["auto_alert_enabled"] = bool(payload["auto_alert_enabled"])
            if "reply_all_chats" in payload:
                self._config["reply_all_chats"] = bool(payload["reply_all_chats"])
            self.config_path.write_text(json.dumps(self._config, indent=2), encoding="utf-8")
        return self.get_public_config()

    @staticmethod
    def _digits(value: str) -> str:
        return "".join(ch for ch in str(value or "") if ch.isdigit())

    @classmethod
    def _phones_match(cls, sender: str, allowed: str) -> bool:
        """Match full numbers, tolerating only a missing country code.

        The previous bidirectional endswith check let a short suffix such as "43210"
        impersonate the owner. A match now requires the shorter number to be at
        least 10 digits long.
        """
        a, b = cls._digits(sender), cls._digits(allowed)
        if not a or not b:
            return False
        if a == b:
            return True
        shorter, longer = (a, b) if len(a) <= len(b) else (b, a)
        return len(shorter) >= 10 and longer.endswith(shorter)

    def allowed_numbers(self) -> list[str]:
        raw_allow = (os.getenv("WHATSAPP_ALLOWED_PHONES", "") or self._config.get("allowed_phones", "")).strip()
        owner = self._digits(os.getenv("WHATSAPP_OWNER_PHONE", "") or self._config.get("owner_phone", ""))
        numbers = [self._digits(item) for item in raw_allow.split(",") if item.strip()]
        if owner:
            numbers.append(owner)
        return [n for n in numbers if len(n) >= 10]

    def is_sender_allowed(self, sender: str) -> bool:
        """Fail closed: with no configured allowlist, no remote sender is trusted."""
        allowed = self.allowed_numbers()
        if not allowed:
            return False
        return any(self._phones_match(sender, entry) for entry in allowed)

    @staticmethod
    def verify_meta_signature(raw_body: bytes, signature_header: str | None) -> bool:
        """Fail closed: without an app secret no webhook payload can be trusted."""
        secret = os.getenv("WHATSAPP_APP_SECRET", "").strip()
        if not secret:
            return False
        if not signature_header or not signature_header.startswith("sha256="):
            return False
        expected = "sha256=" + hmac.new(secret.encode("utf-8"), raw_body, hashlib.sha256).hexdigest()
        return hmac.compare_digest(expected, signature_header.strip())

    @staticmethod
    def verify_twilio_signature(request_url: str, params: dict[str, list[str]], signature_header: str | None) -> bool:
        """Validate X-Twilio-Signature (HMAC-SHA1 over URL + sorted params).

        Without this check anyone who learns the public tunnel URL could POST a
        forged form and switch the irrigation pump.
        """
        auth_token = os.getenv("WHATSAPP_TWILIO_AUTH_TOKEN", "").strip()
        if not auth_token or not signature_header or not request_url:
            return False
        payload = request_url + "".join(
            f"{key}{params[key][0] if params[key] else ''}" for key in sorted(params)
        )
        digest = hmac.new(auth_token.encode("utf-8"), payload.encode("utf-8"), hashlib.sha1).digest()
        expected = base64.b64encode(digest).decode("ascii")
        return hmac.compare_digest(expected, signature_header.strip())

    @staticmethod
    def verify_challenge(query: dict[str, list[str]]) -> tuple[int, str]:
        mode = (query.get("hub.mode") or [""])[0]
        token = (query.get("hub.verify_token") or [""])[0]
        challenge = (query.get("hub.challenge") or [""])[0]
        expected = os.getenv("WHATSAPP_VERIFY_TOKEN", "").strip()
        if mode == "subscribe" and expected and hmac.compare_digest(token, expected):
            return 200, challenge
        return 403, "Verification failed"

    def _record(self, sender: str, command: str, reply: str, action: str) -> None:
        entry = {
            "timestamp": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
            "sender": sender or "console",
            "command": command[:160],
            "action": action,
            "reply": reply[:500],
        }
        with self._lock:
            self.history.append(entry)
            if len(self.history) > 50:
                self.history = self.history[-50:]

    def execute_command(self, state: Any, text: str, sender: str = "console") -> dict[str, Any]:
        """Interpret natural WhatsApp text command and execute against AgriMind hub state."""
        cmd = " ".join((text or "").strip().lower().split())
        if not cmd:
            return {"ok": True, "action": "help", "reply": self.HELP_TEXT}

        # 1. Pump ON / OFF (explicit orders only; questions never actuate hardware)
        pump_command = detect_pump_command(cmd)
        if pump_command == "start":
            req_id = f"wa-{int(dt.datetime.now().timestamp() * 1000)}"
            res = state.handle_pump_command("start", req_id)
            if res.get("accepted"):
                reply = "✅ *Pump STARTED (ON)*\nESP32 relay has been energized safely."
            else:
                reply = f"⚠️ *Pump NOT Started*\nReason: `{res.get('reason', 'controller_unreachable')}`.\nCheck ESP32 power & Wi-Fi URL."
            self._record(sender, text, reply, "pump_start")
            return {"ok": True, "action": "pump_start", "result": res, "reply": reply}

        if pump_command == "stop":
            req_id = f"wa-{int(dt.datetime.now().timestamp() * 1000)}"
            res = state.handle_pump_command("stop", req_id)
            if res.get("accepted"):
                reply = "🛑 *Pump STOPPED (OFF)*\nESP32 relay has been turned OFF."
            else:
                reply = f"⚠️ *Pump Stop Unconfirmed*\nReason: `{res.get('reason', 'controller_unreachable')}`."
            self._record(sender, text, reply, "pump_stop")
            return {"ok": True, "action": "pump_stop", "result": res, "reply": reply}

        # 2. Audio / Deterrent Controls
        if detect_stop_sound(cmd):
            state.bluetooth_manager.stop_playback()
            reply = "🔇 *Speaker Silenced*\nDeterrent playback stopped."
            self._record(sender, text, reply, "sound_stop")
            return {"ok": True, "action": "sound_stop", "reply": reply}

        auto_toggle = detect_auto_toggle(cmd)
        if auto_toggle is True:
            state.auto_deterrent.enabled = True
            reply = "🛡️ *Auto Wildlife Deterrent: ENABLED*"
            self._record(sender, text, reply, "auto_on")
            return {"ok": True, "action": "auto_on", "reply": reply}

        if auto_toggle is False:
            state.auto_deterrent.enabled = False
            reply = "⏸️ *Auto Wildlife Deterrent: PAUSED*"
            self._record(sender, text, reply, "auto_off")
            return {"ok": True, "action": "auto_off", "reply": reply}

        requested_sound = detect_sound_command(cmd)
        if requested_sound:
            sid = requested_sound
            kw = next((k for k, v in SOUND_KEYWORDS.items() if v == sid), "deterrent")
            res = state.auto_deterrent.trigger_for_label(label=kw, suggested_sound=sid, force=True)
            if res.get("ok"):
                reply = f"🔊 *Deterrent Played:* `{sid}` on speaker.\n*Reason:* Triggered by `{sender}` command (`{kw}`)."
            else:
                reply = f"⚠️ *Audio Error:* `{res.get('error', 'playback_unavailable')}`"
            state.journal.record(
                event=f"deterrent_{sid}",
                accepted=bool(res.get("ok")),
                reason=f"Triggered via command '{text.strip()[:40]}' by {sender}",
                action_taken=f"Played {sid} on speaker" if res.get("ok") else "Audio playback failed",
                target=kw,
                sound_id=sid,
            )
            self._record(sender, text, reply, f"sound_{sid}")
            return {"ok": True, "action": f"sound_{sid}", "result": res, "reply": reply}

        # 3. Live Camera AI & Leaf Health Scan
        if detect_scan(cmd):
            try:
                frame = state.camera_frame()
                res = state.detect_and_read_frame(image_bytes=frame, auto_deter=True, language="hi")
                threat = "🚨 YES (" + str(res.get("threat_label")) + ")" if res.get("has_threat") else "✅ Clear"
                leaf = res.get("leaf_analysis") or {}
                leaf_line = (
                    f"\n🌿 *Leaf:* {leaf.get('health_score')}/100 — {leaf.get('diagnosis_hi') or leaf.get('diagnosis_en')}"
                    if leaf.get("leaf_detected")
                    else ""
                )
                summary = res.get("reading_hi") or res.get("reading_en") or "Scan complete."
                reply = f"📷 *Live AI Vision Scan*\nThreat: {threat}{leaf_line}\n{summary}"
                self._record(sender, text, reply, "camera_scan")
                return {"ok": True, "action": "camera_scan", "result": res, "reply": reply}
            except Exception as exc:
                reply = f"⚠️ *Camera Scan Unavailable:* `{exc}`"
                self._record(sender, text, reply, "camera_scan_error")
                return {"ok": False, "action": "camera_scan_error", "reply": reply}

        # 4. System Status
        if detect_status(cmd):
            st = state.status()
            soil = st["sensors"]["esp32_soil_moisture"]
            soil_line = (
                f"{soil['estimated_percent']}% ({soil['category']}, ADC {soil['raw_adc']})"
                if soil.get("state") == "fresh"
                else f"Unavailable ({soil.get('reason', 'esp32_unreachable')})"
            )
            pump = st["pump"]["state"].upper() if st["pump"]["state_known"] else "UNKNOWN (No ESP32)"
            cam = "LIVE" if st["camera"]["connected"] else "OFFLINE"
            dets = ", ".join(st["camera"]["detections"]) or "None"
            auto = "ON" if getattr(state.auto_deterrent, "enabled", True) else "OFF"
            leaf = st.get("leaf_analysis") or {}
            leaf_line = (
                f"\n• *Leaf Health:* {leaf.get('health_score')}/100 ({leaf.get('status')})"
                if leaf.get("leaf_detected")
                else ""
            )
            reply = (
                f"🌾 *AgriMind Live Farm Report*\n"
                f"• *Hub:* `{st['device_id']}`\n"
                f"• *Camera:* {cam} | *Objects:* {dets}{leaf_line}\n"
                f"• *Soil Moisture:* {soil_line}\n"
                f"• *Motor Pump:* {pump}\n"
                f"• *Auto Deterrent:* {auto}"
            )
            self._record(sender, text, reply, "status")
            return {"ok": True, "action": "status", "status": st, "reply": reply}

        # 5. Explicit help command OR Hermes-style OpenRouter natural farming conversation
        if cmd in ("help", "commands", "menu", "/help", "?"):
            self._record(sender, text, self.HELP_TEXT, "help")
            return {"ok": True, "action": "help", "reply": self.HELP_TEXT}

        if hasattr(state, "answer_ai_chat"):
            ai_res = state.answer_ai_chat(text, language="hi")
            if ai_res.get("ok") and ai_res.get("reply"):
                reply = f"🌾 *AgriMind AI:* {ai_res['reply']}"
                self._record(sender, text, reply, "ai_chat")
                return {"ok": True, "action": "ai_chat", "model": ai_res.get("model"), "reply": reply}

        reply = f"🌾 *AgriMind AI Ready!*\nAap ye commands ya koi bhi kheti sawal bhej sakte hain:\n\n{self.HELP_TEXT}"
        self._record(sender, text, reply, "help")
        return {"ok": True, "action": "help", "reply": reply}

    @staticmethod
    def send_meta_reply(to_phone: str, body_text: str) -> bool:
        """Send outbound reply via Meta WhatsApp Cloud API if credentials are set in env."""
        token = os.getenv("WHATSAPP_ACCESS_TOKEN", "").strip()
        phone_id = os.getenv("WHATSAPP_PHONE_NUMBER_ID", "").strip()
        if not token or not phone_id or not to_phone:
            return False
        url = f"https://graph.facebook.com/v21.0/{phone_id}/messages"
        payload = json.dumps(
            {
                "messaging_product": "whatsapp",
                "to": to_phone,
                "type": "text",
                "text": {"body": body_text[:4096]},
            }
        ).encode("utf-8")
        req = urllib.request.Request(
            url,
            data=payload,
            headers={
                "Authorization": f"Bearer {token}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=6.0) as resp:
                return 200 <= resp.status < 300
        except Exception as exc:
            logging.getLogger("agrimind-whatsapp").warning("Meta reply send error: %s", exc)
            return False

    def handle_webhook_post(
        self,
        state: Any,
        raw_body: bytes,
        content_type: str,
        sig_header: str | None,
        *,
        request_url: str = "",
        twilio_signature: str | None = None,
    ) -> tuple[int, str, bytes]:
        """Process Meta Cloud API JSON or Twilio form-urlencoded webhook POST.

        Both transports are authenticated (provider signature) AND authorized
        (sender allowlist). Unconfigured or unsigned requests are refused instead
        of being executed.
        """
        ct = (content_type or "").lower()

        # Case A: Twilio WhatsApp Form POST -> returns TwiML XML
        if "application/x-www-form-urlencoded" in ct:
            params = urllib.parse.parse_qs(raw_body.decode("utf-8", errors="replace"))
            if not os.getenv("WHATSAPP_TWILIO_AUTH_TOKEN", "").strip():
                return 503, "application/json", json.dumps({"error": "twilio_webhook_not_configured"}).encode("utf-8")
            if not self.verify_twilio_signature(request_url, params, twilio_signature):
                return 401, "application/json", json.dumps({"error": "invalid_twilio_signature"}).encode("utf-8")
            sender = (params.get("From") or ["twilio"])[0]
            msg_text = (params.get("Body") or [""])[0]
            if not self.is_sender_allowed(sender):
                twiml = '<?xml version="1.0" encoding="UTF-8"?><Response></Response>'
                return 403, "application/xml; charset=utf-8", twiml.encode("utf-8")
            result = self.execute_command(state, msg_text, sender=sender)
            escaped = html.escape(result["reply"])
            twiml = f'<?xml version="1.0" encoding="UTF-8"?><Response><Message>{escaped}</Message></Response>'
            return 200, "application/xml; charset=utf-8", twiml.encode("utf-8")

        # Case B: Meta WhatsApp Cloud API JSON
        if not os.getenv("WHATSAPP_APP_SECRET", "").strip():
            return 503, "application/json", json.dumps({"error": "meta_webhook_not_configured"}).encode("utf-8")
        if not self.verify_meta_signature(raw_body, sig_header):
            return 401, "application/json", json.dumps({"error": "invalid_signature"}).encode("utf-8")

        try:
            data = json.loads(raw_body.decode("utf-8"))
        except Exception:
            return 400, "application/json", json.dumps({"error": "invalid_json"}).encode("utf-8")

        replies = []
        for entry in data.get("entry", []) if isinstance(data, dict) else []:
            for change in entry.get("changes", []):
                value = change.get("value", {})
                for msg in value.get("messages", []):
                    sender = str(msg.get("from", ""))
                    if not self.is_sender_allowed(sender):
                        continue
                    text_body = ""
                    if msg.get("type") == "text":
                        text_body = str(msg.get("text", {}).get("body", ""))
                    elif msg.get("type") == "button":
                        text_body = str(msg.get("button", {}).get("text", ""))
                    if text_body:
                        res = self.execute_command(state, text_body, sender=sender)
                        self.send_meta_reply(sender, res["reply"])
                        replies.append({"to": sender, "action": res["action"]})

        # Direct JSON fallback (custom webhook callers sending {"from": "...", "text": "..."})
        if not replies and isinstance(data, dict) and isinstance(data.get("text"), str):
            sender = str(data.get("from", "webhook"))
            if not self.is_sender_allowed(sender):
                return 403, "application/json", json.dumps({"error": "sender_not_allowed"}).encode("utf-8")
            res = self.execute_command(state, data["text"], sender=sender)
            return 200, "application/json", json.dumps(res).encode("utf-8")

        return 200, "application/json", json.dumps({"ok": True, "processed": replies}).encode("utf-8")
