#!/usr/bin/env python3
"""Build static Zoho Catalyst Slate deployment folder & ZIP bundle."""
from __future__ import annotations

import json
import shutil
import zipfile
from pathlib import Path

HUB_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = HUB_DIR.parent
SLATE_DIR = PROJECT_ROOT / "slate_app"
LOGO_SRC = (
    PROJECT_ROOT
    / "AgriMind_Project_Bundle_download"
    / "App"
    / "Flutter_Source"
    / "assets"
    / "images"
    / "agrimind_logo.png"
)
ZIP_OUT = PROJECT_ROOT / "agrimind-slate-app.zip"
SANDBOX_UPLOAD = Path(
    "/home/neeshant/.gemini/antigravity/brain/67900d9b-6ffe-4815-a496-6b9fb42bda58/browser_sandbox/uploads/agrimind-slate-app.zip"
)

import sys
if str(HUB_DIR) not in sys.path:
    sys.path.insert(0, str(HUB_DIR))

from dashboard_ui import render_ai_scanner_html, render_dashboard_html  # noqa: E402


def build() -> None:
    SLATE_DIR.mkdir(parents=True, exist_ok=True)
    tunnel_file = HUB_DIR / "data" / "tunnel_url.txt"
    tunnel_url = tunnel_file.read_text(encoding="utf-8").strip() if tunnel_file.is_file() else ""
    if not tunnel_url:
        tunnel_url = "https://agrimind.neeshant.in"

    (SLATE_DIR / "index.html").write_text(
        render_dashboard_html(lan_url="", tunnel_url=tunnel_url, static_slate_mode=True),
        encoding="utf-8",
    )
    (SLATE_DIR / "ai.html").write_text(
        render_ai_scanner_html(back_href="index.html", static_slate_mode=True),
        encoding="utf-8",
    )
    if LOGO_SRC.is_file():
        shutil.copy2(LOGO_SRC, SLATE_DIR / "agrimind_logo.png")

    manifest = {
        "name": "AgriMind AI",
        "short_name": "AgriMind",
        "start_url": "index.html",
        "display": "standalone",
        "background_color": "#050b09",
        "theme_color": "#10b981",
        "icons": [{"src": "agrimind_logo.png", "sizes": "192x192", "type": "image/png"}],
    }
    (SLATE_DIR / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    # Catalyst Slate config hint (standard static SPA)
    (SLATE_DIR / "package.json").write_text(
        json.dumps(
            {
                "name": "agrimind-ai-slate",
                "version": "2.4.0",
                "private": True,
                "scripts": {"build": "echo 'Static bundle ready'"},
            },
            indent=2,
        ),
        encoding="utf-8",
    )

    with zipfile.ZipFile(ZIP_OUT, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for item in sorted(SLATE_DIR.iterdir()):
            if item.is_file():
                zf.write(item, arcname=item.name)

    SANDBOX_UPLOAD.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(ZIP_OUT, SANDBOX_UPLOAD)
    print(f"Slate bundle built: {ZIP_OUT} ({ZIP_OUT.stat().st_size} bytes)")
    print(f"Staged for browser upload: {SANDBOX_UPLOAD}")


if __name__ == "__main__":
    build()
