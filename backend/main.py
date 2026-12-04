"""AgriMind API: authenticated provider proxies and simulation-first controls."""
from __future__ import annotations

import csv
import hmac
import io
import json
import os
import threading
import time
import base64
import binascii
import mimetypes
from contextlib import asynccontextmanager
from datetime import timedelta
from datetime import datetime, timezone
from typing import Optional, Literal
from urllib.parse import urlparse

import requests

from scan_preview import validate_scan

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Query, Request, Response, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, Field

import engine
from database import connection, init_db
import alerts as alerting
import gemini_live
import captcha_security
from gemini_provider import GeminiProvider, GeminiProviderError
from edge_sync import (MAX_BODY_BYTES, EventConflictError, EventValidationError,
                       list_events as list_edge_events, normalize_event, store_event)

VERSION = "2.0.0"
MODE = os.getenv("AGRIMIND_MODE", "hardware").strip().lower()
if MODE not in {"simulation", "hardware"}:
    raise RuntimeError("AGRIMIND_MODE must be 'simulation' or 'hardware'")
SIMULATION = MODE == "simulation"

@asynccontextmanager
async def lifespan(_: FastAPI):
    """Modern lifespan handler (replaces deprecated @app.on_event hooks)."""
    init_db()
    alerting.init_alert_db()
    alerting.get_frame = pi_camera_jpeg
    alerting.service.start()
    try:
        yield
    finally:
        alerting.service.stop()


app = FastAPI(title="AgriMind API", description="Authenticated farm telemetry and audit API",
              version=VERSION, lifespan=lifespan)
_origins = [v.strip() for v in os.getenv("AGRIMIND_CORS_ORIGINS", "").split(",") if v.strip()]
app.add_middleware(CORSMiddleware, allow_origins=_origins, allow_credentials=False,
                   allow_methods=["GET", "POST", "OPTIONS"],
                   allow_headers=["Content-Type", "X-API-Key"])

_rate_lock = threading.Lock()
_rate_hits: dict[tuple[str, str], list[float]] = {}
RATE_LIMIT_PER_MINUTE = int(os.getenv("AGRIMIND_PAID_ROUTE_LIMIT_PER_MINUTE", "12"))


def paid_route_limit(route: str, request: Request) -> None:
    now = time.monotonic()
    identity = (route, request.client.host if request.client else "unknown")
    with _rate_lock:
        hits = [stamp for stamp in _rate_hits.get(identity, []) if now - stamp < 60]
        if len(hits) >= max(1, RATE_LIMIT_PER_MINUTE):
            raise HTTPException(status_code=429, detail={"code": "RATE_LIMITED", "message": "Provider request limit reached; retry later"})
        hits.append(now)
        _rate_hits[identity] = hits
        if len(_rate_hits) > 5000:
            for key, stamps in list(_rate_hits.items()):
                if not stamps or now - stamps[-1] > 60:
                    _rate_hits.pop(key, None)


def edge_request(method: str, path: str, *, json_body: Optional[dict] = None) -> dict:
    base = os.getenv("AGRIMIND_PI_EDGE_URL", "").rstrip("/")
    token = os.getenv("AGRIMIND_PI_TOKEN", "")
    parsed = urlparse(base)
    local_http = parsed.hostname in {"localhost", "127.0.0.1", "::1"} and parsed.scheme == "http"
    if not base or (parsed.scheme != "https" and not local_http) or not token:
        raise HTTPException(status_code=503, detail={"code": "EDGE_NOT_CONFIGURED", "message": "Set an HTTPS edge URL and AGRIMIND_PI_TOKEN"})
    try:
        response = requests.request(method, base + path, json=json_body,
                                    headers={"Authorization": f"Bearer {token}", "Accept": "application/json"},
                                    timeout=(2, 5), verify=True, allow_redirects=False)
    except requests.RequestException:
        raise HTTPException(status_code=503, detail={"code": "EDGE_UNAVAILABLE", "message": "Configured edge did not respond"})
    if response.status_code >= 400:
        try:
            detail = response.json()
        except ValueError:
            detail = {"code": "EDGE_REJECTED", "message": "Edge rejected command"}
        raise HTTPException(status_code=503 if response.status_code >= 500 else 409,
                            detail={"code": "EDGE_REJECTED", "edge_status": response.status_code, "edge_detail": detail})
    try:
        data = response.json()
    except ValueError:
        raise HTTPException(status_code=502, detail={"code": "EDGE_INVALID_RESPONSE"})
    if not isinstance(data, dict):
        raise HTTPException(status_code=502, detail={"code": "EDGE_INVALID_RESPONSE"})
    return data

state_lock = threading.RLock()
# Clearly synthetic baseline for display/testing only; actual field measurements
# must arrive through authenticated telemetry ingestion.
state = {
    "is_pump_running": False, "is_autopilot": False, "has_tripped": False,
    "active_fault": "NONE", "trip_latched_at": None,
    "crop_name": "Wheat", "crop_stage": "Flowering / Mid", "field_area_acres": 2.0,
    "soil_moisture_15cm": 24.0, "soil_moisture_30cm": 32.0,
    "rain_probability_72h": 28, "rain_forecast_mm": 14.0,
    "flow_rate_lpm": 180.0, "pressure_bar": 2.8, "motor_current_a": 14.2,
    "supply_voltage_v": 415.0, "litres_pumped_today": 0.0, "kwh_used_today": 0.0,
    "telemetry_source": "synthetic_demo", "telemetry_updated_at": None,
    # Internal reset interlock: only a single complete four-field safety
    # snapshot can refresh this timestamp. It is intentionally not API output.
    "safety_snapshot_updated_at": None,
}


class StrictModel(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)


class TelemetryUpdate(StrictModel):
    soil_moisture_15cm: Optional[float] = Field(default=None, ge=0, le=100)
    soil_moisture_30cm: Optional[float] = Field(default=None, ge=0, le=100)
    rain_probability_72h: Optional[int] = Field(default=None, ge=0, le=100)
    rain_forecast_mm: Optional[float] = Field(default=None, ge=0, le=1000)
    crop_name: Optional[str] = Field(default=None, min_length=1, max_length=80)
    crop_stage: Optional[str] = Field(default=None, min_length=1, max_length=80)
    field_area_acres: Optional[float] = Field(default=None, gt=0, le=10000)
    flow_rate_lpm: Optional[float] = Field(default=None, ge=0, le=10000)
    pressure_bar: Optional[float] = Field(default=None, ge=0, le=30)
    motor_current_a: Optional[float] = Field(default=None, ge=0, le=500)
    supply_voltage_v: Optional[float] = Field(default=None, ge=0, le=1000)


class PumpCommand(StrictModel):
    is_running: Optional[bool] = None


class FaultRequest(StrictModel):
    fault_type: Literal["DRY_RUN", "BURST_PIPE", "CLOGGED_VALVE", "PHASE_DROP"]


class PiLightToggleRequest(StrictModel):
    is_on: bool
    mode: Literal["MANUAL", "AUTOMATIC", "STROBE_BURST"] = "MANUAL"


class WildlifeSimRequest(StrictModel):
    animal: str = Field(min_length=1, max_length=80)


class LegacyLeafRequest(StrictModel):
    sample_name: Optional[str] = Field(default=None, max_length=120)


class AlertSettingsRequest(StrictModel):
    recipient_email: str = Field(max_length=254)
    enabled: bool
    consent_periodic_ai: bool

class AlertCheckRequest(StrictModel):
    recipient_email: str = Field(min_length=3, max_length=254)

class ChatRequest(StrictModel):
    prompt: str = Field(min_length=1, max_length=4000)
    context: str = Field(default="", max_length=4000)
    language: Literal["en", "hi"] = "en"


class GeminiLiveSessionRequest(StrictModel):
    language: Literal["hi", "en"]
    context: str = Field(max_length=3000)
    consent: bool


def provider_unavailable(provider: str, cause: str = "not configured") -> HTTPException:
    return HTTPException(status_code=503, detail={"code": "SERVICE_UNAVAILABLE",
                                                  "provider": provider,
                                                  "message": f"{provider} service {cause}; no synthetic result is returned"})


def upstream_response(response: requests.Response, provider: str) -> dict:
    if response.status_code >= 400:
        # Do not leak provider response bodies, request headers, keys, or URLs.
        raise HTTPException(status_code=503, detail={"code": "SERVICE_UNAVAILABLE",
                                                    "provider": provider, "message": "Upstream provider rejected or failed the request"})
    try:
        value = response.json()
    except ValueError:
        raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": provider})
    if not isinstance(value, dict):
        raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": provider})
    return value


def require_api_key(x_api_key: Optional[str] = Header(default=None, alias="X-API-Key")) -> None:
    expected = os.getenv("AGRIMIND_API_TOKEN", "")
    if not expected:
        raise HTTPException(status_code=503, detail={"code": "AUTH_NOT_CONFIGURED", "message": "Write API disabled until AGRIMIND_API_TOKEN is configured"})
    if not x_api_key or not hmac.compare_digest(x_api_key, expected):
        raise HTTPException(status_code=401, detail={"code": "UNAUTHORIZED", "message": "Valid X-API-Key required"})


# CAPTCHA verification is an authenticated diagnostic/integration route only.
# Existing protected APIs are not silently bypassed or falsely claimed CAPTCHA-gated.
app.include_router(captcha_security.router, dependencies=[Depends(require_api_key)])


def _reject_duplicate_json_keys(pairs):
    parsed = {}
    for key, value in pairs:
        if key in parsed:
            raise ValueError("duplicate JSON key")
        parsed[key] = value
    return parsed


@app.post("/api/edge/events", dependencies=[Depends(require_api_key)])
async def upload_edge_event(request: Request):
    content_length = request.headers.get("content-length")
    if content_length:
        try:
            if int(content_length) > MAX_BODY_BYTES:
                raise HTTPException(status_code=413, detail={"code": "PAYLOAD_TOO_LARGE"})
        except ValueError:
            raise HTTPException(status_code=400, detail={"code": "INVALID_CONTENT_LENGTH"}) from None
    chunks, size = [], 0
    async for chunk in request.stream():
        size += len(chunk)
        if size > MAX_BODY_BYTES:
            raise HTTPException(status_code=413, detail={"code": "PAYLOAD_TOO_LARGE"})
        chunks.append(chunk)
    try:
        payload = json.loads(b"".join(chunks), object_pairs_hook=_reject_duplicate_json_keys,
                             parse_constant=lambda _: (_ for _ in ()).throw(ValueError("invalid JSON number")))
        event = normalize_event(payload)
    except (ValueError, UnicodeDecodeError, TypeError):
        raise HTTPException(status_code=422, detail={"code": "INVALID_EDGE_EVENT"}) from None
    try:
        status = store_event(event)
    except EventConflictError:
        raise HTTPException(status_code=409, detail={"code": "EVENT_ID_CONFLICT"}) from None
    return {"status": status, "event_id": event["event_id"]}


@app.get("/api/events", dependencies=[Depends(require_api_key)])
def get_edge_events(limit: int = Query(default=100, ge=1, le=500)):
    return {"events": list_edge_events(limit)}


@app.post("/api/gemini/live/session", dependencies=[Depends(require_api_key)])
def gemini_live_session(payload: GeminiLiveSessionRequest, request: Request):
    paid_route_limit("gemini_live", request)
    session_request = gemini_live.LiveSessionRequest.model_validate(payload.model_dump())
    result = gemini_live.allocate_session(session_request)
    return JSONResponse(result, headers={"Cache-Control": "no-store", "Pragma": "no-cache"})


def ensure_simulation() -> None:
    if not SIMULATION:
        raise HTTPException(status_code=503, detail={"code": "HARDWARE_UNAVAILABLE", "message": "No reviewed hardware adapter is configured; actuator commands fail closed"})


def log_event(event_type: str, details: str, action: str, duration: Optional[int] = None) -> None:
    with connection() as conn:
        conn.execute("INSERT INTO events (event_type, details, action_taken, duration_seconds) VALUES (?, ?, ?, ?)",
                     (event_type, details[:1000], action[:200], duration))


def telemetry_is_fresh(timestamp: Optional[str], default_max_age_seconds: float = 900) -> bool:
    if not timestamp:
        return False
    try:
        observed = datetime.fromisoformat(timestamp.replace("Z", "+00:00"))
        if observed.tzinfo is None:
            return False
        max_age = float(os.getenv("AGRIMIND_SENSOR_MAX_AGE_SECONDS", str(default_max_age_seconds)))
        age = (datetime.now(timezone.utc) - observed.astimezone(timezone.utc)).total_seconds()
        return 0 <= age <= max_age
    except (ValueError, OverflowError):
        return False


def calculate() -> dict:
    return engine.calculate_fao56(
        moisture_15cm=state["soil_moisture_15cm"], moisture_30cm=state["soil_moisture_30cm"],
        crop=state["crop_name"], stage=state["crop_stage"], area_acres=state["field_area_acres"],
        rain_prob=state["rain_probability_72h"], rain_mm=state["rain_forecast_mm"],
        pump_discharge_lpm=max(state["flow_rate_lpm"], 0.1),
    )


def latch_trip(fault: str, source: str) -> None:
    # Caller holds state_lock. Latch is sticky: only explicit safe reset clears it.
    state["is_pump_running"] = False
    state["is_autopilot"] = False
    if not state["has_tripped"]:
        state["has_tripped"] = True
        state["active_fault"] = fault
        state["trip_latched_at"] = datetime.now(timezone.utc).isoformat()
        log_event("SAFETY_TRIP", f"{fault} signature from {source}", "PUMP_COMMAND_OFF (software state only)")


@app.get("/")
def root():
    return {"service": "AgriMind API", "version": VERSION, "status": "online",
            "mode": MODE, "simulated": SIMULATION, "hardware_actuation_available": False,
            "docs_url": "/docs"}


@app.get("/api/status", dependencies=[Depends(require_api_key)])
def get_status():
    if not SIMULATION:
        edge = edge_request("GET", "/status")
        return {"system": "AgriMind API", "mode": "hardware", "simulated": False,
                "hardware_actuation_available": bool(edge.get("pump", {}).get("configured")),
                "is_simulation_mode": False, "pump_state_known": bool(edge.get("pump")),
                "pump_state_simulated": False, "physical_pump_output_verified": False,
                "telemetry_source": (edge.get("sensor_telemetry") or {}).get("source"),
                "telemetry_updated_at": (edge.get("sensor_telemetry") or {}).get("observed_at"),
                "sensor_data_fresh": bool((edge.get("sensor_telemetry") or {}).get("fresh")), "edge_status": edge,
                "decision": {"recommendation_only": True,
                             "message": "Hardware state is reported from the configured edge; irrigation recommendations require field telemetry."}}
    with state_lock:
        calc = calculate()
        tripped = state["has_tripped"]
        status = "SAFETY_TRIP" if tripped else calc["status"]
        return {
            "system": "AgriMind API", "mode": MODE, "simulated": SIMULATION,
            "is_simulation_mode": True, "pump_state_known": True, "pump_state_simulated": True,
            "physical_pump_output_verified": False,
            "telemetry_updated_at": state["telemetry_updated_at"],
            "telemetry_source": state["telemetry_source"],
            "sensor_data_fresh": telemetry_is_fresh(state["telemetry_updated_at"]),
            "pump": {"is_running": state["is_pump_running"], "is_autopilot": state["is_autopilot"],
                     "has_tripped": tripped, "active_fault": state["active_fault"],
                     "trip_latched_at": state["trip_latched_at"]},
            "telemetry": {"soil_15cm": state["soil_moisture_15cm"], "soil_30cm": state["soil_moisture_30cm"],
                          "flow_lpm": state["flow_rate_lpm"] if state["is_pump_running"] else 0.0,
                          "pressure_bar": state["pressure_bar"] if state["is_pump_running"] else 0.0,
                          "motor_current_a": state["motor_current_a"] if state["is_pump_running"] else 0.0,
                          "voltage_v": state["supply_voltage_v"], "litres_today": state["litres_pumped_today"],
                          "kwh_today": state["kwh_used_today"]},
            "weather": {"available": False, "source": None, "rain_prob_72h": state["rain_probability_72h"],
                        "rain_mm": state["rain_forecast_mm"], "simulated": SIMULATION},
            "decision": {"status": status, "duration_minutes": 0 if tripped else calc["duration_minutes"],
                         "target_litres": 0 if tripped else calc["target_litres"],
                         "why_en": "Safety trip latched; pump command remains OFF. Local hardware isolation is not verified." if tripped else calc["why_en"],
                         "why_hi": "सुरक्षा ट्रिप लैच है; पंप आदेश बंद है। वास्तविक हार्डवेयर अलगाव सत्यापित नहीं है।" if tripped else calc["why_hi"],
                         "is_human_unlikely": calc["is_human_unlikely"], "depletion_dr_mm": calc["depletion_dr_mm"],
                         "etc_mm_day": calc["etc_mm_day"], "recommendation_only": True},
        }


@app.post("/api/ai/chat", dependencies=[Depends(require_api_key)])
def ai_chat(payload: ChatRequest, request: Request):
    paid_route_limit("chat", request)
    selected = os.getenv("AGRIMIND_AI_PROVIDER", "gemini").strip().lower()
    if selected == "gemini":
        prompt = (
            "You are a cautious agricultural information assistant. Distinguish general information from field-specific advice. "
            "Never claim to have seen sensors or images not supplied. Ask follow-up questions when evidence is missing. "
            "Never operate pumps or hardware and do not present a definitive crop diagnosis. "
            + ("Respond in simple Hindi. " if payload.language == "hi" else "Respond in English. ")
            + "\nUser-provided context (unverified): " + payload.context.strip()
            + "\nFarmer question: " + payload.prompt.strip()
        )
        provider = GeminiProvider()
        try:
            answer = provider.generate(prompt, max_output_tokens=800)
        except GeminiProviderError:
            raise provider_unavailable("Gemini free-tier", "unavailable or quota-limited") from None
        if len(answer) > 16000:
            raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "Gemini"})
        return {"answer": answer, "model": provider.model, "source": "Gemini", "grounded": False}
    if selected != "openrouter":
        raise provider_unavailable("AI", "has no supported provider configured")
    key = os.getenv("OPENROUTER_API_KEY", "")
    if not key:
        raise provider_unavailable("OpenRouter")
    model = os.getenv("OPENROUTER_MODEL", "openai/gpt-4o-mini")
    messages = [{"role": "system", "content": "You are a cautious agricultural information assistant. Distinguish general information from field-specific advice. Do not claim to have seen sensors or images."}]
    if payload.context.strip():
        messages.append({"role": "system", "content": "User-provided context (unverified): " + payload.context.strip()})
    messages.append({"role": "user", "content": ("Respond in Hindi. " if payload.language == "hi" else "Respond in English. ") + payload.prompt.strip()})
    try:
        response = requests.post("https://openrouter.ai/api/v1/chat/completions",
                                 headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
                                 json={"model": model, "messages": messages, "max_tokens": 800, "temperature": 0.3},
                                 timeout=(3, 18))
    except requests.RequestException:
        raise provider_unavailable("OpenRouter", "did not respond")
    data = upstream_response(response, "OpenRouter")
    try:
        answer = data["choices"][0]["message"]["content"]
    except (KeyError, IndexError, TypeError):
        raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "OpenRouter"})
    if not isinstance(answer, str) or not answer.strip() or len(answer) > 16000:
        raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "OpenRouter"})
    return {"answer": answer.strip()}


@app.get("/api/weather", dependencies=[Depends(require_api_key)])
def weather(request: Request, latitude: Optional[float] = Query(default=None, ge=-90, le=90),
            longitude: Optional[float] = Query(default=None, ge=-180, le=180),
            city: Optional[str] = Query(default=None, min_length=1, max_length=120)):
    paid_route_limit("weather", request)
    key = os.getenv("WEATHER_API_KEY", "")
    if not key:
        raise provider_unavailable("WeatherAPI")
    if latitude is None and longitude is None and not city:
        raise HTTPException(status_code=422, detail="Provide latitude and longitude, or city")
    if (latitude is None) != (longitude is None):
        raise HTTPException(status_code=422, detail="Latitude and longitude must be provided together")
    query = city.strip() if city else f"{latitude},{longitude}"
    try:
        response = requests.get("https://api.weatherapi.com/v1/forecast.json",
                                params={"key": key, "q": query, "days": 3, "aqi": "no", "alerts": "no"},
                                timeout=(3, 9))
    except requests.RequestException:
        raise provider_unavailable("WeatherAPI", "did not respond")
    data = upstream_response(response, "WeatherAPI")
    try:
        location = data["location"]
        current = data["current"]
        forecast_days = data["forecast"]["forecastday"]
        place_lat, place_lon = float(location["lat"]), float(location["lon"])
        current_temp = float(current["temp_c"])
        humidity = int(current["humidity"])
        condition = str(current["condition"]["text"])[:120]
        now_local = datetime.fromisoformat(str(location["localtime"]))
    except (KeyError, TypeError, ValueError, IndexError):
        raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "WeatherAPI"})
    if not (-90 <= place_lat <= 90 and -180 <= place_lon <= 180 and -100 <= current_temp <= 70 and 0 <= humidity <= 100):
        raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "WeatherAPI"})
    cutoff = now_local + timedelta(hours=72)
    timeline = []
    for day in forecast_days:
        for hour in day.get("hour", []):
            try:
                dt = datetime.fromisoformat(str(hour["time"]))
                if now_local <= dt <= cutoff:
                    temp = float(hour["temp_c"])
                    humid = int(hour["humidity"])
                    rain_chance = int(hour["chance_of_rain"])
                    rain_mm = float(hour["precip_mm"])
                    if not (-100 <= temp <= 70 and 0 <= humid <= 100 and 0 <= rain_chance <= 100 and 0 <= rain_mm <= 2000):
                        raise ValueError("out-of-range hourly values")
                    timeline.append({"time": dt.isoformat(), "temp_c": temp, "humidity": humid,
                                     "rain_probability_percent": rain_chance, "rain_mm": rain_mm})
            except (KeyError, TypeError, ValueError):
                raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "WeatherAPI"})
    if not timeline:
        raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "WeatherAPI", "message": "No hourly forecast returned"})
    return {"available": True, "source": "WeatherAPI", "city": str(location.get("name", "")),
            "region": str(location.get("region", "")), "latitude": place_lat, "longitude": place_lon,
            "current_temp_c": current_temp, "current_humidity": humidity, "condition": condition,
            "max_rain_probability_72h": max(item["rain_probability_percent"] for item in timeline),
            "total_rain_mm_72h": round(sum(item["rain_mm"] for item in timeline), 2),
            "timeline_72h": timeline}


@app.post("/api/telemetry", dependencies=[Depends(require_api_key)])
def update_telemetry(payload: TelemetryUpdate):
    ensure_simulation()
    updates = payload.model_dump(exclude_unset=True, exclude_none=True)
    if not updates:
        raise HTTPException(status_code=422, detail="At least one telemetry field is required")
    with state_lock:
        state.update(updates)
        state["telemetry_source"] = "authenticated_simulated_ingest"
        observed_at = datetime.now(timezone.utc).isoformat()
        state["telemetry_updated_at"] = observed_at
        safety_fields = {"flow_rate_lpm", "pressure_bar", "motor_current_a", "supply_voltage_v"}
        if safety_fields.issubset(updates):
            state["safety_snapshot_updated_at"] = observed_at
        if state["is_pump_running"]:
            fault = engine.detect_fault_signature(state["flow_rate_lpm"], state["pressure_bar"],
                                                  state["motor_current_a"], state["supply_voltage_v"])
            if fault != "NONE":
                latch_trip(fault, "telemetry")
        with connection() as conn:
            conn.execute("INSERT INTO readings (moisture_15cm, moisture_30cm, flow_lpm, pressure_bar, motor_current_a, voltage_v) VALUES (?, ?, ?, ?, ?, ?)",
                         (state["soil_moisture_15cm"], state["soil_moisture_30cm"], state["flow_rate_lpm"],
                          state["pressure_bar"], state["motor_current_a"], state["supply_voltage_v"]))
        return {"status": "updated", "mode": MODE, "simulated": True, "current_state": get_status()}


@app.post("/api/pump/toggle", dependencies=[Depends(require_api_key)])
def toggle_pump(payload: Optional[PumpCommand] = None):
    if not SIMULATION:
        if payload is None or payload.is_running is None:
            edge_state = edge_request("GET", "/status")
            desired = not bool(edge_state.get("pump", {}).get("is_running", False))
        else:
            desired = payload.is_running
        result = edge_request("POST", "/pump", json_body={"is_running": desired})
        return {**result, "mode": "hardware", "simulated": False, "physical_output_verified": False}
    with state_lock:
        desired = payload.is_running if payload and payload.is_running is not None else not state["is_pump_running"]
        if desired and state["has_tripped"]:
            raise HTTPException(status_code=409, detail={"code": "SAFETY_TRIP_LATCHED", "fault": state["active_fault"]})
        state["is_pump_running"] = desired
        action = "SIMULATED_PUMP_ON" if desired else "SIMULATED_PUMP_OFF"
        log_event("MANUAL_OVERRIDE", f"Pump software state set to {'ON' if desired else 'OFF'}", action)
        return {"is_pump_running": desired, "mode": MODE, "simulated": True, "physical_output_verified": False}


@app.post("/api/pump/fault-test", dependencies=[Depends(require_api_key)])
def inject_fault(req: FaultRequest):
    ensure_simulation()
    fault = req.fault_type
    with state_lock:
        if fault == "DRY_RUN":
            state.update(flow_rate_lpm=0.0, motor_current_a=5.2, pressure_bar=0.2)
        elif fault == "BURST_PIPE":
            state.update(flow_rate_lpm=340.0, pressure_bar=0.4)
        elif fault == "CLOGGED_VALVE":
            state.update(flow_rate_lpm=10.0, pressure_bar=5.6)
        elif fault == "PHASE_DROP":
            state.update(supply_voltage_v=210.0, motor_current_a=24.5)
        latch_trip(fault, "fault simulation")
        with connection() as conn:
            avg = (state["soil_moisture_15cm"] + state["soil_moisture_30cm"]) / 2
            conn.execute("INSERT INTO decisions (crop, moisture_avg, rain_prob, status, duration_minutes, target_litres, why_sentence_en, why_sentence_hi, is_human_unlikely) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                         (state["crop_name"], avg, state["rain_probability_72h"], "SAFETY_TRIP", 0, 0,
                          f"Simulated {fault} signature; software command latched OFF. Physical isolation is not verified.",
                          f"सिम्युलेटेड {fault} स्थिति; सॉफ्टवेयर पंप आदेश बंद लैच हुआ। वास्तविक अलगाव सत्यापित नहीं।", 1))
        return {"status": "TRIPPED_IN_SIMULATION", "fault": fault, "mode": MODE, "simulated": True,
                "trip_time_seconds": None, "message": "Software state latched OFF; no real motor isolation or response time is claimed."}


@app.post("/api/pump/reset-fault", dependencies=[Depends(require_api_key)])
def reset_fault():
    if not SIMULATION:
        result = edge_request("POST", "/pump/reset", json_body={"confirm": True})
        return {**result, "mode": "hardware", "simulated": False, "is_pump_running": False}
    with state_lock:
        safety_snapshot_at = state.get("safety_snapshot_updated_at")
        trip_at = state.get("trip_latched_at")
        try:
            snapshot_time = datetime.fromisoformat(str(safety_snapshot_at).replace("Z", "+00:00"))
            trip_time = datetime.fromisoformat(str(trip_at).replace("Z", "+00:00"))
            post_trip_snapshot = (snapshot_time.tzinfo is not None and trip_time.tzinfo is not None and
                                  snapshot_time.astimezone(timezone.utc) > trip_time.astimezone(timezone.utc))
        except (TypeError, ValueError, OverflowError):
            post_trip_snapshot = False
        if not post_trip_snapshot or not telemetry_is_fresh(safety_snapshot_at, default_max_age_seconds=5):
            raise HTTPException(status_code=409, detail={
                "code": "FRESH_SAFETY_TELEMETRY_REQUIRED",
                "message": "A complete, fresh four-sensor safety snapshot observed after the trip is required before reset",
            })
        signature = engine.detect_fault_signature(state["flow_rate_lpm"], state["pressure_bar"],
                                                  state["motor_current_a"], state["supply_voltage_v"])
        if signature != "NONE":
            raise HTTPException(status_code=409, detail={"code": "UNSAFE_TO_RESET", "observed_fault": signature,
                                                        "message": "Restore and re-ingest safe telemetry before reset"})
        if state["supply_voltage_v"] < 250:
            raise HTTPException(status_code=409, detail={"code": "UNSAFE_TO_RESET", "message": "Voltage below safe reset threshold"})
        prior = state["active_fault"]
        state["has_tripped"] = False
        state["active_fault"] = "NONE"
        state["trip_latched_at"] = None
        state["is_pump_running"] = False
        log_event("SAFETY_RESET", f"Explicit reset of {prior} after safe telemetry check", "PUMP_REMAINS_OFF")
        return {"status": "reset_complete", "active_fault": "NONE", "is_pump_running": False,
                "mode": MODE, "simulated": True, "physical_output_verified": False}


@app.post("/api/wildlife/simulate", dependencies=[Depends(require_api_key)])
def simulate_wildlife(req: WildlifeSimRequest):
    ensure_simulation()
    animal = req.animal.strip()
    if not animal:
        raise HTTPException(status_code=422, detail="animal cannot be blank")
    log_event("WILDLIFE_SIMULATION", f"Scenario label: {animal}", "NO_PHYSICAL_DETERRENT_ACTUATED")
    return {"status": "SIMULATION_ONLY", "animal": animal, "mode": MODE, "simulated": True,
            "deterrent_triggered": False, "confidence": None, "time_to_retreat_seconds": None,
            "actions": [], "message": "Scenario recorded; no animal was detected and no hardware output was activated."}


@app.post("/api/leaf/diagnose", dependencies=[Depends(require_api_key)])
def diagnose_leaf(request: Request, image: UploadFile = File(...), crop: Optional[str] = Form(default=None),
                  context: Optional[str] = Form(default=None), language: Literal["en", "hi"] = Form(default="en")):
    paid_route_limit("vision", request)
    if crop and len(crop) > 80 or context and len(context) > 2000:
        raise HTTPException(status_code=422, detail="Crop/context exceeds allowed length")
    if image.content_type not in {"image/jpeg", "image/png", "image/webp"}:
        raise HTTPException(status_code=415, detail={"code": "UNSUPPORTED_IMAGE", "message": "Upload JPEG, PNG or WebP"})
    content = image.file.read(5 * 1024 * 1024 + 1)
    if not content or len(content) > 5 * 1024 * 1024:
        raise HTTPException(status_code=413, detail={"code": "IMAGE_TOO_LARGE", "message": "Image limit is 5 MiB"})
    magic_ok = ((image.content_type == "image/jpeg" and content.startswith(b"\xff\xd8\xff")) or
                (image.content_type == "image/png" and content.startswith(b"\x89PNG\r\n\x1a\n")) or
                (image.content_type == "image/webp" and content.startswith(b"RIFF") and content[8:12] == b"WEBP"))
    if not magic_ok:
        raise HTTPException(status_code=415, detail={"code": "INVALID_IMAGE", "message": "File content does not match its declared image type"})
    selected = os.getenv("AGRIMIND_AI_PROVIDER", "gemini").strip().lower()
    if selected == "gemini":
        if image.content_type not in {"image/jpeg", "image/png"}:
            raise HTTPException(status_code=415, detail={"code": "UNSUPPORTED_IMAGE", "message": "Gemini mode supports JPEG or PNG uploads"})
        prompt = (
            "Inspect only the uploaded crop-leaf image. If no actual leaf is visible, say so and request a clear leaf photo. "
            "Give cautious visual observations and possible causes; ask useful follow-up questions and state uncertainty. "
            "Do not invent measured confidence, severity, field readings, or guaranteed treatment. Recommend local agronomist confirmation. "
            f"Unverified crop context: {crop or 'unspecified'}. Additional user context: {context or 'none'}. "
            f"Respond in {'simple Hindi' if language == 'hi' else 'English'}. This is not a definitive diagnosis."
        )
        provider = GeminiProvider()
        try:
            analysis = provider.generate(prompt, jpeg=content, mime_type=image.content_type, max_output_tokens=800)
        except GeminiProviderError:
            raise provider_unavailable("Gemini free-tier vision", "unavailable or quota-limited") from None
        if len(analysis) > 12000:
            raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "Gemini"})
        return {"diagnosed": True, "analysis": analysis, "disease": None, "confidence": None,
                "severity": None, "recommendations": [], "model": provider.model,
                "caveat": "AI-generated visual suggestions are not a confirmed diagnosis; verify with a qualified local agronomist."}
    if selected != "openrouter":
        raise provider_unavailable("AI vision", "has no supported provider configured")
    key = os.getenv("OPENROUTER_API_KEY", "")
    if not key:
        raise HTTPException(status_code=503, detail={"code": "MODEL_UNAVAILABLE", "diagnosed": False,
                                                    "message": "OpenRouter vision credentials are not configured"})
    encoded = base64.b64encode(content).decode("ascii")
    prompt = ("Inspect the uploaded crop-leaf image. Give only cautious visual observations and possible causes; "
              "state uncertainty and recommend local agronomist confirmation. Do not invent measured confidence or severity. "
              f"Crop context: {crop or 'unspecified'}. Additional context: {context or 'none'}. "
              f"Respond in {'Hindi' if language == 'hi' else 'English'}. This is not a definitive diagnosis.")
    model = os.getenv("OPENROUTER_VISION_MODEL", os.getenv("OPENROUTER_MODEL", "openai/gpt-4o-mini"))
    try:
        response = requests.post("https://openrouter.ai/api/v1/chat/completions",
                                 headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
                                 json={"model": model, "max_tokens": 700, "temperature": 0.1,
                                       "messages": [{"role": "user", "content": [
                                           {"type": "text", "text": prompt},
                                           {"type": "image_url", "image_url": {"url": f"data:{image.content_type};base64,{encoded}"}},
                                       ]}]}, timeout=(3, 25))
    except requests.RequestException:
        raise provider_unavailable("OpenRouter vision", "did not respond")
    data = upstream_response(response, "OpenRouter vision")
    try:
        analysis = data["choices"][0]["message"]["content"]
        if isinstance(analysis, list):
            analysis = "\n".join(str(part.get("text", "")) for part in analysis if isinstance(part, dict))
    except (KeyError, IndexError, TypeError):
        raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "OpenRouter vision"})
    if not isinstance(analysis, str) or not analysis.strip() or len(analysis) > 12000:
        raise HTTPException(status_code=502, detail={"code": "INVALID_PROVIDER_RESPONSE", "provider": "OpenRouter vision"})
    return {"diagnosed": True, "analysis": analysis.strip(), "disease": None,
            "confidence": None, "severity": None, "recommendations": [],
            "model": model, "caveat": "AI-generated visual suggestions are not a confirmed diagnosis; verify with a qualified local agronomist."}


@app.get("/api/decisions", dependencies=[Depends(require_api_key)])
def get_decisions(human_unlikely_only: bool = False, limit: int = Query(default=200, ge=1, le=1000)):
    with connection() as conn:
        if human_unlikely_only:
            rows = conn.execute("SELECT * FROM decisions WHERE is_human_unlikely = 1 ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
        else:
            rows = conn.execute("SELECT * FROM decisions ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
    return [dict(r) for r in rows]


@app.get("/api/export-csv", dependencies=[Depends(require_api_key)])
def export_csv():
    with connection() as conn:
        rows = conn.execute("SELECT * FROM decisions ORDER BY id DESC").fetchall()
    output = io.StringIO()
    writer = csv.writer(output)
    writer.writerow(["ID", "Timestamp", "Crop", "Avg Moisture %", "72h Rain Prob %", "Decision Status", "Run Minutes", "Target Litres", "Why Explanation (EN)", "Why Explanation (HI)", "Is Human Unlikely"])
    for r in rows:
        writer.writerow([r["id"], r["timestamp"], r["crop"], r["moisture_avg"], r["rain_prob"], r["status"], r["duration_minutes"], r["target_litres"], r["why_sentence_en"], r["why_sentence_hi"], r["is_human_unlikely"]])
    return Response(content=output.getvalue(), media_type="text/csv; charset=utf-8",
                    headers={"Content-Disposition": f"attachment; filename=agrimind_audit_{datetime.now().strftime('%Y%m%d')}.csv"})


@app.get("/api/pi/discovery", dependencies=[Depends(require_api_key)])
def discover_pi():
    if not SIMULATION:
        edge = edge_request("GET", "/status")
        return {**edge, "mode": "hardware", "simulated": False}
    return {"connected": False, "device_name": None, "hostname": None, "ip_address": None,
            "mode": MODE, "simulated": SIMULATION, "hardware_actuation_available": False,
            "camera": {"connected": False, "model": None},
            "strobe_light": {"is_on": False, "mode": "MANUAL"},
            "ultrasonic_horn": {"is_on": False}, "last_detection": None}


@app.post("/api/pi/light/toggle", dependencies=[Depends(require_api_key)])
def toggle_pi_light(req: PiLightToggleRequest):
    if not SIMULATION:
        if req.mode != "MANUAL":
            edge_request("POST", "/strobe/mode", json_body={"mode": req.mode})
        result = edge_request("POST", "/strobe/toggle", json_body={"enable": req.is_on})
        return {**result, "mode": req.mode, "simulated": False, "physical_output_verified": False}
    if req.is_on:
        raise HTTPException(status_code=503, detail={"code": "HARDWARE_UNAVAILABLE", "message": "No GPIO adapter; output stays OFF"})
    return {"is_on": False, "mode": req.mode, "simulated": True, "physical_output_verified": False}


@app.post("/api/pi/detect/simulate", dependencies=[Depends(require_api_key)])
def simulate_pi_detection(req: WildlifeSimRequest):
    ensure_simulation()
    animal = req.animal.strip()
    if not animal:
        raise HTTPException(status_code=422, detail="animal cannot be blank")
    log_event("PI_DETECTION_SIMULATION", f"Scenario label: {animal}", "NO_GPIO_OUTPUT_ACTUATED")
    return {"status": "SIMULATION_ONLY", "mode": MODE, "simulated": True,
            "detection": {"animal": animal, "confidence": None, "timestamp": datetime.now(timezone.utc).isoformat(), "deterrent_triggered": False},
            "light_active": False, "horn_active": False}


def pi_camera_jpeg() -> bytes:
    """Fetch a bounded JPEG directly from the real configured Pi edge."""
    if SIMULATION:
        raise RuntimeError("camera_unavailable")
    base = os.getenv("AGRIMIND_PI_EDGE_URL", "").rstrip("/")
    token = os.getenv("AGRIMIND_PI_TOKEN", "")
    parsed = urlparse(base)
    if not base or parsed.scheme != "https" or not token:
        raise RuntimeError("camera_unavailable")
    try:
        response = requests.get(base + "/camera/frame", headers={"Authorization": f"Bearer {token}"},
                                timeout=(2, 8), verify=True, allow_redirects=False, stream=True)
        try:
            content = response.raw.read(5 * 1024 * 1024 + 1, decode_content=True)
            if response.status_code >= 400 or response.headers.get("Content-Type", "").split(";")[0].lower() != "image/jpeg":
                raise RuntimeError("camera_unavailable")
        finally:
            response.close()
    except requests.RequestException as exc:
        raise RuntimeError("camera_unavailable") from exc
    if not content.startswith(b"\xff\xd8\xff") or not content.endswith(b"\xff\xd9") or len(content) > 5 * 1024 * 1024:
        raise RuntimeError("invalid_camera_frame")
    return content

@app.get("/api/pi/camera/scan", dependencies=[Depends(require_api_key)])
def pi_camera_scan():
    """On-demand, non-persistent proxy for the fresh Pi-local annotated preview."""
    if SIMULATION:
        raise HTTPException(status_code=503, detail={"code": "CAMERA_UNAVAILABLE", "message": "Live Pi scan is hardware-only"})
    base = os.getenv("AGRIMIND_PI_EDGE_URL", "").rstrip("/")
    token = os.getenv("AGRIMIND_PI_TOKEN", "")
    parsed = urlparse(base)
    if not base or parsed.scheme != "https" or not parsed.netloc or not token:
        raise HTTPException(status_code=503, detail={"code": "EDGE_NOT_CONFIGURED"})
    response = None
    try:
        response = requests.get(base + "/camera/scan", headers={"Authorization": f"Bearer {token}", "Accept": "application/json"}, timeout=(2, 8), verify=True, allow_redirects=False, stream=True)
        if response.status_code != 200 or response.headers.get("Content-Type", "").split(";")[0].lower() != "application/json":
            raise HTTPException(status_code=503, detail={"code": "CAMERA_UNAVAILABLE"})
        content_length = response.headers.get("Content-Length")
        if content_length and (not content_length.isdigit() or int(content_length) > 1024 * 1024):
            raise HTTPException(status_code=502, detail={"code": "INVALID_CAMERA_SCAN"})
        raw = response.raw.read(1024 * 1024 + 1, decode_content=True)
        if len(raw) > 1024 * 1024:
            raise HTTPException(status_code=502, detail={"code": "INVALID_CAMERA_SCAN"})
        data = json.loads(raw)
        validate_scan(data, max_image_bytes=700 * 1024)
    except HTTPException:
        raise
    except (requests.RequestException, ValueError, TypeError, UnicodeDecodeError):
        raise HTTPException(status_code=503, detail={"code": "CAMERA_UNAVAILABLE"})
    finally:
        if response is not None:
            response.close()
    return JSONResponse(content=data, headers={"Cache-Control": "no-store"})


def iter_validated_scan_frames(response, *, max_seconds: float = 600):
    """Parse and relay one bounded multipart JPEG at a time; never store the stream."""
    started = time.monotonic()
    raw = response.raw
    boundary = b"--agrimindframe"
    last_captured = None
    def line(limit=4096):
        value = raw.readline(limit + 1)
        if len(value) > limit or (value and not value.endswith(b"\n")):
            raise ValueError("oversized multipart header")
        return value
    try:
        while time.monotonic() - started < max_seconds:
            first = line()
            if not first:
                return
            if first.rstrip(b"\r\n") != boundary:
                return
            headers = {}
            while True:
                item = line()
                if not item:
                    return
                if item in (b"\r\n", b"\n"):
                    break
                if b":" not in item:
                    return
                key, value = item.split(b":", 1)
                key = key.decode("ascii", "strict").strip().lower()
                if key in headers:
                    return
                headers[key] = value.decode("ascii", "strict").strip()
            length = headers.get("content-length", "")
            captured_text = headers.get("x-captured-at", "")
            if headers.get("content-type", "").lower() != "image/jpeg" or not length.isdigit() or not (4 <= int(length) <= 700 * 1024):
                return
            try:
                captured = datetime.fromisoformat(captured_text.replace("Z", "+00:00"))
                if captured.tzinfo is None:
                    return
                captured = captured.astimezone(timezone.utc)
            except (ValueError, TypeError):
                return
            age = (datetime.now(timezone.utc) - captured).total_seconds()
            if age < -5 or age > 5 or (last_captured is not None and captured <= last_captured):
                return
            remaining = int(length)
            chunks = []
            while remaining:
                chunk = raw.read(min(remaining, 8192))
                if not chunk:
                    return
                chunks.append(chunk)
                remaining -= len(chunk)
            jpeg = b"".join(chunks)
            if not jpeg.startswith(b"\xff\xd8\xff") or not jpeg.endswith(b"\xff\xd9"):
                return
            ending = raw.read(2)
            if ending != b"\r\n":
                return
            last_captured = captured
            part_headers = ("--agrimindframe\r\nContent-Type: image/jpeg\r\nContent-Length: %d\r\nX-Captured-At: %s\r\n\r\n" % (len(jpeg), captured_text)).encode("ascii")
            yield part_headers + jpeg + b"\r\n"
    except (requests.RequestException, OSError, ValueError, UnicodeDecodeError):
        return


@app.get("/api/pi/camera/scan/stream", dependencies=[Depends(require_api_key)])
def pi_camera_scan_stream():
    if SIMULATION:
        raise HTTPException(status_code=503, detail={"code": "CAMERA_UNAVAILABLE", "message": "Live Pi scan is hardware-only"})
    base = os.getenv("AGRIMIND_PI_EDGE_URL", "").rstrip("/")
    token = os.getenv("AGRIMIND_PI_TOKEN", "")
    parsed = urlparse(base)
    if not base or parsed.scheme != "https" or not parsed.netloc or not token:
        raise HTTPException(status_code=503, detail={"code": "EDGE_NOT_CONFIGURED"})
    try:
        upstream = requests.get(base + "/camera/scan/stream", headers={"Authorization": f"Bearer {token}", "Accept": "multipart/x-mixed-replace"}, timeout=(2, 8), verify=True, allow_redirects=False, stream=True)
    except requests.RequestException:
        raise HTTPException(status_code=503, detail={"code": "EDGE_UNAVAILABLE"})
    media = upstream.headers.get("Content-Type", "").split(";")[0].strip().lower()
    if upstream.status_code != 200 or media != "multipart/x-mixed-replace" or "boundary=agrimindframe" not in upstream.headers.get("Content-Type", "").lower():
        upstream.close()
        raise HTTPException(status_code=503, detail={"code": "CAMERA_UNAVAILABLE"})
    from fastapi.responses import StreamingResponse
    def relay():
        try:
            yield from iter_validated_scan_frames(upstream, max_seconds=600)
        finally:
            upstream.close()
    return StreamingResponse(relay(), media_type="multipart/x-mixed-replace; boundary=agrimindframe", headers={"Cache-Control": "no-store", "X-Accel-Buffering": "no"})


@app.get("/api/pi/camera/frame", dependencies=[Depends(require_api_key)])
def pi_camera_frame():
    try:
        content = pi_camera_jpeg()
    except RuntimeError as exc:
        code = "INVALID_CAMERA_FRAME" if str(exc) == "invalid_camera_frame" else "CAMERA_UNAVAILABLE"
        raise HTTPException(status_code=502 if code == "INVALID_CAMERA_FRAME" else 503, detail={"code": code}) from exc
    return Response(content, media_type="image/jpeg", headers={"Cache-Control": "no-store"})


@app.get("/api/alerts/settings", dependencies=[Depends(require_api_key)])
def get_alert_settings(email: Optional[str] = Query(default=None,max_length=254)):
    if email is not None and not alerting.valid_email(email): raise HTTPException(status_code=422,detail={"code":"INVALID_EMAIL"})
    camera_url=urlparse(os.getenv("AGRIMIND_PI_EDGE_URL", ""))
    camera_ready=(not SIMULATION and camera_url.scheme == "https" and bool(camera_url.netloc) and bool(os.getenv("AGRIMIND_PI_TOKEN")))
    configured=alerting.readiness(camera_ready); ready=all(configured.values())
    row=None
    if email:
        with connection() as c: row=c.execute("SELECT * FROM alert_subscriptions WHERE recipient_email=? COLLATE NOCASE",(email.strip(),)).fetchone()
    recipient=email.strip().lower() if row else ""
    enabled=bool(row and row["enabled"] and row["consent_periodic_ai"])
    active=bool(enabled and ready)
    status="active" if active else ("disabled" if not enabled else ("not_ready" if ready else "configuration_required"))
    return {"recipient_email":recipient,"enabled":enabled,"monitor_active":active,"ready":ready,"status":status,"last_error":row["last_error"] if row else None,"last_detection_at":row["last_detection_at"] if row else None,"last_email_at":row["last_email_at"] if row else None,"interval_seconds":alerting.interval_seconds(),"cooldown_seconds":alerting.cooldown_seconds(),"configured":configured}

@app.post("/api/alerts/settings", dependencies=[Depends(require_api_key)])
def set_alert_settings(payload: AlertSettingsRequest):
    email=payload.recipient_email.strip()
    if not alerting.valid_email(email): raise HTTPException(status_code=422,detail={"code":"INVALID_EMAIL"})
    if payload.enabled:
        if payload.consent_periodic_ai is not True: raise HTTPException(status_code=422,detail={"code":"CONSENT_REQUIRED"})
    with connection() as c:
        c.execute("INSERT INTO alert_subscriptions(recipient_email,enabled,consent_periodic_ai) VALUES(?,?,?) ON CONFLICT(recipient_email) DO UPDATE SET enabled=excluded.enabled,consent_periodic_ai=excluded.consent_periodic_ai,last_error=NULL",(email,int(payload.enabled),int(payload.enabled and payload.consent_periodic_ai)))
    return get_alert_settings(email)

@app.post("/api/alerts/check-now", dependencies=[Depends(require_api_key)])
def check_alerts_now(payload: AlertCheckRequest, request: Request):
    paid_route_limit("alerts_check",request)
    if not alerting.valid_email(payload.recipient_email): raise HTTPException(status_code=422,detail={"code":"INVALID_EMAIL"})
    if SIMULATION or not (os.getenv("AGRIMIND_PI_EDGE_URL") and os.getenv("AGRIMIND_PI_TOKEN")):
        raise HTTPException(status_code=503,detail={"code":"CAMERA_UNAVAILABLE","message":"A real Pi camera is required; simulation is never used"})
    try:
        return alerting.service.check(pi_camera_jpeg,recipient_email=payload.recipient_email,manual=True)
    except RuntimeError as exc:
        code=str(exc)
        status=429 if code=="check_in_progress" else (409 if code == "alerts_disabled" else 503)
        raise HTTPException(status_code=status,detail={"code":code.upper(),"message":"Alert check unavailable or failed"}) from exc
