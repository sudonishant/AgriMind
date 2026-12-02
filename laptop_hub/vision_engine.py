"""Enhanced OpenCV + Full 80-Class YOLOX + Leaf Disease Analyzer + 70-80% Siren Gate."""
from __future__ import annotations

import logging
import os
import threading
import time
from typing import Any

try:
    import cv2
    import numpy as np
except Exception:  # pragma: no cover
    cv2 = None
    np = None

COCO_80_CLASSES: tuple[str, ...] = (
    "person", "bicycle", "car", "motorcycle", "airplane", "bus", "train", "truck",
    "boat", "traffic light", "fire hydrant", "stop sign", "parking meter", "bench",
    "bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra",
    "giraffe", "backpack", "umbrella", "handbag", "tie", "suitcase", "frisbee",
    "skis", "snowboard", "sports ball", "kite", "baseball bat", "baseball glove",
    "skateboard", "surfboard", "tennis racket", "bottle", "wine glass", "cup",
    "fork", "knife", "spoon", "bowl", "banana", "apple", "sandwich", "orange",
    "broccoli", "carrot", "hot dog", "pizza", "donut", "cake", "chair", "couch",
    "potted plant", "bed", "dining table", "toilet", "tv", "laptop", "mouse",
    "remote", "keyboard", "cell phone", "microwave", "oven", "toaster", "sink",
    "refrigerator", "book", "clock", "vase", "scissors", "teddy bear", "hair drier",
    "toothbrush",
)

THREAT_ANIMALS = {
    "bird", "cat", "dog", "horse", "sheep", "cow",
    "elephant", "bear", "zebra", "giraffe",
}
PLANT_PRODUCE_CLASSES = {
    "potted plant", "broccoli", "apple", "banana", "orange", "carrot",
}


def clamp_siren_threshold(value: float) -> float:
    """Keep auto-siren confidence gate inside strict 70%-85% band (default 72%)."""
    return round(max(0.70, min(0.85, float(value))), 2)


def enhance_frame_for_cv(frame: Any) -> Any:
    """Improve low-light / shadowed frames subtly via CLAHE before YOLOX inference."""
    if cv2 is None or np is None or frame is None:
        return frame
    try:
        hsv = cv2.cvtColor(frame, cv2.COLOR_BGR2HSV)
        mean_v = float(np.mean(hsv[:, :, 2]))
        if mean_v < 95.0:
            lab = cv2.cvtColor(frame, cv2.COLOR_BGR2LAB)
            l_ch, a_ch, b_ch = cv2.split(lab)
            clahe = cv2.createCLAHE(clipLimit=2.2, tileGridSize=(8, 8))
            l_eq = clahe.apply(l_ch)
            return cv2.cvtColor(cv2.merge((l_eq, a_ch, b_ch)), cv2.COLOR_LAB2BGR)
    except Exception:
        pass
    return frame


def classify_coco_kind(label: str) -> str:
    if label == "person":
        return "human"
    if label in THREAT_ANIMALS:
        return "animal"
    if label in PLANT_PRODUCE_CLASSES:
        return "plant"
    return "object"


def analyze_leaf_health(frame_bgr: Any, detections: list[dict[str, Any]] | None = None) -> dict[str, Any]:
    """Inspect leaf/plant color health in HSV space (chlorophyll vs yellowing vs brown blight spots)."""
    if cv2 is None or np is None or frame_bgr is None or getattr(frame_bgr, "size", 0) == 0:
        return {
            "leaf_detected": False,
            "foliage_coverage_pct": 0.0,
            "healthy_green_pct": 0.0,
            "chlorosis_yellow_pct": 0.0,
            "lesion_brown_pct": 0.0,
            "health_score": None,
            "status": "unavailable",
            "diagnosis_en": "Camera frame unavailable for leaf inspection.",
            "diagnosis_hi": "पत्ती की जाँच के लिए कैमरा फ़्रेम उपलब्ध नहीं है।",
            "roi_box": None,
        }

    h, w = frame_bgr.shape[:2]
    roi = frame_bgr
    roi_box: list[int] | None = None

    plant_boxes = [d for d in (detections or []) if d.get("label") in PLANT_PRODUCE_CLASSES and d.get("bbox")]
    if plant_boxes:
        x1, y1, x2, y2 = plant_boxes[0]["bbox"]
        x1, y1 = max(0, int(x1)), max(0, int(y1))
        x2, y2 = min(w, int(x2)), min(h, int(y2))
        if x2 - x1 >= 24 and y2 - y1 >= 24:
            roi = frame_bgr[y1:y2, x1:x2]
            roi_box = [x1, y1, x2, y2]

    hsv = cv2.cvtColor(roi, cv2.COLOR_BGR2HSV)
    # Require true saturated foliage green (avoids false positives on indoor beige/grey walls)
    green_mask = cv2.inRange(hsv, np.array([34, 52, 40]), np.array([92, 255, 255]))
    # Chlorosis / yellowing mask
    yellow_mask = cv2.inRange(hsv, np.array([17, 55, 50]), np.array([34, 255, 255]))
    # Brown/necrotic/blight lesions inside/near leaf
    brown_mask = cv2.inRange(hsv, np.array([4, 45, 20]), np.array([17, 235, 175]))

    kernel = np.ones((7, 7), np.uint8)
    green_area = int(cv2.countNonZero(green_mask))
    total_px = max(1, int(roi.shape[0] * roi.shape[1]))
    green_cov_pct = (green_area * 100.0) / total_px

    if green_cov_pct < 7.5 and not plant_boxes:
        return {
            "leaf_detected": False,
            "foliage_coverage_pct": round(green_cov_pct, 1),
            "healthy_green_pct": 0.0,
            "chlorosis_yellow_pct": 0.0,
            "lesion_brown_pct": 0.0,
            "health_score": None,
            "status": "no_leaf_in_frame",
            "diagnosis_en": "No clear leaf/plant foliage visible. Hold leaf closer in bright light.",
            "diagnosis_hi": "कैमरे में पत्ती साफ़ नहीं दिख रही। पत्ती को रोशनी में कैमरे के पास लाएँ।",
            "roi_box": roi_box,
        }

    # Restrict yellow/brown checks to the neighborhood of green foliage so wall/soil background isn't miscounted
    leaf_halo = cv2.dilate(green_mask, kernel, iterations=4)
    yellow_on_leaf = int(cv2.countNonZero(cv2.bitwise_and(yellow_mask, leaf_halo)))
    brown_on_leaf = int(cv2.countNonZero(cv2.bitwise_and(brown_mask, leaf_halo)))

    tissue_total = max(1, green_area + yellow_on_leaf + brown_on_leaf)
    healthy_pct = round((green_area * 100.0) / tissue_total, 1)
    yellow_pct = round((yellow_on_leaf * 100.0) / tissue_total, 1)
    brown_pct = round((brown_on_leaf * 100.0) / tissue_total, 1)
    foliage_cov = round(min(100.0, (tissue_total * 100.0) / total_px), 1)

    health_score = int(max(0, min(100, round(healthy_pct - (yellow_pct * 0.45) - (brown_pct * 1.15)))))

    if brown_pct >= 12.0 or health_score < 55:
        status = "blight_or_spot_risk"
        diag_en = (
            f"Leaf Spot/Blight Risk ({health_score}/100): {brown_pct}% dark/brown spots, "
            f"{yellow_pct}% yellowing. Inspect underside for pests or fungal blight."
        )
        diag_hi = (
            f"पत्ती में धब्बे/झुलसा (Blight) का संकेत (स्कोर {health_score}/100): "
            f"{brown_pct}% भूरे धब्बे व {yellow_pct}% पीलापन। कीट/फफूंद की जाँच करें।"
        )
    elif yellow_pct >= 14.0 or health_score < 78:
        status = "mild_yellowing_stress"
        diag_en = (
            f"Mild Yellowing / Chlorosis ({health_score}/100): {yellow_pct}% yellow areas, "
            f"{healthy_pct}% healthy green. Check soil moisture and nitrogen balance."
        )
        diag_hi = (
            f"पत्ती में हल्का पीलापन (स्कोर {health_score}/100): {yellow_pct}% पीला भाग, "
            f"{healthy_pct}% हरा भाग। मिट्टी की नमी व पोषण जांचें।"
        )
    else:
        status = "healthy"
        diag_en = (
            f"Healthy Leaf ({health_score}/100): {healthy_pct}% rich green foliage "
            f"(coverage {foliage_cov}%)."
        )
        diag_hi = (
            f"स्वस्थ पत्ती (स्कोर {health_score}/100): {healthy_pct}% हरी-भरी पत्तियाँ "
            f"(फ़्रेम कवरेज {foliage_cov}%)।"
        )

    return {
        "leaf_detected": True,
        "foliage_coverage_pct": foliage_cov,
        "healthy_green_pct": healthy_pct,
        "chlorosis_yellow_pct": yellow_pct,
        "lesion_brown_pct": brown_pct,
        "health_score": health_score,
        "status": status,
        "diagnosis_en": diag_en,
        "diagnosis_hi": diag_hi,
        "roi_box": roi_box,
    }


def _suppress_overlapping_classes(detections: list[dict[str, Any]], iou_thresh: float = 0.62) -> list[dict[str, Any]]:
    """Drop lower-confidence duplicate labels overlapping the same object/animal (e.g. cat+dog)."""
    if len(detections) <= 1:
        return detections
    ordered = sorted(detections, key=lambda d: float(d.get("confidence", 0.0)), reverse=True)
    kept: list[dict[str, Any]] = []
    for cand in ordered:
        ax1, ay1, ax2, ay2 = cand["bbox"]
        a_area = max(1, (ax2 - ax1) * (ay2 - ay1))
        duplicate = False
        for prev in kept:
            # Suppress same-group overlaps (especially animals confused as cat/dog/sheep)
            same_group = cand.get("kind") == prev.get("kind") or (
                cand.get("kind") == "animal" and prev.get("kind") == "animal"
            )
            if not same_group:
                continue
            bx1, by1, bx2, by2 = prev["bbox"]
            ix1, iy1 = max(ax1, bx1), max(ay1, by1)
            ix2, iy2 = min(ax2, bx2), min(ay2, by2)
            if ix2 > ix1 and iy2 > iy1:
                inter = (ix2 - ix1) * (iy2 - iy1)
                b_area = max(1, (bx2 - bx1) * (by2 - by1))
                iou = inter / float(a_area + b_area - inter)
                if iou >= iou_thresh:
                    duplicate = True
                    break
        if not duplicate:
            kept.append(cand)
    return kept


def detect_all_coco_objects(
    net: Any,
    frame: Any,
    decode_fn: Any,
    preprocess_fn: Any,
    nms_fn: Any,
    *,
    object_threshold: float = 0.42,
    input_size: int = 416,
) -> list[dict[str, Any]]:
    """Run enhanced 80-class YOLOX (Nano 416 or S 640) inference (humans, animals, plants, objects)."""
    if net is None or cv2 is None or np is None or frame is None:
        return []
    proc = enhance_frame_for_cv(frame)
    blob, ratio = preprocess_fn(proc, size=input_size)
    net.setInput(blob)
    raw = net.forward()
    pred = decode_fn(raw, size=input_size)
    box = pred[:, :4]
    scores = pred[:, 4:5] * pred[:, 5:]
    xyxy = np.empty_like(box)
    xyxy[:, 0:2] = box[:, 0:2] - box[:, 2:4] / 2
    xyxy[:, 2:4] = box[:, 0:2] + box[:, 2:4] / 2
    xyxy /= ratio

    h, w = frame.shape[:2]
    output: list[dict[str, Any]] = []
    for clsid in np.unique(np.where(scores >= object_threshold)[1]):
        cls_int = int(clsid)
        if cls_int >= len(COCO_80_CLASSES):
            continue
        inds = np.where(scores[:, cls_int] >= object_threshold)[0]
        for i in nms_fn(xyxy[inds], scores[inds, cls_int]):
            idx = int(inds[i])
            lbl = COCO_80_CLASSES[cls_int]
            conf = float(scores[idx, cls_int])
            x1, y1, x2, y2 = xyxy[idx]
            x1 = int(np.clip(np.floor(x1), 0, w - 1))
            y1 = int(np.clip(np.floor(y1), 0, h - 1))
            x2 = int(np.clip(np.ceil(x2), 0, w))
            y2 = int(np.clip(np.ceil(y2), 0, h))
            if x2 > x1 and y2 > y1:
                kind = classify_coco_kind(lbl)
                output.append({
                    "label": lbl,
                    "confidence": round(conf, 4),
                    "kind": kind,
                    "is_threat": kind in ("human", "animal"),
                    "bbox": [x1, y1, x2, y2],
                })
    output = _suppress_overlapping_classes(output)
    output.sort(key=lambda d: (0 if d["is_threat"] else 1, -d["confidence"]))
    return output


class ThreatConfirmationGate:
    """Requires 70%-80%+ confidence confirmation before blaring automated siren."""

    def __init__(
        self,
        *,
        min_confidence: float | None = None,
        instant_confidence: float = 0.80,
        confirm_hits: int = 2,
        window_seconds: float = 6.0,
    ) -> None:
        env_conf = os.getenv("AGRIMIND_SIREN_MIN_CONFIDENCE", "0.72")
        self.min_confidence = clamp_siren_threshold(
            min_confidence if min_confidence is not None else float(env_conf)
        )
        self.instant_confidence = max(self.min_confidence, float(instant_confidence))
        self.confirm_hits = max(1, int(confirm_hits))
        self.window_seconds = float(window_seconds)
        self._lock = threading.Lock()
        self._hits: dict[str, list[float]] = {}

    def set_min_confidence(self, val: float) -> float:
        with self._lock:
            self.min_confidence = clamp_siren_threshold(val)
            self.instant_confidence = max(self.min_confidence, 0.80)
            return self.min_confidence

    def evaluate(
        self, detections: list[dict[str, Any]], *, now: float | None = None
    ) -> dict[str, Any]:
        ts = time.monotonic() if now is None else float(now)
        threats = [d for d in detections if d.get("is_threat") or d.get("kind") in ("human", "animal")]
        if not threats:
            return {
                "has_threat": False,
                "confirmed_siren": False,
                "status": "clear",
                "primary": None,
                "max_confidence": 0.0,
                "threshold": self.min_confidence,
            }

        qualified = [d for d in threats if float(d.get("confidence", 0.0)) >= self.min_confidence]
        top_any = max(threats, key=lambda d: float(d.get("confidence", 0.0)))
        if not qualified:
            return {
                "has_threat": True,
                "confirmed_siren": False,
                "status": "below_siren_threshold",
                "primary": top_any,
                "max_confidence": float(top_any.get("confidence", 0.0)),
                "threshold": self.min_confidence,
            }

        best = max(qualified, key=lambda d: float(d.get("confidence", 0.0)))
        best_conf = float(best.get("confidence", 0.0))
        label = str(best.get("label", "threat"))

        with self._lock:
            recent = [t for t in self._hits.get(label, []) if ts - t <= self.window_seconds]
            recent.append(ts)
            self._hits[label] = recent[-8:]
            hit_count = len(recent)

        confirmed = (best_conf >= self.instant_confidence) or (hit_count >= self.confirm_hits)
        if confirmed:
            with self._lock:
                self._hits[label] = []
        return {
            "has_threat": True,
            "confirmed_siren": confirmed,
            "status": "confirmed_siren" if confirmed else "confirming",
            "primary": best,
            "max_confidence": best_conf,
            "hit_count": hit_count,
            "threshold": self.min_confidence,
        }
