> **Historical record — v1.2.0 only.** Yeh document original `com.agrimind.ai.agrimind_app` release ka verification/install record hai. Current tree **v2.4.0+10** (`com.agrimind.agrimind_v2`) hai aur iske security properties alag hain (LAN HTTP allowed, ESP32 node commissioning, naya auth model). Current setup ke liye [README.md](README.md) aur [SECURITY.md](SECURITY.md) dekhein. Neeche ke claims current build par apply **nahi** hote.

# AgriMind AI v1.2.0 — install aur live setup

## Naya kya hai

Clean midnight-forest / lime UI, simple dashboard aur mobile navigation ke saath Hindi/English support hai. Fake camera samples, simulator controls aur synthetic telemetry ko normal interface se remove kiya gaya hai; data na ho to unavailable/not connected dikhaya jata hai. **Email OTP verification hata diya gaya hai. Phone/SMS OTP nahi hai.** Email sirf optional human/animal detection alerts ke liye hai. Owner API credential aur backend authentication ab bhi required hain; OTP hatane ka matlab pump ko public karna nahi hai.

Yeh signed Android **release candidate** hai, physical farm commissioning ka certificate nahi. Naye install par sample khet/crop/area aur fake GPS defaults nahi dikhaye jate; apni actual details setup mein bharein.

## APK install aur setup

Naya APK install karein. Same release signing identity se previous v1.1.0 ko update kiya ja sakta hai; different-certificate/debug APK update reject ho sakta hai. Uninstall se local data mit sakta hai, isliye pehle zaroori details note karein. Private signing backup future updates ke liye sambhaal kar rakhein.

Farmer/field details save karein. Live services ke liye actual **HTTPS backend URL aur owner API credential** configure karein. Gemini key ya Gmail app password app mein na daalein; woh sirf backend par rehte hain. Email alert address optional hai. Alerts chahiye to valid recipient, explicit consent aur enabled settings backend par save karein. Inbox ownership OTP se verify nahi hoti; address sahi type karna owner ki responsibility hai.

## Real device location

Dashboard par location action tap karne par Android foreground location permission maangi jati hai. Permission allow karne aur actual device fix milne ke baad hi coordinates/accuracy dikhte hain. Approximate location bhi phone ke permission choice ke mutabik aa sakti hai. Permission denied, permanently denied, location service off ya timeout par clear status dikhna chahiye; sample coordinates ya IP-based guess fallback nahi hai. Background location permission/tracking nahi maanga jata.

Device location aapke phone ki jagah hai, zaroori nahi ki aapke khet ki jagah ho. Weather ke liye coordinates use/send karne se pehle sahi field par hone ki tasdeeq karein. GPS location milna weather-provider setup ka replacement nahi hai; backend/weather key unavailable ho to forecast unavailable hi rahega.

## HTTPS ke liye kya chahiye?

Internet-accessible backend host chahiye jo **durable database storage, HTTPS/WebSocket aur alert email delivery** support kare. Hosting provider ka valid HTTPS URL kaafi hai; custom domain optional hai. Self-hosted Caddy route ke liye DNS hostname, server access, Docker Compose aur inbound ports 80/443 chahiye.

Public production HTTPS backend **abhi deploy nahi hua**. Koi paid hosting start nahi ki gayi. Render Free ko working farm backend nahi maana gaya: [official restrictions](https://render.com/docs/free) ke mutabik Gmail SMTP ports 465/587 blocked hain aur restart/spin-down par local SQLite data kho jata hai. OTP removal ke baad bhi Gmail detection alerts aur saved settings ke liye yeh restrictions relevant hain. Temporary development forwarding ko permanent hosting na samjhein.

Detailed setup: [HTTPS deployment guide](backend/DEPLOYMENT_HTTPS.md).

1. Server par Docker aur Compose install karein; DNS hostname ko server IP par point karein.
2. Backend folder mein private `.env` rakhein. `AGRIMIND_HOSTNAME` ko actual DNS hostname se replace karein. `api.example.com` placeholder hai. Supplied private owner-config archive ko Git/public source mein upload na karein.
3. `docker compose up --build -d` run karein. Caddy HTTPS certificate provision karta hai; SQLite named volume mein persist hota hai.
4. Backend directory se `python scripts/check_https.py https://your-hostname` run karein. Yeh certificate-verified public health check hai; actuator, email ya AI request nahi bhejta.
5. App mein same HTTPS URL aur `.env` ka `AGRIMIND_API_TOKEN` use karein. Database ka separate private backup rakhein.

Owner credential trusted farm installation ke liye hai, per-user public login nahi. Public multi-tenant deployment ke liye independent identity gateway aur per-user authorization chahiye. Original archive mein expose hue provider keys ko revoke/rotate karein.

## Gemini — free tier only

Backend par billing-disabled Google AI Studio project ki key configure karein:

```dotenv
AGRIMIND_AI_PROVIDER=gemini
GEMINI_TEXT_MODEL=gemini-3.1-flash-lite
GEMINI_LIVE_MODEL=gemini-3.1-flash-live-preview
```

Model allowlists aur quota/error handling preserve hain; automatic paid-provider fallback nahi hai. Generic key se project billing status prove nahi hota: billing disabled rakhein. Quota/model unavailable ho to request fail hogi. Availability aur free quotas permanent guarantee nahi hain. Free-tier data product improvement ke liye use ho sakta hai; private faces/sensitive information share na karein. [Official pricing](https://ai.google.dev/gemini-api/docs/pricing).

AI Chat se live voice/camera kholein. Audio/data-use consent required hai; camera default off aur separate consent ke baad hi on hota hai. Phone ko permanent key ke badle single-use short-lived token milta hai. Session maximum five minutes, no automatic reconnect/paid fallback. AI pump/equipment operate nahi karti. Actual phone par microphone, speaker, camera permissions, mute/end/background aur network-loss behavior acceptance-test karein.

## Human/animal email alerts

[Alert setup](backend/ALERTS_SETUP.md) follow karein. Sender TLS SMTP credentials sirf server par rehte hain. Valid recipient, enabled setting aur snapshot-upload consent chahiye. Email verification/OTP flow nahi hai. Edited, unsaved address par check-now ya delivery ko saved address ki confirmation na samjhein.

Actual alerts ke liye real Pi camera, authenticated hardware-mode edge bridge aur working vision/SMTP services chahiye. Snapshot ek baar classify hota hai aur enabled/consented saved recipients ko cooldown ke saath bheja jata hai. Default interval 60 seconds, recipient/event cooldown 300 seconds; free-tier quotas periodic monitoring ko limit kar sakti hain. SMTP acceptance inbox receipt ka proof nahi hai.

Har species, lighting condition ya event detect hone ki guarantee nahi. Yeh face identification nahi hai. Periodic snapshots continuous video detection nahi hain; beech ke events miss ho sakte hain. Demo wildlife controls physical detection/defense success ka proof nahi hain.

## Offline ka matlab: powered Pi, phone diary nahi

Owner ka intended offline setup yeh hai: ek baar model, camera, local storage aur output wiring configure ho jaye, to powered Raspberry Pi internet ke bina local animal inference aur bounded sound command chala sake. Phone app ya Gemini ko continuously online rehna local inference ke liye zaroori nahi hona chahiye. Is release ke edge-worker setup aur limitations [Pi offline guide](backend/OFFLINE_EDGE_SETUP.md) mein hain. Worker/GPIO ko actual Pi par install, explicitly arm aur physically test karna abhi baaki hai; sirf APK install karne se yeh activate nahi hota.

Pi par events pehle durable local outbox mein save hote hain. Valid HTTPS backend connection lautne par authenticated, duplicate-safe sync se metadata owner ke backend tak bheja ja sakta hai. App ka Audit tab synced Pi event history dikhata hai; generic offline diary is feature ka substitute nahi hai. Sound-command report actual awaaz, animal retreat ya guaranteed crop protection ka proof nahi. Human detection par deterrent sound default se trigger nahi hota.

Internet ke bina email, cloud Gemini aur remote-phone delivery nahi chalegi. Pi ko power chahiye; power loss mein software monitoring nahi chalegi. Queue storage finite hai aur actual Pi storage/power-loss acceptance test required hai. Generic COCO model har local species—jaise nilgai ya wild boar—ke liye trained detector ka replacement nahi.

## Phone par continuous Pi scan video

Camera tab ke Pi scan-view mein owner Start/Stop se authenticated HTTPS MJPEG stream chala sakta hai. Frames par local detector ke actual OpenCV boxes, label aur model confidence hote hain; fabricated scan lines, sample animals ya fake FPS nahi. Video Pi ki real capture/inference rate par aata hai—smooth 25/30 FPS ki guarantee nahi. Valid naya frame milne se pehle “connecting” aur feed rukne par stale/disconnected dikhna chahiye. Tab chhodne ya app background hone par viewer stop hota hai; Pi ka local detector alag chalta rehta hai.

Live video ke liye Pi se backend tak secure reachable connection aur phone ka network chahiye. Latest preview frame staging video recording nahi hai; event-sync metadata-only hai. Owner ki explicit video request par camera imagery Pi aur configured backend se phone tak aati hai; is video path mein Gemini call nahi hoti. Mobile-data/bandwidth use hoga. Actual camera stream, proxy buffering, network loss aur physical Pi performance deployment acceptance mein test karni hongi.

## CAPTCHA: legitimate testing aur production validation

[CAPTCHA setup](backend/CAPTCHA_SETUP.md) mein official test keys aur server-side validation integration hai. Test keys **production protection nahi** hain. Real deployment ke liye owner-controlled challenge hostname aur production site/secret keys configure karni hongi. Provider secret backend-only hai. APK ke har route par CAPTCHA automatically enforced ya deployed hone ka claim nahi; protected form integration aur actual domain acceptance ke bina ise active na samjhein. CAPTCHA bypassing implement nahi ki gayi.

## Real weather aur pump

Weather ke liye separate WeatherAPI key aur correct field location chahiye. Gemini key weather key ka replacement nahi. Missing/stale forecast aur manual inputs verified measurements nahi hain.

[Hardware setup](backend/HARDWARE_SETUP.md) qualified technician ke saath follow karein. GPIO/relay polarity, calibrated sensors/flow, isolation, dry-run/overload protection aur emergency stop verify karein. Planning flow measured flow ya pump-start permission nahi hai. Field profiles physical valve/zone switching prove nahi karte.

Boot/restart interlock ko explicit fresh-safe reset chahiye; reset pump start nahi karta. Safety latch toggle se clear nahi hota. OFF-state preflight aur running checks alag hain. Network failure ko physical OFF confirmation na samjhein. Independent rated electrical interlocks aur maximum-runtime watchdog zaroori hain; software har stuck relay, wiring, power ya host failure ko prevent nahi kar sakta.

## Source se rebuild

Flutter 3.47.7 / Dart 3.13.5, JDK 21 aur compatible Android SDK use karein. `pubspec.lock` preserve karein. Private signing backup se keystore aur `android/key.properties` restore karein; actual keystore path match karein. Public Git mein signing files commit na karein.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

Ya `scripts/build_release.sh` use karein. Output: `build/app/outputs/flutter-apk/app-release.apk`. Missing release signing par build fail hoti hai; debug-signing fallback nahi.

## Release acceptance

Automated tests actual phone, inbox delivery, deployed HTTPS/WebSocket aur physical farm acceptance ka replacement nahi. Motor isolated rakhkar restart persistence, unauthorized API rejection, saved alert-recipient isolation, consent/cooldown, mic/camera grant/deny, call cancellation/background aur network loss verify karein. Technician ke saath real trips, explicit reset, watchdog, power restart aur physical metered litres test karein. [Actual verification results](VERIFICATION.md).
