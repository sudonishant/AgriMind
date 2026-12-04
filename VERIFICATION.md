> **Historical record — v1.2.0 only.** Yeh document original `com.agrimind.ai.agrimind_app` release ka verification/install record hai. Current tree **v2.4.0+10** (`com.agrimind.agrimind_v2`) hai aur iske security properties alag hain (LAN HTTP allowed, ESP32 node commissioning, naya auth model). Current setup ke liye [README.md](README.md) aur [SECURITY.md](SECURITY.md) dekhein. Neeche ke claims current build par apply **nahi** hote.

# AgriMind v1.2.0 — kya verify hua

## Signed APK

Version **1.2.0**, versionCode **3**, package `com.agrimind.ai.agrimind_app`; release APK approximately **63.4 MB**. Owner release certificate matches the previous signed release, and APK Signature Scheme v2 verification passed. No debug-signing fallback was used. Minimum Android API 24; target API 36.

Compiled Android manifest includes foreground coarse/fine location, camera, microphone and internet permissions. No background-location permission is requested. `allowBackup=false`, `usesCleartextTraffic=false`, and non-debuggable release status were verified. Actual permission prompts and GPS behavior still require a physical phone test.

APK SHA-256:

```text
61ee2a4f73a059a1aacf6ab4ce2f7a5fc3e306450ff23110eeaa11e76042493d
```

Signing certificate SHA-256:

```text
8c22bdd6728662697d48e2465fade96d9040001edca8b5ca7f6130838478ceb7
```

## Software checks

- Final `flutter analyze`: **No issues found**.
- Complete Flutter suite: **91 tests passed**. Includes Hindi/English and small-phone layouts, real-location permission states, no-OTP onboarding, scoped alert recipients, real-only AI context, processing-bot reduced-motion support, Pi history, continuous MJPEG split/multi-frame parsing, bounded buffers, freshness, malformed data and Stop/disposal behavior.
- Fresh virtual environment installed from declared `requirements-dev.txt`: complete backend suite **97 passed**. Includes auth, hardware fail-closed controls, no-OTP recipient rules, Gemini quota/no-fallback behavior, durable idempotent edge events, official CAPTCHA-test mode validation, real bounding-box annotation, latest-frame validation, authenticated continuous stream relay and stale-monitor status. Five upstream deprecation warnings remain; they did not fail tests.
- Official YOLOX-Nano model checksum verified and a CPU inference smoke test used a public test image. This is not a farm/species accuracy benchmark.
- Release packaging scans active/original credential literals in public source and decompressed APK entries. Signing keys, local environment, runtime databases, WAL/SHM files and private configuration are excluded from public source; owner backups are separate.

## Continuous Pi scan video

Camera tab now has an explicitly started authenticated MJPEG viewer. Actual local OpenCV/YOLOX boxes, labels and model confidence are baked into real captured frames. The viewer does not fabricate a scan animation, detections or FPS; it hides stale frames and stops on Stop, tab disposal or app backgrounding. It is continuous video, not a still-snapshot-only UI. Pi inference/network limit frame rate; smooth 25/30 FPS is not promised. Pi allows at most two viewers and ten-minute sessions; explicitly restart after expiry.

Only the latest preview is staged in RAM-backed `/run/agrimind-edge/scan.json`. It is not a video recording/history. Explicit video viewing transfers imagery through the configured backend; automatic event sync remains metadata-only. Powered Pi local detection/outbox and owner-armed, bounded animal-only sound are separate from the phone stream. Human detection does not trigger deterrent sound.

## Still pending

**No public HTTPS backend, production CAPTCHA, physical Pi or real phone has been deployed/commissioned by this build.** Docker/Compose image execution was not performed here. The source includes HTTPS deployment files, but actual hosting and a secure reachable Pi edge connection must be configured. No paid host or paid AI fallback was provisioned. A Google AI Studio project with billing disabled must be owner-verified before relying on free-tier-only operation.

Physical phone install/upgrade, actual runtime permissions/GPS, camera/network/frame-rate performance, microphone/speaker routing, background transitions, Pi reconnect sync, SMTP inbox delivery and independent offline sound must be tested with the owner's devices. Sound is disabled until explicitly armed and safely wired; commands are not proof of audible output or animal retreat. Power loss stops local software monitoring. Generic COCO classes do not reliably identify nilgai or wild boar.

Production CAPTCHA is disabled by default; the authenticated diagnostic/integration verifier and official test-key support do not protect every app route automatically. Electrical pump/relay/sensor/watchdog commissioning remains a qualified on-site task. This is a **release candidate**, not a fully commissioned farm system.

[Install and acceptance guide](RELEASE_GUIDE.md) · [HTTPS deployment](backend/DEPLOYMENT_HTTPS.md) · [Offline Pi setup](backend/OFFLINE_EDGE_SETUP.md)
