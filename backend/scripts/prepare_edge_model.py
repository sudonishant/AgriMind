#!/usr/bin/env python3
"""One-time online acquisition of official Megvii YOLOX-Nano ONNX model."""
import hashlib
import os
import sys
import tempfile
import urllib.request
from pathlib import Path

URL = "https://github.com/Megvii-BaseDetection/YOLOX/releases/download/0.1.1rc0/yolox_nano.onnx"
SHA256 = "c789161ed43c8269fcd4e67c67eeeb4e80c622da2eb296a20bc6007bd18a0b7d"
DEST = Path(__file__).resolve().parents[1] / "models" / "yolox_nano.onnx"

def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""): h.update(chunk)
    return h.hexdigest()

def main():
    DEST.parent.mkdir(parents=True, exist_ok=True)
    if DEST.is_file() and digest(DEST) == SHA256:
        print(f"Verified existing model: {DEST}"); return
    fd, tmp = tempfile.mkstemp(dir=DEST.parent, suffix=".download")
    os.close(fd)
    try:
        print(f"Downloading official YOLOX-Nano model to temporary file: {URL}")
        urllib.request.urlretrieve(URL, tmp)
        actual = digest(tmp)
        if actual != SHA256: raise RuntimeError(f"SHA-256 mismatch: got {actual}")
        os.replace(tmp, DEST)
        print(f"Installed verified model: {DEST} (sha256={SHA256})")
    finally:
        if os.path.exists(tmp): os.unlink(tmp)

if __name__ == "__main__": main()
