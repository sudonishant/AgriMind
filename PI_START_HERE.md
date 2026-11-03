# AgriMind Pi-hosted setup — start here

Is package ka Pi deployment entry point: **[pi-hosted/README.md](pi-hosted/README.md)**.

Yeh original AgriMind v1.2.0 source par Pi-specific backend changes aur deployment tooling add karta hai. Original signed v1.2.0 APK unchanged hai; naya APK build/sign nahi hua. Purane `VERIFICATION.md`, `RELEASE_GUIDE.md` aur backend deployment guides original release ko describe karte hain; Pi-specific settings ke liye `pi-hosted/README.md` follow karein.

## Taiyar hai

- Pi-only guarded installer: 64-bit Raspberry Pi OS Bookworm + Python 3.11.
- Local API + separate loopback HTTPS edge + single-owner camera/detector services.
- CSI/Picamera2 aur USB/V4L2 configuration paths; annotated live preview.
- Explicit camera-only mode: pump/horn/strobe initialization disabled by default.
- Local scan-based animal/human email classifier, existing SMTP delivery, no Gemini/OpenRouter calls in local mode.
- Distinct per-install API/edge tokens; persistent SQLite; daily SQLite-safe backups and local certificate maintenance.
- Optional private trusted HTTPS via Tailscale Serve; setup guide only, not enrolled/enabled.

## Software verification

Combined suite command:

```sh
PYTHONPATH=backend /tmp/agrimind-venv/bin/python -m pytest -q backend/tests tests/test_pi_camera_source.py
```

Result: **105 passed**, 5 framework deprecation warnings. Test environment was Linux x86_64/Python 3.12, not Raspberry Pi. Additional real local HTTP/TLS smoke test (`pi-hosted/smoke-test.py`) passed authenticated API-to-edge scan/JPEG relay and unauthorized API/edge rejection, using explicitly synthetic image fixtures. No real camera, GPIO or email was used by these tests.

Installer shell syntax and Python script compilation passed. ONNX Runtime 1.19.2 CPython 3.11 aarch64 wheel availability was checked; this is not evidence that the full target installation/hardware works.

## Abhi pending

Owner ke Pi model/RAM, OS/architecture, camera type, SSH address/user + authorized access aur internet availability ki zaroorat hai. Real Pi dependency installation, camera/FPS, Tailscale enrollment/HTTPS consent and policies, phone connectivity, SMTP receipt, storage/restart/reboot recovery pending hain. Koi live Pi service, public endpoint, email delivery, billing change ya card setup nahi hua.

Local detection limited trained categories tak hai; all-species recognition ya safety-grade alarms ka daava nahi. Cloud chat/live voice/leaf AI aur keyed weather disabled/unconfigured rehte hain. Existing signed APK ko apne deployment ke HTTPS backend URL aur owner API key ke saath pair karna hoga.

Archive mein real SMTP credentials, API keys, installation tokens, private signing material ya owner databases nahi hain. Saved sender credential ko live commissioning ke waqt secure channel se Pi par set karna hai; user se dobara maangne ki zaroorat nahi jab saved reference available ho.
