#!/usr/bin/env python3
"""AgriMind AI Laptop Edge Hub Server.

Reuses the Pi backend contract so the existing Android APK (AgriMind-2.3.4+9.apk),
YOLOX-Nano ONNX vision detector, PipeWire/Bluetooth deterrents, and ESP32 pump/soil
controller run natively on the Linux laptop.
"""
from __future__ import annotations

import argparse
import base64
import datetime as dt
import hmac
import ipaddress
import json
import logging
import os
import subprocess
import sys
import threading
import time
from http import HTTPStatus
from http.server import ThreadingHTTPServer
from pathlib import Path
from typing import Any, Callable
from urllib.parse import parse_qs, urlsplit
import urllib.request

HUB_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = HUB_DIR.parent
BUNDLE_PI_DIR = PROJECT_ROOT / "AgriMind_Project_Bundle_download" / "Pi_Backend"
GITHUB_BACKEND_DIR = Path("/home/neeshant/Desktop/github/AgriMind/backend")
YOLOX_S_MODEL = HUB_DIR / "models" / "yolox_s.onnx"
DEFAULT_MODEL_PATH = YOLOX_S_MODEL if YOLOX_S_MODEL.is_file() else (GITHUB_BACKEND_DIR / "models" / "yolox_nano.onnx")
DEFAULT_HISTORY_DIR = HUB_DIR / "data" / "safety-history"
DEFAULT_LOGO_PATH = (
    PROJECT_ROOT
    / "AgriMind_Project_Bundle_download"
    / "App"
    / "Flutter_Source"
    / "assets"
    / "images"
    / "agrimind_logo.png"
)

for p in (HUB_DIR, BUNDLE_PI_DIR, GITHUB_BACKEND_DIR):
    if str(p) not in sys.path:
        sys.path.insert(0, str(p))

import agrimind_pi  # noqa: E402
from agrimind_pi import (  # noqa: E402
    CAMERA_DEVICE,
    CameraFrameError,
    CameraStreamManager,
    EventJournal,
    Handler,
    OpenCVPersonAnimalWatcher,
    SERVICE,
    CONTRACT_VERSION,
    utc_now,
)
from safety_history import SafetyHistoryStore  # noqa: E402
from laptop_audio import LaptopAudioManager  # noqa: E402
from esp32_bridge import LaptopESP32Bridge  # noqa: E402
from openrouter_ai import OpenRouterPool  # noqa: E402
from vision_engine import (  # noqa: E402
    THREAT_ANIMALS,
    ThreatConfirmationGate,
    analyze_leaf_health,
    detect_all_coco_objects,
)
from whatsapp_bot import WhatsAppController  # noqa: E402
from dashboard_ui import render_ai_scanner_html, render_dashboard_html  # noqa: E402

try:
    import cv2
    import numpy as np
except Exception:  # pragma: no cover
    cv2 = None
    np = None

try:
    from gemini_provider import GeminiProvider
except Exception:  # pragma: no cover
    GeminiProvider = None

# Stop legacy hardcoded Pi poller thread imported with agrimind_pi
if hasattr(agrimind_pi, "telemetry_poller"):
    agrimind_pi.telemetry_poller._running = False


def get_lan_ip() -> str:
    """Detect the laptop's active LAN IPv4 address for mobile pairing."""
    try:
        res = subprocess.run(
            ["ip", "-4", "route", "get", "1.1.1.1"],
            capture_output=True,
            text=True,
            timeout=1.5,
        )
        parts = res.stdout.split()
        if "src" in parts:
            ip = parts[parts.index("src") + 1]
            ipaddress.IPv4Address(ip)
            return ip
    except Exception:
        pass
    return "127.0.0.1"


def load_env_file(path: Path) -> None:
    """Populate unset environment variables from a simple KEY=VALUE env file."""
    if not path.is_file():
        return
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip().strip('"').strip("'")
        if key and key not in os.environ:
            os.environ[key] = value


class LaptopEventJournal(EventJournal):
    """Extends EventJournal so every activity carries explicit action_taken + reason."""

    def record(
        self,
        *,
        event: str,
        request_id: str | None = None,
        accepted: bool = False,
        reason: str,
        action_taken: str | None = None,
        target: str | None = None,
        sound_id: str | None = None,
        confidence_pct: int | None = None,
    ) -> None:
        item: dict[str, Any] = {
            "timestamp": utc_now(),
            "event": event,
            "accepted": accepted,
            "reason": reason,
        }
        if action_taken:
            item["action_taken"] = action_taken
        if target:
            item["target"] = target
        if sound_id:
            item["sound_id"] = sound_id
        if confidence_pct is not None:
            item["confidence_pct"] = confidence_pct
        if request_id is not None:
            item["request_id"] = request_id
        with self._lock:
            self._events.append(item)


class LaptopAgriMindState(agrimind_pi.AgriMindState):
    """Laptop-compatible hub state without hardcoded Pi paths or tokens."""

    def __init__(
        self,
        token: str,
        device_id: str = "laptop-hub-01",
        *,
        journal: EventJournal | None = None,
        frame_reader: Callable[[], bytes] | None = None,
        capture_store: SafetyHistoryStore | None = None,
        audio_manager: LaptopAudioManager | None = None,
        esp32_bridge: LaptopESP32Bridge | None = None,
        whatsapp: WhatsAppController | None = None,
        wa_bridge_url: str = "http://127.0.0.1:8095",
        model_path: Path | str | None = None,
        history_dir: Path | str | None = None,
        enable_camera: bool = True,
        enable_watch_loops: bool = True,
        tunnel_url_getter: Callable[[], str] | None = None,
    ) -> None:
        if not token:
            raise ValueError("AGRIMIND_PI_TOKEN must be set")
        self.token = token.encode("utf-8")
        self.device_id = device_id or "laptop-hub-01"
        self.journal = journal or LaptopEventJournal()
        self._frame_reader = frame_reader or agrimind_pi.read_camera_frame
        self._camera_lock = threading.Lock()
        self._cached_frame: bytes | None = None
        self._cached_frame_at = 0.0
        self._history_dir = Path(
            history_dir or os.getenv("EDGE_SAFETY_HISTORY_DIR", str(DEFAULT_HISTORY_DIR))
        )
        self._safety_history_store = capture_store
        self._safety_history_lock = threading.Lock()
        self.bluetooth_manager = audio_manager or LaptopAudioManager()
        self.auto_deterrent = agrimind_pi.AutomatedDeterrentEngine(self.bluetooth_manager)
        self.auto_deterrent.SOUND_MAP = {
            **self.auto_deterrent.SOUND_MAP,
            "bird": ["voice_hawk_screech", "voice_crow_mob", "voice_firecracker", "voice_hi_bird"],
            "cat": ["voice_dog_bark", "voice_firecracker", "voice_hi_animal"],
            "dog": ["voice_firecracker", "voice_tiger_growl", "voice_predator_roar"],
            "cow": ["voice_tiger_roar", "voice_dhol_beat", "voice_firecracker", "voice_hi_animal"],
            "bull": ["voice_tiger_roar", "voice_dhol_beat", "voice_firecracker", "voice_hi_animal"],
            "cattle": ["voice_tiger_roar", "voice_dog_bark", "voice_hi_animal"],
            "horse": ["voice_dog_bark", "voice_tiger_growl", "voice_firecracker", "voice_hi_animal"],
            "sheep": ["voice_dog_bark", "voice_tiger_growl", "voice_hi_animal"],
            "goat": ["voice_dog_bark", "voice_tiger_growl", "voice_hi_animal"],
            "bear": ["voice_tiger_roar", "voice_firecracker", "voice_dhol_beat"],
            "zebra": ["voice_tiger_roar", "voice_dhol_beat", "voice_firecracker"],
            "giraffe": ["voice_tiger_roar", "voice_dhol_beat"],
            "elephant": ["voice_bee_hive_buzz", "voice_bee_swarm", "voice_elephant_trumpet"],
            "person": ["voice_hi_intruder", "voice_firecracker", "voice_dog_bark", "voice_hi_security"],
            "human": ["voice_hi_intruder", "voice_firecracker", "voice_dog_bark", "voice_hi_security"],
        }
        if enable_watch_loops:
            self.auto_deterrent.start()
        self.esp32_bridge = esp32_bridge or LaptopESP32Bridge(start_thread=enable_watch_loops)
        self.whatsapp = whatsapp or WhatsAppController()
        self.wa_bridge_url = os.getenv("AGRIMIND_WA_BRIDGE_URL", wa_bridge_url).rstrip("/")
        self.soil_reader = self.esp32_bridge.get_soil_reading
        self.latest_ai_detections: list[str] = []
        self.latest_boxes: list[dict[str, Any]] = []
        self.latest_leaf_analysis: dict[str, Any] = analyze_leaf_health(None)
        self.latest_siren_status: dict[str, Any] = {
            "confirmed_siren": False,
            "status": "clear",
            "threshold": 0.72,
        }
        self.animal_watch_active: bool = bool(enable_watch_loops)
        self.tunnel_url_getter = tunnel_url_getter or (lambda: os.getenv("AGRIMIND_TUNNEL_URL", ""))
        self._last_wa_alert_at = 0.0
        self._last_siren_at = 0.0
        self._yolo_lock = threading.Lock()
        self._ann_cache_lock = threading.Lock()
        self._last_ann_jpeg: bytes | None = None
        self._last_ann_at = 0.0
        self.openrouter = OpenRouterPool()
        self.siren_gate = ThreatConfirmationGate()

        resolved_model = Path(model_path or os.getenv("AGRIMIND_YOLO_MODEL", str(DEFAULT_MODEL_PATH)))
        self._yolo_input_size = 640 if "yolox_s" in resolved_model.name.lower() else 416
        self.camera_streamer = (
            CameraStreamManager(device=CAMERA_DEVICE, target_fps=15) if enable_camera else None
        )
        # Load YOLOX net directly without starting legacy 35%-threshold loop in agrimind_pi
        self.opencv_watcher = self._init_detector_only(resolved_model)
        if enable_watch_loops and enable_camera:
            self._watch_thread = threading.Thread(
                target=self._laptop_watch_loop,
                name="laptop-cv-watch",
                daemon=True,
            )
            self._watch_thread.start()

    def _run_yolox_80(self, frame: Any, *, threshold: float = 0.40) -> list[dict[str, Any]]:
        watcher = getattr(self, "opencv_watcher", None)
        net = getattr(watcher, "net", None)
        if net is None or cv2 is None or np is None:
            return []
        # OpenCV cv2.dnn.Net is NOT thread-safe across watch & HTTP handler threads.
        with self._yolo_lock:
            return detect_all_coco_objects(
                net,
                frame,
                agrimind_pi._cv2_yolo_decode,
                agrimind_pi._cv2_yolo_preprocess,
                agrimind_pi._cv2_yolo_nms,
                object_threshold=threshold,
                input_size=self._yolo_input_size,
            )

    def _laptop_watch_loop(self) -> None:
        """Continuous OpenCV 80-class + Leaf analyzer + 70-80% confirmed siren trigger."""
        time.sleep(2.5)
        while self.animal_watch_active:
            try:
                if os.path.exists(CAMERA_DEVICE) and self.camera_streamer is not None:
                    bgr = self.camera_bgr()
                    if bgr is not None:
                        dets = self._run_yolox_80(bgr, threshold=0.40)
                        leaf = analyze_leaf_health(bgr, dets)
                        gate = self.siren_gate.evaluate(dets)
                        self.latest_boxes = dets
                        self.latest_ai_detections = [d["label"] for d in dets[:6]]
                        self.latest_leaf_analysis = leaf
                        self.latest_siren_status = gate

                        now = time.time()
                        if (
                            gate.get("confirmed_siren")
                            and (now - self._last_siren_at > 15.0)
                        ):
                            self._last_siren_at = now
                            primary = (gate.get("primary") or {}).get("label", "threat")
                            conf_pct = int(round(float(gate.get("max_confidence", 0.72)) * 100))
                            thresh_pct = int(round(self.siren_gate.min_confidence * 100))
                            played_sound = None
                            if self.auto_deterrent.enabled:
                                logging.getLogger("agrimind-laptop").warning(
                                    "DETERRENT TRIGGERED: Confirmed '%s' (%d%% >= %d%%)!",
                                    primary,
                                    conf_pct,
                                    thresh_pct,
                                )
                                d_res = self.auto_deterrent.trigger_for_label(
                                    label=primary,
                                    force=True,
                                )
                                played_sound = d_res.get("sound_id") if d_res.get("ok") else None
                            action_desc = (
                                f"Played {played_sound} on speaker + Saved photo + Sent alert"
                                if played_sound
                                else "Saved detection photo + Sent alert (Speaker muted/unavailable)"
                            )
                            reason_desc = f"{primary.capitalize()} detected at {conf_pct}% confidence (>= {thresh_pct}% safety threshold)"
                            snap = bgr.copy()
                            self._draw_enhanced_overlay(snap, dets, leaf, gate)
                            ok, jpg = cv2.imencode(".jpg", snap, [cv2.IMWRITE_JPEG_QUALITY, 85])
                            if ok:
                                jpg_bytes = bytes(jpg)
                                try:
                                    store = self.safety_history_store()
                                    clean = self._clean_safety_detections(dets)
                                    if clean:
                                        store.add_capture(
                                            captured_at=dt.datetime.now(dt.timezone.utc).isoformat(),
                                            detections=clean,
                                            image_jpeg=jpg_bytes,
                                        )
                                except Exception as exc:
                                    logging.getLogger("agrimind-laptop").debug("Capture save error: %s", exc)
                                self.push_whatsapp_threat_alert(
                                    jpg_bytes,
                                    f"{primary} ({conf_pct}%)",
                                    action_taken=action_desc,
                                    reason=reason_desc,
                                )
                                self.journal.record(
                                    event="threat_deterrent",
                                    accepted=True,
                                    reason=reason_desc,
                                    action_taken=action_desc,
                                    target=primary,
                                    sound_id=played_sound,
                                    confidence_pct=conf_pct,
                                )
            except Exception as exc:
                logging.getLogger("agrimind-laptop").debug("Laptop CV watch tick: %s", exc)
            time.sleep(0.8)

    @staticmethod
    def _clean_safety_detections(dets: list[dict[str, Any]]) -> list[dict[str, Any]]:
        """Keep strictly threat human/animal labels compatible with the Safety History API/App."""
        clean: list[dict[str, Any]] = []
        for d in dets:
            label = str(d.get("label") or "")
            kind = str(d.get("kind") or "")
            if not d.get("is_threat"):
                continue
            if kind == "human" and label == "person":
                clean.append({"label": label, "kind": kind, "confidence": d["confidence"]})
            elif kind == "animal" and label in THREAT_ANIMALS:
                clean.append({"label": label, "kind": kind, "confidence": d["confidence"]})
        return clean

    def _init_detector_only(self, model_path: Path) -> OpenCVPersonAnimalWatcher:
        watcher = object.__new__(OpenCVPersonAnimalWatcher)
        watcher.state = self
        watcher.model_path = str(model_path)
        watcher.net = None
        watcher.cooldown = 15.0
        watcher._last_trigger = 0.0
        watcher._running = False
        if cv2 is not None and np is not None and model_path.is_file():
            try:
                watcher.net = cv2.dnn.readNetFromONNX(str(model_path))
                watcher.net.setPreferableBackend(cv2.dnn.DNN_BACKEND_OPENCV)
                watcher.net.setPreferableTarget(cv2.dnn.DNN_TARGET_CPU)
            except Exception as exc:
                logging.getLogger("agrimind-laptop").warning("YOLOX init warning: %s", exc)
        return watcher

    def safety_history_store(self) -> SafetyHistoryStore:
        if self._safety_history_store is None:
            with self._safety_history_lock:
                if self._safety_history_store is None:
                    self._safety_history_store = _CallbackSafetyHistoryStore(
                        self._history_dir,
                        on_capture=self.push_whatsapp_threat_alert,
                    )
        return self._safety_history_store

    def authorized(self, header: str | None) -> bool:
        prefix = "Bearer "
        supplied = header[len(prefix):].strip() if header and header.startswith(prefix) else ""
        if not supplied:
            return False
        return hmac.compare_digest(supplied.encode("utf-8"), self.token)

    def status(self) -> dict[str, Any]:
        cam_ok = (
            self.camera_streamer.is_connected()
            if self.camera_streamer is not None
            else False
        )
        det_ok = cam_ok and (
            getattr(self.opencv_watcher, "net", None) is not None
            or (GeminiProvider is not None and bool(os.getenv("GEMINI_API_KEY", "").strip()))
        )
        soil_reading = self.soil_reader()
        pump_state, pump_known = self.esp32_bridge.get_pump_info()
        return {
            "service": SERVICE,
            "contract_version": CONTRACT_VERSION,
            "device_id": self.device_id,
            "timestamp": utc_now(),
            "hardware": {
                "pump_output_verified": pump_known,
                "camera_connected": cam_ok,
            },
            "safety": {
                "latched": not pump_known,
                "interlocks_ok": pump_known,
                "faults": [] if pump_known else ["esp32_pump_not_verified"],
            },
            "pump": {
                "state": pump_state if pump_known else "unknown",
                "state_known": pump_known,
            },
            "sensors": {"esp32_soil_moisture": soil_reading},
            "camera": {
                "connected": cam_ok,
                "detection_available": det_ok,
                "detections": list(self.latest_ai_detections),
            },
            "leaf_analysis": dict(self.latest_leaf_analysis),
            "siren_gate": {
                "min_confidence": self.siren_gate.min_confidence,
                "status": self.latest_siren_status.get("status", "clear"),
                "confirmed_siren": bool(self.latest_siren_status.get("confirmed_siren", False)),
            },
            "openrouter": self.openrouter.get_public_status(),
        }

    def detect_and_read_frame(
        self,
        image_bytes: bytes,
        auto_deter: bool = True,
        language: str = "hi",
        prompt: str = "",
    ) -> dict[str, Any]:
        """Run local 80-class YOLOX + OpenCV Leaf analysis + optional OpenRouter/Gemini Vision."""
        # Decode image cleanly for OpenCV 80-class + leaf health checks first
        dets: list[dict[str, Any]] = []
        leaf: dict[str, Any] = analyze_leaf_health(None)
        if cv2 is not None and np is not None:
            arr = np.frombuffer(image_bytes, np.uint8)
            frame = cv2.imdecode(arr, cv2.IMREAD_COLOR)
            if frame is None:
                raise ValueError("invalid_image_bytes")
            dets = self._run_yolox_80(frame, threshold=0.38)
            leaf = analyze_leaf_health(frame, dets)
            self.latest_leaf_analysis = leaf
            self.latest_boxes = dets
            self.latest_ai_detections = [d["label"] for d in dets[:6]]
        elif not image_bytes:
            raise ValueError("invalid_image_bytes")

        # Try Gemini Vision only if explicitly configured
        api_key = os.getenv("GEMINI_API_KEY", "").strip()
        if api_key and GeminiProvider is not None:
            gp = GeminiProvider(api_key=api_key, model=os.getenv("GEMINI_TEXT_MODEL", "gemini-3.1-flash-lite"))
            if gp.configured:
                res = self._run_gemini_vision(gp, image_bytes, auto_deter=auto_deter)
                res.setdefault("leaf_analysis", leaf)
                return res

        threat_dets = [d for d in dets if d.get("is_threat")]
        gate = self.siren_gate.evaluate(dets)
        self.latest_siren_status = gate
        has_threat = len(threat_dets) > 0
        primary = threat_dets[0]["label"] if threat_dets else (dets[0]["label"] if dets else "none")
        top_conf = float(threat_dets[0]["confidence"]) if threat_dets else 0.0
        confirmed_for_siren = (
            bool(gate.get("confirmed_siren"))
            or top_conf >= self.siren_gate.min_confidence
        )
        suggested_sound = (self.auto_deterrent.SOUND_MAP.get(primary, [None])[0]) if (has_threat and confirmed_for_siren) else None

        auto_action: dict[str, Any] = {
            "triggered": False,
            "status": (
                "no_threat_detected"
                if not has_threat
                else ("awaiting_70pct_confirmation" if not confirmed_for_siren else "auto_deter_disabled")
            ),
            "sound_id": suggested_sound,
            "speaker_mac": None,
            "threshold": self.siren_gate.min_confidence,
        }
        played_sound: str | None = None
        if has_threat and confirmed_for_siren and auto_deter and self.auto_deterrent.enabled:
            deter_res = self.auto_deterrent.trigger_for_label(
                label=primary, force=True
            )
            played_sound = deter_res.get("sound_id") if deter_res.get("ok") else None
            auto_action = {
                "triggered": bool(deter_res.get("ok", False)),
                "sound_id": deter_res.get("sound_id") or suggested_sound,
                "speaker_mac": deter_res.get("mac"),
                "status": "played" if deter_res.get("ok") else deter_res.get("error", "playback_failed"),
                "remaining_seconds": deter_res.get("remaining_seconds", 0),
                "threshold": self.siren_gate.min_confidence,
            }

        conf_pct = int(round(top_conf * 100))
        thresh_pct = int(round(self.siren_gate.min_confidence * 100))
        if has_threat and confirmed_for_siren and image_bytes.startswith(b"\xff\xd8\xff"):
            action_desc = (
                f"Played {played_sound} on speaker + Saved photo"
                if played_sound
                else "Saved detection photo + WhatsApp alert"
            )
            reason_desc = f"{primary.capitalize()} scan detected at {conf_pct}% confidence (>= {thresh_pct}% threshold)"
            try:
                store = self.safety_history_store()
                clean = self._clean_safety_detections(threat_dets)
                if clean:
                    store.add_capture(
                        captured_at=dt.datetime.now(dt.timezone.utc).isoformat(),
                        detections=clean,
                        image_jpeg=image_bytes,
                    )
            except Exception as exc:
                logging.getLogger("agrimind-laptop").debug("Offline capture save error: %s", exc)
            self.push_whatsapp_threat_alert(
                image_bytes,
                f"{primary} ({conf_pct}%)",
                action_taken=action_desc,
                reason=reason_desc,
            )
            self.journal.record(
                event="ai_scan_threat",
                accepted=True,
                reason=reason_desc,
                action_taken=action_desc,
                target=primary,
                sound_id=played_sound,
                confidence_pct=conf_pct,
            )

        obj_summary_en = ", ".join(f"{d['label']} ({int(d['confidence']*100)}%)" for d in dets[:6]) or "none"
        hi_parts = []
        en_parts = []
        if dets:
            hi_parts.append(f"OpenCV YOLOX: {obj_summary_en} दिखाई दिया।")
            en_parts.append(f"OpenCV YOLOX detected: {obj_summary_en}.")
        else:
            hi_parts.append("OpenCV YOLOX: कोई व्यक्ति, जानवर या वस्तु नहीं दिखी।")
            en_parts.append("OpenCV YOLOX found no person, animal, or COCO objects.")
        if leaf.get("leaf_detected"):
            hi_parts.append(leaf["diagnosis_hi"])
            en_parts.append(leaf["diagnosis_en"])

        mode = "local_yolox_leaf_cv"
        ai_vision_reply = None
        if self.openrouter.get_keys():
            vis_res = self.openrouter.analyze_image(
                image_bytes,
                prompt=prompt,
                leaf_metrics=leaf,
                detections=dets,
                language=language,
            )
            if vis_res.get("ok") and vis_res.get("reply"):
                ai_vision_reply = vis_res["reply"]
                hi_parts.append(f"\nAI Vision ({vis_res.get('model')}): {ai_vision_reply}")
                en_parts.append(f"\nAI Vision ({vis_res.get('model')}): {ai_vision_reply}")
                mode = f"openrouter_cv+{vis_res.get('model')}"

        return {
            "ok": True,
            "detections": [
                {
                    "label": d["label"],
                    "category": d["kind"],
                    "threat_level": "high" if (d.get("is_threat") and d["confidence"] >= self.siren_gate.min_confidence) else ("medium" if d.get("is_threat") else "none"),
                    "confidence": d["confidence"],
                }
                for d in dets
            ],
            "has_threat": has_threat,
            "primary_threat": threat_dets[0]["kind"] if threat_dets else "none",
            "threat_label": primary,
            "suggested_sound": suggested_sound,
            "automated_action": auto_action,
            "leaf_analysis": leaf,
            "siren_gate": gate,
            "ai_vision": ai_vision_reply,
            "reading_hi": "\n".join(hi_parts),
            "reading_en": "\n".join(en_parts),
            "mode": mode,
        }

    def answer_ai_chat(self, prompt: str, *, language: str = "hi") -> dict[str, Any]:
        """Answer farmer voice/chat questions with live farm telemetry using OpenRouter fast free pool."""
        st = self.status()
        soil = st["sensors"]["esp32_soil_moisture"]
        soil_txt = (
            f"{soil['estimated_percent']}% ({soil['category']}, ADC {soil['raw_adc']})"
            if soil.get("state") == "fresh"
            else f"unavailable ({soil.get('reason')})"
        )
        leaf = st.get("leaf_analysis") or {}
        leaf_txt = (
            f"{leaf.get('health_score')}/100 ({leaf.get('status')})"
            if leaf.get("leaf_detected")
            else "no leaf in view"
        )
        dets = ", ".join(st["camera"]["detections"]) or "clear"
        ctx = (
            f"Pump: {st['pump']['state']} | Soil Moisture: {soil_txt} | "
            f"Camera Objects: {dets} | Leaf Health: {leaf_txt} | "
            f"Siren Gate: {int(round(self.siren_gate.min_confidence * 100))}%"
        )
        return self.openrouter.chat(prompt, farm_context=ctx, language=language)

    def read_ai_image(
        self, image_bytes: bytes, prompt: str | None = None, language: str = "hi"
    ) -> str:
        """Analyze uploaded/camera photo (leaf/crop/object) via OpenCV + OpenRouter Vision."""
        res = self.detect_and_read_frame(
            image_bytes=image_bytes,
            auto_deter=False,
            language=language,
            prompt=prompt or "",
        )
        return str(res.get("reading_hi") or res.get("reading_en") or "Analysis complete.")

    def _run_gemini_vision(self, gp: Any, image_bytes: bytes, *, auto_deter: bool) -> dict[str, Any]:
        """Run Gemini Vision API when explicitly configured by owner's GEMINI_API_KEY."""
        #Temporarily inject env key only via constructor already built; delegate to logic
        return super().detect_and_read_frame(image_bytes=image_bytes, auto_deter=auto_deter)

    def handle_pump_command(self, command: str, request_id: str) -> dict[str, Any]:
        prior = self.journal.get_response(request_id)
        if prior is not None:
            return prior

        accepted, actual_state, reason = self.esp32_bridge.send_pump_action(command)
        response: dict[str, Any] = {
            "request_id": request_id,
            "accepted": accepted,
        }
        if not accepted:
            response["reason"] = reason
        else:
            response["state"] = actual_state

        self.journal.save_response(request_id, response)
        self.journal.record(
            event="pump_command",
            request_id=request_id,
            accepted=accepted,
            reason=f"Manual/App pump '{command}' -> {reason}",
            action_taken=(f"Pump turned {actual_state.upper()}" if accepted else "Pump command rejected"),
            target="esp32_pump",
        )
        return response

    def wa_bridge_request(self, method: str, path: str, payload: dict[str, Any] | None = None) -> dict[str, Any]:
        """Proxy request safely to local WhatsApp QR Baileys bridge on loopback (never via HTTP proxy)."""
        url = f"{self.wa_bridge_url}{path}"
        data = json.dumps(payload).encode("utf-8") if payload is not None else None
        headers = {"Content-Type": "application/json"} if data is not None else {}
        req = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
            with opener.open(req, timeout=4.0) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except Exception as exc:
            return {"available": False, "state": "disconnected", "error": str(exc)}

    def _draw_enhanced_overlay(
        self,
        frame: Any,
        dets: list[dict[str, Any]],
        leaf: dict[str, Any],
        gate: dict[str, Any],
    ) -> None:
        now_str = dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        thresh_pct = int(round(float(gate.get("threshold", self.siren_gate.min_confidence)) * 100))
        cv2.putText(
            frame,
            f"AgriMind LIVE {now_str} | Siren>={thresh_pct}%",
            (12, 26),
            cv2.FONT_HERSHEY_SIMPLEX,
            0.55,
            (16, 255, 160),
            2,
        )
        for d in dets:
            x1, y1, x2, y2 = d["bbox"]
            kind = d.get("kind", "object")
            conf = float(d.get("confidence", 0.5))
            if kind == "human":
                color = (0, 0, 255)
            elif kind == "animal":
                color = (0, 165, 255)
            elif kind == "plant":
                color = (40, 235, 110)
            else:
                color = (255, 210, 60)
            siren_tag = " SIREN!" if (d.get("is_threat") and conf >= self.siren_gate.min_confidence) else ""
            lbl = f"{d['label'].upper()} {int(conf * 100)}%{siren_tag}"
            cv2.rectangle(frame, (x1, y1), (x2, y2), color, 2)
            cv2.rectangle(frame, (x1, max(0, y1 - 22)), (min(frame.shape[1], x1 + max(130, len(lbl) * 10)), y1), color, -1)
            cv2.putText(frame, lbl, (x1 + 4, max(15, y1 - 5)), cv2.FONT_HERSHEY_SIMPLEX, 0.48, (0, 0, 0), 2)

        if leaf.get("leaf_detected"):
            h = frame.shape[0]
            l_txt = (
                f"LEAF: {leaf.get('health_score')}/100 ({leaf.get('status')}) | "
                f"Green {leaf.get('healthy_green_pct')}% Yellow {leaf.get('chlorosis_yellow_pct')}% Brown {leaf.get('lesion_brown_pct')}%"
            )
            cv2.rectangle(frame, (8, h - 30), (min(frame.shape[1] - 8, 8 + len(l_txt) * 8), h - 6), (12, 32, 24), -1)
            cv2.putText(frame, l_txt, (12, h - 12), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (140, 255, 175), 1)

    def annotated_camera_frame(self) -> bytes:
        """Return live JPEG frame overlaid with 80-class YOLOX detections, leaf health, and siren gate.

        Uses a short 250ms cache so multiple concurrent mobile/browser viewers do not overload CPU.
        """
        now = time.monotonic()
        with self._ann_cache_lock:
            if self._last_ann_jpeg is not None and (now - self._last_ann_at) < 0.25:
                return self._last_ann_jpeg

        if cv2 is not None and np is not None:
            bgr = self.camera_bgr()
            if bgr is not None:
                frame = bgr.copy()
                watcher = getattr(self, "opencv_watcher", None)
                dets: list[dict[str, Any]] = []
                if watcher is not None and getattr(watcher, "net", None) is not None:
                    try:
                        dets = self._run_yolox_80(frame, threshold=0.38)
                        self.latest_boxes = dets
                        self.latest_ai_detections = [d["label"] for d in dets[:6]]
                    except Exception:
                        dets = list(self.latest_boxes)
                leaf = analyze_leaf_health(frame, dets)
                self.latest_leaf_analysis = leaf
                gate = dict(self.latest_siren_status)
                gate["threshold"] = self.siren_gate.min_confidence
                self._draw_enhanced_overlay(frame, dets, leaf, gate)
                ok, enc = cv2.imencode(".jpg", frame, [cv2.IMWRITE_JPEG_QUALITY, 80])
                if ok:
                    jpg_bytes = bytes(enc)
                    with self._ann_cache_lock:
                        self._last_ann_jpeg = jpg_bytes
                        self._last_ann_at = time.monotonic()
                    return jpg_bytes
        return self.camera_frame()

    def push_whatsapp_threat_alert(
        self,
        image_bytes: bytes,
        label: str,
        *,
        action_taken: str | None = None,
        reason: str | None = None,
    ) -> None:
        """Push captured threat JPEG photo + Action/Reason report to paired WhatsApp."""
        cfg = self.whatsapp.get_public_config()
        if not cfg.get("auto_alert_enabled"):
            return
        now = time.monotonic()
        if now - self._last_wa_alert_at < 30.0:
            return
        self._last_wa_alert_at = now

        def _send() -> None:
            act_line = f"\nAction Taken: *{action_taken}*" if action_taken else ""
            why_line = f"\nReason: {reason}" if reason else ""
            caption = (
                f"🚨 *AgriMind AI Threat Alert!*\n"
                f"Detected: *{label.upper()}*{act_line}{why_line}\n"
                f"Time: {dt.datetime.now().strftime('%d-%m-%Y %I:%M:%S %p')}\n"
                f"Reply *CRACKER*, *TIGER*, *DOG*, *HAWK*, or *STATUS*."
            )
            b64 = base64.b64encode(image_bytes).decode("ascii")
            self.wa_bridge_request(
                "POST",
                "/send",
                {"phone": cfg.get("owner_phone", ""), "image_base64": b64, "caption": caption},
            )

        threading.Thread(target=_send, daemon=True, name="wa-threat-push").start()


class _CallbackSafetyHistoryStore(SafetyHistoryStore):
    """Notifies WhatsApp alert hook cleanly whenever a new threat capture is saved."""

    def __init__(self, directory: str | Path, on_capture: Callable[[bytes, list[dict[str, Any]]], None]):
        super().__init__(directory)
        self._on_capture = on_capture

    def add_capture(
        self,
        captured_at: str,
        detections: list[dict[str, Any]],
        image_jpeg: bytes,
        video_bytes: bytes | None = None,
    ) -> str:
        cid = super().add_capture(captured_at, detections, image_jpeg, video_bytes=video_bytes)
        try:
            label = str((detections or [{}])[0].get("label", "threat"))
            self._on_capture(image_jpeg, label)
        except Exception:
            pass
        return cid


class LaptopHandler(Handler):
    """HTTP Handler adding CORS, Zoho Catalyst/Web UI, WhatsApp API, MJPEG stream, and ESP32 config."""

    state: LaptopAgriMindState

    def end_headers(self) -> None:
        self.send_header("Access-Control-Allow-Origin", os.getenv("AGRIMIND_CORS_ORIGIN", "*"))
        self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
        super().end_headers()

    def do_OPTIONS(self) -> None:  # noqa: N802
        self.send_response(HTTPStatus.NO_CONTENT)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_HEAD(self) -> None:  # noqa: N802
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def _send_png(self, payload: bytes) -> None:
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "image/png")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "public, max-age=3600")
        self.end_headers()
        self.wfile.write(payload)

    def _send_raw(self, status: int, content_type: str, body: bytes) -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _stream_mjpeg(self) -> None:
        boundary = b"agrimindframe"
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "multipart/x-mixed-replace; boundary=agrimindframe")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Pragma", "no-cache")
        self.end_headers()
        try:
            while True:
                try:
                    frame = self.state.camera_frame()
                except Exception:
                    break
                header = (
                    b"--" + boundary + b"\r\nContent-Type: image/jpeg\r\nContent-Length: "
                    + str(len(frame)).encode("ascii") + b"\r\n\r\n"
                )
                self.wfile.write(header + frame + b"\r\n")
                self.wfile.flush()
                time.sleep(0.12)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_GET(self) -> None:  # noqa: N802
        parsed = urlsplit(self.path)
        path = parsed.path
        if path == "/":
            lan_url = f"http://{get_lan_ip()}:{self.server.server_port}"
            tunnel_url = self.state.tunnel_url_getter()
            self._send_html(render_dashboard_html(lan_url, tunnel_url))
            return
        if path == "/manifest.json":
            manifest = {
                "name": "AgriMind AI",
                "short_name": "AgriMind",
                "start_url": "/",
                "display": "standalone",
                "background_color": "#050b09",
                "theme_color": "#10b981",
                "icons": [{"src": "/assets/agrimind_logo.png", "sizes": "192x192", "type": "image/png"}],
            }
            self._send(HTTPStatus.OK, manifest)
            return
        if path == "/assets/agrimind_logo.png":
            if DEFAULT_LOGO_PATH.is_file():
                self._send_png(DEFAULT_LOGO_PATH.read_bytes())
            else:
                self._send(HTTPStatus.NOT_FOUND, {"error": "logo not found"})
            return
        if path in ("/ai", "/ai.html", "/scan", "/scanner", "/upload", "/chat"):
            self._send_html(render_ai_scanner_html())
            return
        if path == "/api/whatsapp/webhook":
            query = parse_qs(parsed.query, keep_blank_values=True, max_num_fields=10)
            status_code, challenge = self.state.whatsapp.verify_challenge(query)
            self._send_raw(status_code, "text/plain; charset=utf-8", challenge.encode("utf-8"))
            return

        if not self._require_auth():
            return

        if path == "/api/camera/stream":
            self._stream_mjpeg()
            return
        if path == "/api/camera/annotated-frame":
            try:
                self._send_frame(self.state.annotated_camera_frame())
            except CameraFrameError:
                self._send(HTTPStatus.SERVICE_UNAVAILABLE, {"error": "camera frame unavailable"})
            return
        if path == "/api/esp32/config":
            self._send(HTTPStatus.OK, self.state.esp32_bridge.get_config())
            return
        if path == "/api/whatsapp/config":
            self._send(HTTPStatus.OK, self.state.whatsapp.get_public_config())
            return
        if path == "/api/whatsapp/qr-status":
            self._send(HTTPStatus.OK, self.state.wa_bridge_request("GET", "/status"))
            return
        if path == "/api/ai/config":
            self._send(
                HTTPStatus.OK,
                {
                    **self.state.openrouter.get_public_status(),
                    "siren_min_confidence": self.state.siren_gate.min_confidence,
                },
            )
            return
        if path == "/api/events":
            query = parse_qs(parsed.query, keep_blank_values=True, max_num_fields=10)
            try:
                limit = max(1, min(100, int((query.get("limit") or ["40"])[0])))
            except ValueError:
                limit = 40
            self._send(HTTPStatus.OK, {"events": self.state.journal.get_events()[:limit]})
            return
        super().do_GET()

    def do_POST(self) -> None:  # noqa: N802
        path = urlsplit(self.path).path
        if path == "/api/whatsapp/webhook":
            try:
                length = int(self.headers.get("Content-Length") or "0")
            except ValueError:
                length = 0
            if length <= 0 or length > 2 * 1024 * 1024:
                self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid webhook body length"})
                return
            raw_body = self.rfile.read(length)
            status_code, ctype, payload = self.state.whatsapp.handle_webhook_post(
                self.state,
                raw_body,
                self.headers.get("Content-Type", ""),
                self.headers.get("X-Hub-Signature-256"),
            )
            self._send_raw(status_code, ctype, payload)
            return

        if not self._require_auth():
            return
        if path == "/api/bluetooth/stop":
            self.state.bluetooth_manager.stop_playback()
            self.state.journal.record(
                event="sound_stop",
                accepted=True,
                reason="User stopped speaker playback",
                action_taken="Stopped speaker audio",
                target="speaker",
            )
            self._send(HTTPStatus.OK, {"ok": True, "stopped": True})
            return
        if path == "/api/audio/talk":
            try:
                length = int(self.headers.get("Content-Length") or "0")
            except ValueError:
                length = 0
            if length <= 0 or length > 4 * 1024 * 1024:
                self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid_audio_length"})
                return
            audio_bytes = self.rfile.read(length)
            ctype = self.headers.get("Content-Type", "audio/wav")
            res = self.state.bluetooth_manager.play_talk_bytes(audio_bytes, content_type=ctype)
            ok = bool(res.get("ok"))
            self.state.journal.record(
                event="live_voice_broadcast",
                accepted=ok,
                reason="Live Mic voice streamed from Phone/Web app" if ok else str(res.get("error", "playback_failed")),
                action_taken=f"Played live voice ({len(audio_bytes)}B) on farm speaker" if ok else "Live voice broadcast failed",
                target="live_mic",
            )
            self._send(HTTPStatus.OK if ok else HTTPStatus.BAD_GATEWAY, res)
            return
        if path == "/api/esp32/config":
            body = self._read_json()
            if body is None:
                return
            url = body.get("esp32_url", "")
            if not isinstance(url, str):
                self._send(HTTPStatus.BAD_REQUEST, {"error": "esp32_url must be a string"})
                return
            cfg = self.state.esp32_bridge.set_esp32_url(url)
            self._send(HTTPStatus.OK, cfg)
            return
        if path == "/api/whatsapp/config":
            body = self._read_json(allow_empty=True) or {}
            self._send(HTTPStatus.OK, self.state.whatsapp.update_config(body))
            return
        if path == "/api/whatsapp/command":
            body = self._read_json()
            if body is None:
                return
            text = body.get("text", "")
            sender = str(body.get("sender", "console"))
            if not isinstance(text, str):
                self._send(HTTPStatus.BAD_REQUEST, {"error": "text must be a string"})
                return
            res = self.state.whatsapp.execute_command(self.state, text, sender=sender)
            self._send(HTTPStatus.OK, res)
            return
        if path == "/api/whatsapp/qr-connect":
            self._send(HTTPStatus.OK, self.state.wa_bridge_request("POST", "/connect", {}))
            return
        if path == "/api/whatsapp/qr-disconnect":
            self._send(HTTPStatus.OK, self.state.wa_bridge_request("POST", "/disconnect", {}))
            return
        if path == "/api/whatsapp/send-alert":
            body = self._read_json(allow_empty=True) or {}
            self._send(HTTPStatus.OK, self.state.wa_bridge_request("POST", "/send", body))
            return
        if path == "/api/ai/config":
            body = self._read_json(allow_empty=True) or {}
            if "openrouter_keys" in body:
                self.state.openrouter.save_runtime_keys(body["openrouter_keys"])
            if "siren_min_confidence" in body:
                try:
                    self.state.siren_gate.set_min_confidence(float(body["siren_min_confidence"]))
                except (TypeError, ValueError):
                    self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid_siren_min_confidence"})
                    return
            self._send(
                HTTPStatus.OK,
                {
                    **self.state.openrouter.get_public_status(),
                    "siren_min_confidence": self.state.siren_gate.min_confidence,
                },
            )
            return
        if path == "/api/ai/chat":
            body = self._read_json()
            if body is None:
                return
            prompt = str(body.get("prompt") or body.get("text") or "").strip()
            language = str(body.get("language") or "hi")
            if not prompt:
                self._send(HTTPStatus.BAD_REQUEST, {"error": "prompt required"})
                return
            # Allow Alexa-style voice/chat intents to control farm OR ask OpenRouter AI
            lower = prompt.lower()
            is_direct_action = any(
                k in lower
                for k in (
                    "pump on", "motor on", "start pump", "start motor", "chalu",
                    "pump off", "motor off", "stop pump", "stop motor", "band",
                    "stop sound", "chup", "mute", "siren", "tiger", "hawk", "cannon",
                    "dhol", "bee", "alarm", "bhaag", "auto on", "auto off",
                    "scan", "camera", "photo", "leaf", "patta", "patti", "status", "halat",
                )
            )
            if is_direct_action:
                res = self.state.whatsapp.execute_command(self.state, prompt, sender="voice-ai")
                self._send(HTTPStatus.OK, {"ok": True, "mode": "command", "reply": res.get("reply", ""), "detail": res})
                return
            ai_res = self.state.answer_ai_chat(prompt, language=language)
            if ai_res.get("ok"):
                self._send(HTTPStatus.OK, ai_res)
            else:
                # Never leave voice/chat user with a broken empty reply
                st = self.state.status()
                pump = st["pump"]["state"].upper() if st["pump"]["state_known"] else "UNKNOWN"
                leaf = st.get("leaf_analysis") or {}
                leaf_note = f" Leaf: {leaf.get('health_score')}/100." if leaf.get("leaf_detected") else ""
                fallback = (
                    f"Abhi offline fallback active hai (OpenRouter key add karein AI config me). "
                    f"Live Hub: Pump {pump}, Camera objects: {', '.join(st['camera']['detections']) or 'Clear'}.{leaf_note}"
                )
                self._send(HTTPStatus.OK, {"ok": True, "mode": "offline_fallback", "reply": fallback, "ai_error": ai_res.get("error")})
            return
        if path in ("/api/ai/detect-frame", "/api/leaf/diagnose"):
            body = self._read_json(allow_empty=True, max_bytes=agrimind_pi.MAX_IMAGE_BODY_BYTES) or {}
            raw_b64 = body.get("image_base64")
            prompt = str(body.get("prompt") or "")
            language = str(body.get("language") or "hi")
            auto_deter = bool(body.get("auto_deter", True))
            if isinstance(raw_b64, str) and raw_b64:
                try:
                    image_bytes = base64.b64decode(raw_b64)
                except Exception:
                    self._send(HTTPStatus.BAD_REQUEST, {"error": "invalid_base64_image"})
                    return
            else:
                try:
                    image_bytes = self.state.camera_frame()
                except Exception:
                    self._send(HTTPStatus.BAD_REQUEST, {"error": "no_image_provided"})
                    return
            try:
                res = self.state.detect_and_read_frame(
                    image_bytes=image_bytes,
                    auto_deter=auto_deter,
                    language=language,
                    prompt=prompt,
                )
                self._send(HTTPStatus.OK, res)
            except ValueError as exc:
                self._send(HTTPStatus.BAD_REQUEST, {"error": str(exc)})
            except Exception as exc:
                self._send(HTTPStatus.INTERNAL_SERVER_ERROR, {"error": str(exc)})
            return
        super().do_POST()


def build_laptop_server(
    host: str = "0.0.0.0",
    port: int = 8080,
    *,
    token: str,
    device_id: str = "laptop-hub-01",
    frame_reader: Callable[[], bytes] | None = None,
    capture_store: SafetyHistoryStore | None = None,
    audio_manager: LaptopAudioManager | None = None,
    esp32_bridge: LaptopESP32Bridge | None = None,
    whatsapp: WhatsAppController | None = None,
    wa_bridge_url: str = "http://127.0.0.1:8095",
    enable_camera: bool = True,
    enable_watch_loops: bool = True,
    history_dir: Path | str | None = None,
    model_path: Path | str | None = None,
    tunnel_url_getter: Callable[[], str] | None = None,
) -> ThreadingHTTPServer:
    state = LaptopAgriMindState(
        token=token,
        device_id=device_id,
        frame_reader=frame_reader,
        capture_store=capture_store,
        audio_manager=audio_manager,
        esp32_bridge=esp32_bridge,
        whatsapp=whatsapp,
        wa_bridge_url=wa_bridge_url,
        enable_camera=enable_camera,
        enable_watch_loops=enable_watch_loops,
        history_dir=history_dir,
        model_path=model_path,
        tunnel_url_getter=tunnel_url_getter,
    )
    handler_cls = type("AgriMindLaptopHandler", (LaptopHandler,), {"state": state})
    return ThreadingHTTPServer((host, port), handler_cls)


def main() -> None:
    load_env_file(HUB_DIR / ".env.laptop")
    parser = argparse.ArgumentParser(description="AgriMind AI Laptop Edge Hub")
    parser.add_argument("--host", default=os.getenv("AGRIMIND_PI_HOST", "0.0.0.0"))
    parser.add_argument("--port", type=int, default=int(os.getenv("AGRIMIND_PI_PORT", "8080")))
    parser.add_argument("--no-camera", action="store_true", help="Disable live /dev/video0 thread")
    args = parser.parse_args()

    token = os.getenv("AGRIMIND_PI_TOKEN", "").strip()
    if not token:
        raise SystemExit("AGRIMIND_PI_TOKEN must be set (put it in laptop_hub/.env.laptop)")

    logging.basicConfig(
        level=os.getenv("AGRIMIND_PI_LOG_LEVEL", "INFO"),
        format="%(asctime)s %(levelname)s %(message)s",
    )

    tunnel_file = HUB_DIR / "data" / "tunnel_url.txt"

    def read_tunnel_url() -> str:
        env_u = os.getenv("AGRIMIND_TUNNEL_URL", "").strip()
        if env_u:
            return env_u
        if tunnel_file.is_file():
            return tunnel_file.read_text(encoding="utf-8").strip()
        return ""

    server = build_laptop_server(
        args.host,
        args.port,
        token=token,
        device_id=os.getenv("AGRIMIND_PI_DEVICE_ID", "laptop-hub-01"),
        enable_camera=not args.no_camera,
        tunnel_url_getter=read_tunnel_url,
    )
    lan_ip = get_lan_ip()
    logging.info("AgriMind Laptop Hub listening on http://%s:%s (and http://127.0.0.1:%s)", lan_ip, args.port, args.port)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
