"""Portable path resolution for the AgriMind Laptop/Edge Hub.

Every runtime location is derived from this file's position in the repository (or
from an explicit environment override), so the same checkout runs on any Linux
computer, a Raspberry Pi, or a CI container. No developer home directories, no
machine-specific absolute paths, and no silent dependence on a sibling folder
that only exists on one laptop.
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

HUB_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = HUB_DIR.parent

# Sibling components shipped in this repository.
PI_BACKEND_DIR = PROJECT_ROOT / "Pi_Backend"
BACKEND_DIR = PROJECT_ROOT / "backend"
ASSETS_DIR = PROJECT_ROOT / "assets"

# Runtime state stays inside the (git-ignored) hub data directory.
DATA_DIR = Path(os.getenv("AGRIMIND_DATA_DIR", "").strip() or (HUB_DIR / "data"))


def _first_existing(candidates: list[Path], fallback: Path) -> Path:
    for candidate in candidates:
        if candidate.exists():
            return candidate
    return fallback


def sound_pack_dir() -> Path:
    """Deterrent sound pack shipped with the repo (override: AGRIMIND_SOUND_DIR)."""
    override = os.getenv("AGRIMIND_SOUND_DIR", "").strip()
    if override:
        return Path(override)
    return PROJECT_ROOT / "Bihar_Crop_Deterrent_Sound_Pack" / "sounds"


def logo_path() -> Path:
    """Dashboard/PWA logo (override: AGRIMIND_LOGO_PATH)."""
    override = os.getenv("AGRIMIND_LOGO_PATH", "").strip()
    if override:
        return Path(override)
    return _first_existing(
        [
            ASSETS_DIR / "images" / "agrimind_logo.png",
            PROJECT_ROOT / "slate_app" / "agrimind_logo.png",
        ],
        ASSETS_DIR / "images" / "agrimind_logo.png",
    )


def model_path() -> Path:
    """YOLOX ONNX model: prefer the downloaded YOLOX-S, else the bundled nano."""
    override = os.getenv("AGRIMIND_YOLO_MODEL", "").strip()
    if override:
        return Path(override)
    return _first_existing(
        [
            HUB_DIR / "models" / "yolox_s.onnx",
            BACKEND_DIR / "models" / "yolox_nano.onnx",
        ],
        HUB_DIR / "models" / "yolox_s.onnx",
    )


def ensure_data_dir() -> Path:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    return DATA_DIR


def ensure_import_paths() -> None:
    """Make the shared Pi contract and backend providers importable."""
    for path in (HUB_DIR, PI_BACKEND_DIR, BACKEND_DIR):
        text = str(path)
        if path.is_dir() and text not in sys.path:
            sys.path.insert(0, text)
