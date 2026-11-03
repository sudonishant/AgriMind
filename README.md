# AgriMind AI

Flutter Android app, authenticated Python backend aur optional Raspberry Pi edge controller. Clean interface mein farm profiles, actual connection status, Gemini AI chat/photo observations, consent-based live voice + optional camera sharing, human/animal detection email alerts, device TTS aur hardware safety status rakhe gaye hain. Services tabhi chalti hain jab unka actual backend/hardware configured ho.

**v1.2.0:** email/phone/SMS OTP nahi hai. Email sirf optional detection alerts ke liye; owner authentication, recipient consent aur alert opt-in preserved hain. Fake/demo camera, simulated controls aur sample telemetry ko normal interface se remove kiya gaya hai. Default/stale/simulated sensor numbers AI context mein nahi bheje jate.

Real Android location permission, a calm AI-processing bot animation, local OpenCV/YOLOX Pi detection worker, bounded optional animal sound, and durable reconnect event-sync files are included. “Offline” refers to the configured, powered Pi—not a phone diary. The Audit tab fetches actual synced Pi event history. No physical Pi, public production HTTPS host, or production CAPTCHA has been activated by this source delivery.

**Yeh build physical farm commissioning ka certificate nahi hai.** Unconfigured services fail clearly; simulation, manual inputs aur hardware status ko real verified measurements ke barabar nahi maana jaana chahiye.

- [APK install, rebuild aur limitations](RELEASE_GUIDE.md)
- [Backend setup / HTTPS deployment](backend/README.md)
- [Pi hardware configuration / acceptance checks](backend/HARDWARE_SETUP.md)
- [Pi offline detection, sound and queued sync](backend/OFFLINE_EDGE_SETUP.md)
- [Legitimate CAPTCHA integration and test keys](backend/CAPTCHA_SETUP.md)
- [Verification results](VERIFICATION.md)

## App development

Flutter 3.47.7 / Dart 3.13.5, JDK 21 aur configured Android SDK use karein.

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

Release APK ke liye private release signing configuration restore karke `scripts/build_release.sh` run karein. Source archive mein signing keys, provider secrets, local environment files, build caches aur private database include nahi hone chahiye.

## Security

Original archive mein expose hue provider keys ko revoke/rotate karein. Provider keys backend par rahein; app mein hard-code na karein. APK ko apna authenticated HTTPS backend URL aur owner credential settings se dein. Pump ko internet se directly unauthenticated expose na karein. Real electrical safety ke liye independent rated protection aur qualified commissioning required hai.
