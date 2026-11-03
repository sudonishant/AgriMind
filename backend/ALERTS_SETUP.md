# Owner-authenticated real-camera email alerts

SMTP/Gemini credentials sirf backend par rakhein. `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_FROM`, aur `SMTP_SECURITY=starttls` ya `ssl` configure karein. Gmail ke liye fresh app password use karein, ordinary account password nahi. Koi OTP/HMAC secret required nahi hai. Exposed old keys revoke/rotate karein; `.env` public Git/APK/logs mein nahi jaana chahiye.

Settings aur manual check-now endpoints par existing owner `X-API-Key` required hai; recipient email ownership ko verify ya claim nahi kiya jata. Sirf syntactically valid address ko owner explicitly save/enable kare aur periodic AI snapshot upload ke liye consent de, tabhi alert delivery hoti hai. Yeh trusted single-owner farm deployment hai, public multi-tenant SaaS authentication nahi; koi phone/SMS flow nahi hai. SMTP acceptance actual inbox delivery ki guarantee nahi hai.

## Free Gemini provider

```dotenv
AGRIMIND_AI_PROVIDER=gemini
GEMINI_API_KEY=your-private-server-key
GEMINI_TEXT_MODEL=gemini-3.1-flash-lite
ALERTS_INTERVAL_SECONDS=60
ALERTS_COOLDOWN_SECONDS=300
```

`gemini-3.1-flash-lite` allowlisted hai. Selected model official pricing mein free-tier eligible hai; billing-disabled Google project use karein. Generic API key billing state independently prove nahi karti. Quotas/service outages par request fail hoti hai; automatic paid/OpenRouter fallback nahi hota. Google free-tier snapshots ko product improvement ke liye use kar sakta hai. Images mein private faces/sensitive information avoid karein aur periodic upload consent samajh kar enable karein. Full-time high-volume monitoring ki free quota mein guarantee nahi hai.

Legacy OpenRouter support sirf owner ke explicit `AGRIMIND_AI_PROVIDER=openrouter` selection par hai; is supplied free-only configuration mein uski key ki zaroorat nahi hai.

## Real monitoring

Periodic alerts ke liye `AGRIMIND_MODE=hardware`, configured authenticated HTTPS Pi edge (`AGRIMIND_PI_EDGE_URL`, distinct `AGRIMIND_PI_TOKEN`), actual camera aur working SMTP/Gemini chahiye. Default simulation mode real detections/alerts ka substitute nahi hai.

Ek snapshot per interval classify hota hai; result har saved, valid, enabled aur consented recipient ko separately route hota hai. Cooldown recipient + event kind par apply hota hai. Failed email cooldown consume nahi karta. Ek backend worker/process use karein; multiple replicas independent monitors chala sakti hain. Defaults interval 60 seconds (minimum 30), cooldown 300 seconds hain. Database named volume persist aur back up karein.

`POST /api/alerts/check-now` saved enabled, consented recipient ke liye actual Pi frame leta hai. App edited unsaved address par check disable karti hai aur exact saved destination confirm karti hai. Consent/enable changes server par sync honi chahiye; pending/offline withdrawal ka warning aaye to server monitor band hua assume na karein. Address change existing doosre subscriptions automatically delete nahi karta; old recipients ko separately disable karein.

Yeh periodic snapshots hain, continuous video detection nahi. Human presence aur recognized animal species supported hain, lekin har species, lighting ya event ki guaranteed recognition nahi. Face/person identity aur intent inference supported nahi hain. Short events snapshots ke beech miss ho sakte hain. Real camera, representative cases, correct recipient inbox, SMTP failure, cooldown aur consent withdrawal ko live deployment par test karein.
