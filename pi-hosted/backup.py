#!/usr/bin/env python3
"""Consistent SQLite backups, private permissions, 14-day local retention."""
import os
import sqlite3
from datetime import datetime, timezone, timedelta
from pathlib import Path
os.umask(0o077)
root = Path('/var/lib/agrimind/backups')
root.mkdir(parents=True, exist_ok=True, mode=0o700)
stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')
for name, source in [('api', '/var/lib/agrimind/agrimind.sqlite3'), ('edge', '/var/lib/agrimind-edge/events.sqlite3')]:
    if not Path(source).exists():
        continue
    target = root / f'{name}-{stamp}.sqlite3'
    with sqlite3.connect(f'file:{source}?mode=ro', uri=True) as src, sqlite3.connect(target) as dst:
        src.backup(dst)
        if dst.execute('PRAGMA integrity_check').fetchone()[0] != 'ok':
            raise RuntimeError(f'{name}: backup integrity check failed')
cutoff = (datetime.now(timezone.utc) - timedelta(days=14)).timestamp()
for file in root.glob('*.sqlite3'):
    if file.stat().st_mtime < cutoff:
        file.unlink()
print('Local SQLite backup complete. Copy backups off the SD card separately.')
