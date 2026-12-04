#!/usr/bin/env python3
"""Build static Zoho Catalyst Slate deployment folder & ZIP bundle."""
from __future__ import annotations

import json
import os
import shutil
import zipfile
from pathlib import Path

import sys

from hub_paths import DATA_DIR, HUB_DIR, PROJECT_ROOT, ensure_import_paths, logo_path

ensure_import_paths()

SLATE_DIR = PROJECT_ROOT / "slate_app"
LOGO_SRC = logo_path()
ZIP_OUT = PROJECT_ROOT / "agrimind-slate-app.zip"

from dashboard_ui import render_ai_scanner_html, render_dashboard_html  # noqa: E402


def build() -> None:
    SLATE_DIR.mkdir(parents=True, exist_ok=True)
    tunnel_file = DATA_DIR / "tunnel_url.txt"
    tunnel_url = os.getenv("AGRIMIND_TUNNEL_URL", "").strip()
    if not tunnel_url and tunnel_file.is_file():
        tunnel_url = tunnel_file.read_text(encoding="utf-8").strip()
    # No personal domain baked in: an unset URL renders a neutral placeholder and
    # the operator pastes their own hub URL in the dashboard.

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

    print(f"Slate bundle built: {ZIP_OUT} ({ZIP_OUT.stat().st_size} bytes)")
    print("Upload this ZIP in Zoho Catalyst Slate -> Deploy By Direct Upload.")


if __name__ == "__main__":
    build()
