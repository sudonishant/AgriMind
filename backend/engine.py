"""Conservative irrigation calculation and sensor-signature detection.

Moisture inputs are volumetric percentages. The configured 300 mm effective root
zone converts one percentage point of volumetric water deficit to 3 mm water.
Calculated volumes are gross applied litres (net root-zone requirement divided
by application efficiency); they are recommendations, never actuator commands.
"""

from __future__ import annotations

LITRES_PER_MM_ACRE = 4046.8564224
ROOT_ZONE_MM = 300.0
FIELD_CAPACITY_VWC_PCT = 42.0
REFILL_TARGET_VWC_PCT = 35.0
APPLICATION_EFFICIENCY = 0.75


def get_kc(crop: str, stage: str) -> float:
    stage_lower = stage.lower()
    if "flower" in stage_lower or "mid" in stage_lower:
        return 1.15
    if "initial" in stage_lower:
        return 0.50
    if "vegetative" in stage_lower:
        return 0.85
    if "maturity" in stage_lower or "late" in stage_lower:
        return 0.65
    return 0.80


def calculate_fao56(
    moisture_15cm: float,
    moisture_30cm: float,
    crop: str = "Wheat (गेहूं)",
    stage: str = "Flowering / Mid",
    area_acres: float = 2.0,
    rain_prob: int = 25,
    rain_mm: float = 12.0,
    pump_discharge_lpm: float = 180.0,
    application_efficiency: float = APPLICATION_EFFICIENCY,
) -> dict:
    values = (moisture_15cm, moisture_30cm, area_acres, rain_mm,
              pump_discharge_lpm, application_efficiency)
    if any(not isinstance(v, (int, float)) or not __import__("math").isfinite(v) for v in values):
        raise ValueError("Calculation inputs must be finite numbers")
    if not (0 <= moisture_15cm <= 100 and 0 <= moisture_30cm <= 100):
        raise ValueError("Soil moisture must be between 0 and 100 percent")
    if area_acres <= 0 or pump_discharge_lpm <= 0 or not (0 < application_efficiency <= 1):
        raise ValueError("Area, flow and application efficiency must be positive and bounded")
    if not (0 <= rain_prob <= 100 and rain_mm >= 0):
        raise ValueError("Rain inputs are outside their valid range")

    avg_moisture = (moisture_15cm + moisture_30cm) / 2.0
    depletion_dr = max(0.0, (FIELD_CAPACITY_VWC_PCT - avg_moisture) / 100.0 * ROOT_ZONE_MM)
    etc = round(4.2 * get_kc(crop, stage), 2)
    common = {"depletion_dr_mm": round(depletion_dr, 1), "etc_mm_day": etc}

    if rain_prob >= 60 and rain_mm >= 8.0:
        saved_litres = round(max(0.0, REFILL_TARGET_VWC_PCT - avg_moisture) / 100 * ROOT_ZONE_MM * area_acres * LITRES_PER_MM_ACRE / application_efficiency)
        return {
            **common, "status": "HOLD_RAIN", "target_litres": 0,
            "duration_minutes": 0,
            "why_en": f"Rain forecast {rain_mm:g} mm at {rain_prob}% probability within 72h; irrigation recommendation held. Potentially avoided gross application is about {saved_litres:,} L.",
            "why_hi": f"72 घंटे में {rain_mm:g} मिमी बारिश की {rain_prob}% संभावना है; सिंचाई की सिफारिश रोकी गई। संभावित बचत लगभग {saved_litres:,} लीटर।",
            "is_human_unlikely": True,
        }

    if avg_moisture >= REFILL_TARGET_VWC_PCT:
        return {
            **common, "status": "SKIP_OPTIMAL", "target_litres": 0,
            "duration_minutes": 0,
            "why_en": f"Mean measured root-zone moisture is {avg_moisture:.1f}% (at/above the {REFILL_TARGET_VWC_PCT:g}% refill trigger); no irrigation is recommended.",
            "why_hi": f"जड़ क्षेत्र की औसत मापी नमी {avg_moisture:.1f}% है, जो {REFILL_TARGET_VWC_PCT:g}% सीमा से अधिक है; सिंचाई की सिफारिश नहीं है।",
            "is_human_unlikely": True,
        }

    net_depth_mm = (REFILL_TARGET_VWC_PCT - avg_moisture) / 100.0 * ROOT_ZONE_MM
    gross_litres = net_depth_mm * area_acres * LITRES_PER_MM_ACRE / application_efficiency
    duration = int(__import__("math").ceil(gross_litres / pump_discharge_lpm))
    return {
        **common, "status": "IRRIGATE", "target_litres": int(round(gross_litres)),
        "net_depth_mm": round(net_depth_mm, 2),
        "application_efficiency": application_efficiency,
        "duration_minutes": duration,
        "why_en": f"Measured mean moisture is {avg_moisture:.1f}%; reaching the {REFILL_TARGET_VWC_PCT:g}% refill target over a {ROOT_ZONE_MM:.0f} mm root zone needs {net_depth_mm:.1f} mm net water. At {application_efficiency:.0%} efficiency, recommend {gross_litres:,.0f} L gross ({duration} min at {pump_discharge_lpm:g} L/min). This is a recommendation, not an automatic command.",
        "why_hi": f"औसत मापी नमी {avg_moisture:.1f}% है; {ROOT_ZONE_MM:.0f} मिमी जड़ क्षेत्र को {REFILL_TARGET_VWC_PCT:g}% तक लाने के लिए {net_depth_mm:.1f} मिमी शुद्ध पानी चाहिए। {application_efficiency:.0%} दक्षता पर {gross_litres:,.0f} लीटर ({pump_discharge_lpm:g} लीटर/मिनट पर {duration} मिनट) की सिफारिश है। यह स्वचालित पंप आदेश नहीं है।",
        "is_human_unlikely": False,
    }


def detect_fault_signature(flow_lpm: float, pressure_bar: float, current_a: float, voltage_v: float) -> str:
    """Conservative heuristic signature; production trip timing is not guaranteed here."""
    if voltage_v < 250:
        return "PHASE_DROP"
    if current_a < 7.0 and flow_lpm <= 10.0:
        return "DRY_RUN"
    if flow_lpm > 280.0 and pressure_bar < 0.8:
        return "BURST_PIPE"
    if pressure_bar > 4.5 and flow_lpm < 30.0:
        return "CLOGGED_VALVE"
    return "NONE"
