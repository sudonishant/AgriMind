#!/usr/bin/env python3
"""Offline-first Raspberry Pi detector using official YOLOX-Nano COCO ONNX.

Inference and durable event capture are local; HTTPS sync is best-effort and
runs independently. No image data leaves the device. Not a safety controller.
"""
from __future__ import annotations
import json, logging, os, sqlite3, threading, time, uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable
from urllib.parse import urlparse

from scan_preview import annotate_and_store, read_scan

import cv2
import numpy as np

LOG = logging.getLogger("agrimind.edge.offline")
BASE = Path(__file__).resolve().parent
MODEL_DEFAULT = BASE / "models" / "yolox_nano.onnx"
COCO_CLASSES = ("person", "bicycle", "car", "motorcycle", "airplane", "bus", "train", "truck", "boat", "traffic light", "fire hydrant", "stop sign", "parking meter", "bench", "bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe", "backpack", "umbrella", "handbag", "tie", "suitcase", "frisbee", "skis", "snowboard", "sports ball", "kite", "baseball bat", "baseball glove", "skateboard", "surfboard", "tennis racket", "bottle", "wine glass", "cup", "fork", "knife", "spoon", "bowl", "banana", "apple", "sandwich", "orange", "broccoli", "carrot", "hot dog", "pizza", "donut", "cake", "chair", "couch", "potted plant", "bed", "dining table", "toilet", "tv", "laptop", "mouse", "remote", "keyboard", "cell phone", "microwave", "oven", "toaster", "sink", "refrigerator", "book", "clock", "vase", "scissors", "teddy bear", "hair drier", "toothbrush")
ANIMAL_CLASSES = {"bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe"}


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


def preprocess(frame: np.ndarray, size: int = 416) -> tuple[np.ndarray, float]:
    h, w = frame.shape[:2]
    ratio = min(size / h, size / w)
    resized = cv2.resize(frame, (int(w * ratio), int(h * ratio)), interpolation=cv2.INTER_LINEAR)
    canvas = np.full((size, size, 3), 114, dtype=np.uint8)
    canvas[:resized.shape[0], :resized.shape[1]] = resized
    return canvas.transpose(2, 0, 1)[None].astype(np.float32), ratio


def decode_yolox(raw: np.ndarray, size: int = 416) -> np.ndarray:
    """Decode YOLOX raw head [1,N,85] per Megvii demo_postprocess."""
    pred = np.asarray(raw)
    if pred.ndim == 3: pred = pred[0]
    grids, strides = [], []
    for stride in (8, 16, 32):
        gh = gw = size // stride
        yy, xx = np.meshgrid(np.arange(gh), np.arange(gw), indexing="ij")
        grids.append(np.stack((xx, yy), axis=-1).reshape(-1, 2))
        strides.append(np.full((gh * gw, 1), stride))
    grid = np.concatenate(grids, axis=0).astype(np.float32)
    stride = np.concatenate(strides, axis=0).astype(np.float32)
    if pred.shape[0] != grid.shape[0] or pred.shape[1] != 85:
        raise ValueError(f"Expected YOLOX-Nano output (1,3549,85); received {pred.shape}")
    pred[:, :2] = (pred[:, :2] + grid) * stride
    pred[:, 2:4] = np.exp(np.clip(pred[:, 2:4], -20, 20)) * stride
    return pred


def _nms(boxes: np.ndarray, scores: np.ndarray, threshold: float = 0.45) -> list[int]:
    if not len(boxes): return []
    x1, y1, x2, y2 = boxes.T
    areas = np.maximum(0, x2-x1) * np.maximum(0, y2-y1)
    order = scores.argsort()[::-1]
    keep = []
    while order.size:
        i = int(order[0]); keep.append(i)
        if order.size == 1: break
        rest = order[1:]
        inter = np.maximum(0, np.minimum(x2[i], x2[rest])-np.maximum(x1[i], x1[rest])) * np.maximum(0, np.minimum(y2[i], y2[rest])-np.maximum(y1[i], y1[rest]))
        iou = inter / np.maximum(areas[i] + areas[rest] - inter, 1e-9)
        order = rest[iou <= threshold]
    return keep


class YoloXDetector:
    def __init__(self, model_path: str | Path, threshold: float = 0.35, session: Any = None):
        self.model_path = Path(model_path)
        if not self.model_path.is_file(): raise FileNotFoundError(f"ONNX model missing: {self.model_path}")
        self.threshold = float(threshold)
        if session is None:
            import onnxruntime as ort
            session = ort.InferenceSession(str(self.model_path), providers=["CPUExecutionProvider"])
        self.session = session
        self.input_name = self.session.get_inputs()[0].name

    def detect(self, frame: np.ndarray) -> list[dict[str, Any]]:
        tensor, ratio = preprocess(frame)
        raw = self.session.run(None, {self.input_name: tensor})[0]
        pred = decode_yolox(raw)
        box = pred[:, :4]
        scores = pred[:, 4:5] * pred[:, 5:]
        xyxy = np.empty_like(box)
        xyxy[:, 0:2] = box[:, 0:2] - box[:, 2:4] / 2
        xyxy[:, 2:4] = box[:, 0:2] + box[:, 2:4] / 2
        xyxy /= ratio
        output = []
        for clsid in np.unique(np.where(scores >= self.threshold)[1]):
            inds = np.where(scores[:, clsid] >= self.threshold)[0]
            if not len(inds): continue
            for i in _nms(xyxy[inds], scores[inds, clsid]):
                idx = int(inds[i]); label = COCO_CLASSES[int(clsid)]
                if label == "person" or label in ANIMAL_CLASSES:
                    h, w = frame.shape[:2]
                    x1, y1, x2, y2 = xyxy[idx]
                    x1 = int(np.clip(np.floor(x1), 0, w - 1)); y1 = int(np.clip(np.floor(y1), 0, h - 1))
                    x2 = int(np.clip(np.ceil(x2), 0, w)); y2 = int(np.clip(np.ceil(y2), 0, h))
                    if x2 > x1 and y2 > y1:
                        output.append({"label": label, "confidence": float(scores[idx, clsid]), "kind": "human" if label == "person" else "animal", "bbox": [x1, y1, x2, y2]})
        return output


class SQLiteOutbox:
    def __init__(self, path: str | Path):
        self.path = str(path); Path(self.path).parent.mkdir(parents=True, exist_ok=True)
        with self._connect() as db:
            db.execute("CREATE TABLE IF NOT EXISTS events (event_id TEXT PRIMARY KEY, payload TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, next_attempt REAL NOT NULL DEFAULT 0)")

    def _connect(self):
        db = sqlite3.connect(self.path, timeout=10); db.execute("PRAGMA journal_mode=WAL"); return db

    def add(self, pi_id: str, label: str, confidence: float, kind: str, sound_commanded: bool) -> str:
        event_id = str(uuid.uuid4())
        payload = {"event_id": event_id, "pi_id": pi_id, "occurred_at": utc_now(), "label": label, "confidence": float(confidence), "kind": kind, "sound_commanded": bool(sound_commanded)}
        with self._connect() as db: db.execute("INSERT INTO events(event_id,payload) VALUES (?,?)", (event_id, json.dumps(payload, separators=(",", ":"))))
        return event_id

    def pending(self, now: float | None = None) -> list[dict[str, Any]]:
        with self._connect() as db:
            rows = db.execute("SELECT event_id,payload FROM events WHERE next_attempt<=? ORDER BY rowid", (now or time.time(),)).fetchall()
        return [{"event_id": eid, "payload": json.loads(payload)} for eid, payload in rows]

    def fail(self, event_id: str, base_delay: float = 2.0, max_delay: float = 900.0) -> None:
        with self._connect() as db:
            row = db.execute("SELECT attempts FROM events WHERE event_id=?", (event_id,)).fetchone()
            if row:
                attempt = int(row[0]) + 1
                delay = min(max_delay, base_delay * (2 ** min(attempt - 1, 20)))
                db.execute("UPDATE events SET attempts=?,next_attempt=? WHERE event_id=?", (attempt, time.time()+delay, event_id))

    def acknowledge(self, event_id: str) -> None:
        with self._connect() as db: db.execute("DELETE FROM events WHERE event_id=?", (event_id,))

    def count(self) -> int:
        with self._connect() as db: return int(db.execute("SELECT count(*) FROM events").fetchone()[0])


def confirmed_ids(response: Any) -> set[str]:
    try: body = response.json()
    except Exception: return set()
    if not isinstance(body, dict) or body.get("status") not in {"stored", "duplicate"}:
        return set()
    # Backend contract: one event per request, exact event_id plus stored/duplicate.
    value = body.get("event_id")
    return {value} if isinstance(value, str) else set()


class SyncWorker:
    def __init__(self, outbox: SQLiteOutbox, endpoint: str, api_key: str, post: Callable | None = None):
        parsed = urlparse(endpoint)
        if parsed.scheme != "https" or not parsed.netloc: raise ValueError("EDGE_SYNC_URL must be an absolute HTTPS URL")
        self.outbox, self.endpoint, self.api_key = outbox, endpoint, api_key
        if post is None:
            import requests
            post = requests.post
        self.post = post

    def sync_once(self) -> int:
        acknowledged = 0
        for item in self.outbox.pending():
            eid = item["event_id"]
            try:
                response = self.post(self.endpoint, json=item["payload"], headers={"X-API-Key": self.api_key}, timeout=(4, 10), verify=True, allow_redirects=False)
                if response.status_code == 200 and eid in confirmed_ids(response):
                    self.outbox.acknowledge(eid)
                    acknowledged += 1
                else: self.outbox.fail(eid)
            except Exception as exc:
                # Never include request/headers or exception text, which could contain secrets.
                LOG.warning("Edge event sync failed (%s); event retained", type(exc).__name__)
                self.outbox.fail(eid)
        return acknowledged


def read_status(path: str | Path) -> dict[str, Any]:
    try:
        value = json.loads(Path(path).read_text())
        if not isinstance(value, dict):
            return {"available": False, "detection_running": False, "reason": "invalid status"}
        updated = datetime.fromisoformat(str(value.get("updated_at", "")).replace("Z", "+00:00"))
        age = (datetime.now(timezone.utc) - updated.astimezone(timezone.utc)).total_seconds()
        if age < -5 or age > 30:
            return {**value, "available": False, "detection_running": False, "reason": "stale status"}
        return value
    except Exception:
        return {"available": False, "detection_running": False, "reason": "offline monitor status unavailable"}


class Picamera2Camera:
    """Picamera2 source exposing the OpenCV ``read``/``release`` interface.

    Picamera2/libcamera's ``RGB888`` format is laid out as BGR bytes, which is
    the channel order expected by OpenCV and this monitor's detector.
    """
    def __init__(self):
        # Keep the optional Raspberry Pi-only dependency out of the default
        # V4L2 path and from test/import-time hardware initialization.
        from picamera2 import Picamera2

        self._camera = Picamera2()
        self._started = False
        self._released = False
        try:
            config = self._camera.create_video_configuration(main={"format": "RGB888"})
            self._camera.configure(config)
            self._camera.start()
            self._started = True
        except Exception:
            try:
                self._camera.close()
            except Exception:
                pass
            self._released = True
            raise

    def read(self) -> tuple[bool, np.ndarray | None]:
        if self._released:
            return False, None
        try:
            frame = self._camera.capture_array()
        except Exception:
            return False, None
        if frame is None:
            return False, None
        return True, np.asarray(frame)

    def release(self) -> None:
        if self._released:
            return
        self._released = True
        try:
            if self._started:
                self._camera.stop()
        finally:
            self._started = False
            self._camera.close()


class OfflineMonitor:
    def __init__(self, *, model_path: str | Path = MODEL_DEFAULT, db_path: str | Path = "/var/lib/agrimind-edge/events.sqlite3", status_path: str | Path = "/var/lib/agrimind-edge/status.json", scan_path: str | Path | None = None, camera: Any = None, detector: Any = None, horn: Any = None, env: dict[str, str] | None = None):
        self.env = env if env is not None else os.environ
        self.pi_id = self.env.get("AGRIMIND_PI_ID", "pi-unknown")
        self.status_path = Path(status_path); self.status_path.parent.mkdir(parents=True, exist_ok=True)
        self.scan_path = Path(scan_path or self.env.get("EDGE_SCAN_PATH", "/run/agrimind-edge/scan.json"))
        self.outbox = SQLiteOutbox(db_path)
        self.camera, self.detector, self.horn = camera, detector, horn
        self.camera_owned = camera is None
        self.reason = None
        if self.detector is None:
            try: self.detector = YoloXDetector(model_path, float(self.env.get("EDGE_SCORE_THRESHOLD", "0.35")))
            except Exception as exc: self.reason = f"model unavailable ({type(exc).__name__})"
        self.camera_source = self.env.get("EDGE_CAMERA", "/dev/video0")
        self.camera_backend = self.env.get("EDGE_CAMERA_BACKEND", "v4l2").strip().lower()
        self.horn_armed = self.env.get("EDGE_HORN_ARMED", "false").lower() in ("1", "true", "yes")
        self.cooldown = max(1.0, float(self.env.get("EDGE_HORN_COOLDOWN_SECONDS", "60")))
        self.pulse = min(2.0, max(0.1, float(self.env.get("EDGE_HORN_PULSE_SECONDS", "0.5"))))
        self.last_horn = 0.0
        self.last_seen: dict[str, float] = {}
        self.last_sync = None
        self.frame_seen = False
        self._write_status()

    def _open_camera(self):
        if self.camera is not None: return self.camera
        if not self.camera_owned: return None
        if self.camera_backend == "picamera2":
            self.camera = Picamera2Camera()
            return self.camera
        if self.camera_backend != "v4l2":
            raise ValueError("EDGE_CAMERA_BACKEND must be 'v4l2' or 'picamera2'")
        source = int(self.camera_source) if self.camera_source.isdigit() else self.camera_source
        cam = cv2.VideoCapture(source, cv2.CAP_V4L2)
        if not cam.isOpened(): cam.release(); raise RuntimeError("configured camera unavailable")
        self.camera = cam; return cam

    def _arm_gpio(self):
        if self.horn is not None: return self.horn
        if not self.horn_armed: return None
        try:
            from gpiozero import OutputDevice
            self.horn = OutputDevice(int(self.env.get("EDGE_HORN_GPIO_PIN", "17")), active_high=True, initial_value=False)
            return self.horn
        except Exception as exc:
            LOG.warning("Armed horn unavailable (%s)", type(exc).__name__)
            return None

    def _write_status(self, camera_available: bool | None = None):
        camera_ok = bool(camera_available if camera_available is not None else self.camera is not None)
        live = bool(self.detector is not None and camera_ok and self.frame_seen)
        status = {"available": live, "model_configured": self.detector is not None, "detection_running": live, "frame_seen": self.frame_seen, "detector": "YOLOX-Nano ONNX / CPU", "model": str(self.env.get("EDGE_MODEL_PATH", MODEL_DEFAULT)), "camera": camera_ok, "sound_armed": bool(self.horn_armed), "sound_available": bool(self.horn is not None), "outbox_pending": self.outbox.count(), "last_sync_at": self.last_sync, "reason": self.reason, "updated_at": utc_now()}
        tmp = self.status_path.with_suffix(".tmp"); tmp.write_text(json.dumps(status)); tmp.replace(self.status_path)

    def _pulse_horn(self) -> bool:
        horn = self._arm_gpio()
        if not self.horn_armed or horn is None or time.monotonic()-self.last_horn < self.cooldown: return False
        self.last_horn = time.monotonic()
        try:
            horn.on(); time.sleep(self.pulse); return True
        except Exception as exc:
            LOG.warning("Horn pulse failed (%s)", type(exc).__name__); return False
        finally:
            try: horn.off()
            except Exception: LOG.error("Horn OFF failed; external fail-safe required")

    def process_frame(self, frame: np.ndarray) -> list[dict[str, Any]]:
        if self.detector is None: raise RuntimeError("local model unavailable")
        detections = self.detector.detect(frame)
        annotate_and_store(frame, detections, self.scan_path, utc_now())
        events = []
        for det in detections:
            label = det.get("label"); kind = det.get("kind")
            conf = float(det.get("confidence", 0))
            if kind not in ("animal", "human") or not isinstance(label, str) or not 0 <= conf <= 1: continue
            now = time.monotonic()
            if now - self.last_seen.get(label, -1e9) < 30: continue
            self.last_seen[label] = now
            commanded = self._pulse_horn() if kind == "animal" else False
            eid = self.outbox.add(self.pi_id, label, conf, kind, commanded)
            events.append({"event_id": eid, "label": label, "kind": kind, "sound_commanded": commanded})
        self._write_status(camera_available=self.camera is not None)
        return events

    def run(self, stop: threading.Event, *, sync_worker: SyncWorker | None = None, interval: float = 0.15):
        cam_ok = False
        try:
            if self.detector is None: self.reason = self.reason or "model unavailable"
            try: camera = self._open_camera(); cam_ok = camera is not None
            except Exception as exc: camera = None; self.reason = f"camera unavailable ({type(exc).__name__})"
            self._write_status(camera_available=cam_ok)
            while not stop.is_set():
                if camera is not None and self.detector is not None:
                    ok, frame = camera.read()
                    if ok and frame is not None:
                        try:
                            self.process_frame(frame)
                            self.frame_seen = True
                            self.reason = None
                        
                        except Exception as exc: self.reason = f"inference failed ({type(exc).__name__})"
                    else:
                        self.reason = "camera returned no frame"; cam_ok = False; self._write_status(camera_available=False)
                if sync_worker:
                    try: sync_worker.sync_once(); self.last_sync = utc_now()
                    except Exception as exc: LOG.warning("Sync cycle failed (%s)", type(exc).__name__)
                    self._write_status(camera_available=cam_ok)
                stop.wait(interval)
        finally:
            if self.horn is not None:
                try: self.horn.off()
                except Exception: pass
            if self.camera_owned and self.camera is not None:
                try: self.camera.release()
                except Exception: pass
            self._write_status(camera_available=cam_ok)


def main():
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    model = os.getenv("EDGE_MODEL_PATH", str(MODEL_DEFAULT))
    monitor = OfflineMonitor(model_path=model, db_path=os.getenv("EDGE_OUTBOX_DB", "/var/lib/agrimind-edge/events.sqlite3"), status_path=os.getenv("EDGE_STATUS_PATH", "/var/lib/agrimind-edge/status.json"), scan_path=os.getenv("EDGE_SCAN_PATH", "/run/agrimind-edge/scan.json"))
    endpoint, key = os.getenv("EDGE_SYNC_URL", ""), os.getenv("EDGE_API_KEY", "")
    worker = SyncWorker(monitor.outbox, endpoint, key) if endpoint and key else None
    stop = threading.Event()
    import signal
    signal.signal(signal.SIGTERM, lambda *_: stop.set()); signal.signal(signal.SIGINT, lambda *_: stop.set())
    def sync_forever():
        while not stop.is_set():
            if worker:
                try:
                    if worker.sync_once():
                        monitor.last_sync = utc_now()
                    monitor._write_status(camera_available=monitor.camera is not None)
                except Exception as exc:
                    LOG.warning("Sync cycle failed (%s)", type(exc).__name__)
            stop.wait(1.0)
    sync_thread = threading.Thread(target=sync_forever, name="edge-event-sync", daemon=True)
    sync_thread.start()
    monitor.run(stop)
    sync_thread.join(timeout=15)

if __name__ == "__main__": main()
