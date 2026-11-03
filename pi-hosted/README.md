# AgriMind: Pi par backend, camera aur email alerts

Yeh **deployment-ready preparation package** hai, live installation ka proof nahi. Pi ka model, camera, OS aur access abhi nahi mila hai. Original signed APK v1.2.0 badla nahi gaya; uske HTTPS backend URL aur API key settings se yeh backend connect hota hai.

## Kya Pi par chalega

Python API, SQLite history, YOLOX-Nano local animal/human detection, annotated live scan aur Gmail SMTP alerts Pi par chalenge. Ek monitor camera ka eklauta owner rahega; stream, snapshot aur alert classifier usi fresh preview ko use karenge. Video history record nahi hoti: latest annotated frame RAM mein replace hota hai. API/edge event databases persistent storage par rehte hain.

**No billing setup, no card, no paid host, no cloud AI key.** Pi, SD card/storage, bijli aur internet aapke apne resources hain. Gemini chat/live voice, cloud leaf diagnosis aur keyed weather default se unavailable hain; yeh package unke liye billing ya credentials enable nahi karta.

**Important trade-off:** local detector ke labels limited hain (COCO-trained model); har animal species pehchanne ka daava nahi. False positives/negatives ho sakte hain. Email ko safety/alarm guarantee mat samjhein. Horn, strobe aur pump outputs explicit disabled hain. Wiring/polarity/safety commissioning ke bina enable na karein.

## Pi ki zaroori details

Deployment se pehle Pi model + RAM, Raspberry Pi OS release + 32/64-bit, camera (CSI model ya USB), SSH address/user + authorized access, aur Wi-Fi/Ethernet ki availability chahiye. Is installer ka target **64-bit Raspberry Pi OS Bookworm, system Python 3.11** hai. Dusre OS/Python par installer rukta hai; bina review OS reflash/upgrade na karein. Pi 4/5 practical starting point hai; actual FPS, RAM aur temperature Pi par measure honge, promise nahi kiye gaye.

## 1. Install — sirf target Pi par

Package extract karke `AgriMind` directory mein:

```sh
sudo bash pi-hosted/install.sh
```

Installer apt/PyPI se packages leta hai. Koi cloud account, Tailscale enrollment ya public port nahi banata. NumPy/OpenCV/Picamera2 OS apt packages se aate hain aur venv `--system-site-packages` use karta hai; camera/libcamera ABI ko mix na karein. Is venv mein baad mein `backend/requirements.txt` install na karein. Raspberry Pi ka [official Picamera2 guidance](https://github.com/raspberrypi/picamera2#installation) bhi apt installation recommend karta hai.

Code `/opt/agrimind/backend`, configuration `/etc/agrimind/agrimind.env`, API DB `/var/lib/agrimind/agrimind.sqlite3`, detection outbox `/var/lib/agrimind-edge/events.sqlite3`, latest preview `/run/agrimind-edge/scan.json` par hota hai. Har installation par distinct random API aur edge tokens generate hote hain; archive mein secrets nahi hain. Existing installation ko installer overwrite nahi karta.

Default CSI/Picamera2 hai. USB camera ke liye:

```sh
sudoedit /etc/agrimind/agrimind.env
# Set EDGE_CAMERA_BACKEND=v4l2 and EDGE_CAMERA=/dev/video0
sudo systemctl restart agrimind-monitor agrimind-edge agrimind-api
```

Actual camera path verify karein. CSI camera check ke liye Pi OS ka `rpicam-hello --list-cameras` (ya installed OS ka equivalent) use karein. Camera ka connector/power sirf safely powered-off Pi par badlein.

## 2. App ke liye trusted private HTTPS

Android app plain HTTP ya untrusted self-signed HTTPS accept nahi karta. Recommended optional route: **Pi aur phone ko same Tailscale private network mein**, phir Tailscale Serve se trusted HTTPS. Custom domain, router port-forward ya public cloud host ki zaroorat nahi. Phone par Tailscale connected rehna chahiye, mobile data par bhi. Existing VPN se conflict ho sakta hai.

Tailscale ka [Personal plan](https://tailscale.com/docs/account/manage-plans/free-plans-discounts) personal use ke liye free plan deta hai. Sirf applicable free plan use karein; card/paid trial/upgrade maange to ruk jaayein. Yeh package account enroll ya plan change nahi karta. Institutional/commercial use ke liye eligibility alag ho sakti hai.

Owner ki approval se Pi par official Tailscale package install karke sign in karein. Pehle existing installation/network policies jaanchein; existing account replace na karein. Is task ke liye exit node, route advertisement, SSH feature ya Funnel enable na karein. Pi par:

```sh
sudo systemctl enable --now tailscaled
sudo tailscale up --accept-routes=false --hostname=agrimind-pi
# Sign-in / device approval owner completes.
sudo tailscale serve status
# Existing Serve configuration ho to replace karne se pehle review karein.
sudo tailscale serve --bg --https=443 http://127.0.0.1:8000
sudo tailscale serve status
```

CLI jo actual `https://agrimind-pi.<your-tailnet>.ts.net` URL dikhaye wahi use karein; placeholder copy na karein. HTTPS/MagicDNS consent ki zaroorat pad sakti hai. [HTTPS certificate consent](https://tailscale.com/docs/how-to/set-up-https-certificates) mein device/tailnet DNS name public certificate-transparency ledger mein aata hai, camera/service public nahi hota. Sensitive hostname na rakhein. Owner ki approval ke bina consent/policy change nahi karna.

[Serve](https://tailscale.com/docs/features/tailscale-serve) private tailnet tak access rakhta hai; **Funnel use na karein**. Tailnet access policy ko sirf authorized owner/phone tak restrict karke review karein, unrelated peers ke liye access broaden na karein. [`--bg` Serve configuration](https://tailscale.com/docs/reference/tailscale-cli/serve) daemon restart/reboot par resume hoti hai; actual Pi reboot test phir bhi zaroori hai. Pi ko internet/Tailscale control service chahiye; restricted/relay path par video throughput kam ho sakta hai.

API sirf `127.0.0.1:8000` par bind hoti hai. Edge sirf `127.0.0.1:8443` par authenticated HTTPS hai. Locally generated edge certificate ko sirf backend ki CA bundle trust karti hai; phone par yeh certificate install nahi karna. TLS verification disable nahi ki gayi. Edge certificate monthly timer se expiry se pehle rotate hota hai.

## 3. Existing APK ko connect karein

AgriMind v1.2.0 app mein **Raspberry Pi Hub** settings kholein. Actual Tailscale HTTPS URL ko backend endpoint mein aur Pi ke `AGRIMIND_API_TOKEN` ko **Backend API key (stored securely)** field mein daalein. Token ko owner Pi par `/etc/agrimind/agrimind.env` se padhein; chat/screenshot mein post na karein. **Edge token app mein nahi daalna.** Save/connect karke real live scan verify karein. Phone ke Tailscale app mein same authorized network connected ho.

## 4. Gmail SMTP alerts, bina cloud inference

Saved sender credentials available hain; deployment ke waqt unhein secure channel se Pi environment mein set kiya ja sakta hai. Is archive mein real email/password/key nahi hai, aur koi test email nahi bheji gayi.

```sh
sudoedit /etc/agrimind/agrimind.env
# SMTP_USERNAME=<saved Gmail sender address>
# SMTP_FROM=<same Gmail sender address>
# SMTP_PASSWORD=<saved Gmail app password>
# SMTP_HOST=smtp.gmail.com / SMTP_PORT=587 / SMTP_SECURITY=starttls
sudo systemctl restart agrimind-api
```

Gmail app-password/account permission aur SMTP egress ki live validity verify karni hogi. Ordinary Gmail password use na karein. `AGRIMIND_ALERT_CLASSIFIER=local_scan` local detections se presence nikalta hai, Gemini/OpenRouter ko request nahi karta. Yeh mode **annotated real frame** use karta hai; stale/missing frame par unavailable hota hai.

App mein owner recipient email set karke **Save / sync** karein, alerts/periodic-check consent enable karein, phir actual manual alert check aur delivery verify karein. Consent label purane APK mein AI/camera processing keh sakta hai; is configuration mein classifier local hai. Periodic interval default 60 seconds, same-event cooldown 300 seconds; duplicate suppression aur email/provider limits apply hote hain. Local classifier current fresh frame ko periodic interval par check karta hai; do checks ke beech briefly dikhne wala animal miss ho sakta hai. User recipient/consent set hone tak background mail nahi bheji jaati.

## 5. Commissioning checklist

```sh
sudo /opt/agrimind/venv/bin/python /opt/agrimind/check.py
sudo systemctl status agrimind-api agrimind-edge agrimind-monitor --no-pager
sudo journalctl -u agrimind-monitor -u agrimind-api -n 80 --no-pager
sudo ss -ltnp
```

Check: real fresh frames, annotated stream in phone, unauthorized API/edge rejection, no exposed ports 8000/8443 on LAN/public address, private trusted HTTPS from phone, no actuator output, actual SMTP receipt for the configured recipient, persistence after restart, recovery after a planned reboot, camera unplug/stale-frame failure, sustained temperature/FPS and SD free space. Device ownership, tailnet key expiry and network access policy bhi review karein. Screenshots mein tokens ya recipient secrets expose na karein.

Offline monitor model/camera error par process alive reh sakta hai lekin status unavailable hoga; sirf `systemctl active` camera success nahi hai. Health script real snapshot/scan response bhi check karti hai. Local detections outbox mein persist hain; API history sync default se disabled hai, isliye app ki API event list mein har offline detection automatic dikhne ka daava nahi. Future sync ko actual private HTTPS URL + owner API token se separately commission karein.

## Backups aur recovery

Daily 03:15 **Pi ki configured local timezone** mein native systemd backup timer chalega, 5-minute randomized delay aur missed-run recovery ke saath. SQLite online-backup API consistent copies banati hai; local copies 14 din rakhti hai. Certificate timer monthly hai. Yeh timers abhi sirf files hain; target Pi par installer run hone ke baad enable honge.

```sh
sudo systemctl start agrimind-backup
sudo systemctl list-timers 'agrimind-*'
sudo ls -lh /var/lib/agrimind/backups
```

Backups same SD card par hain: SD failure se protection ke liye owner ko encrypted/off-device copy karni hogi. DB backup camera video nahi rakhta. Config `/etc/agrimind/agrimind.env` aur TLS private key secret hain; unka backup separately encrypted rakhein. Restore: services stop karein, current files ka backup lein, chosen SQLite copy restore karke `agrimind:agrimind` ownership verify karein, services restart aur health check karein. Config/API token lose/change hone par phone pairing update karni padegi.

## Abhi kya verify nahi hua

Sandbox software tests real Pi hardware tests nahi hain. Target architecture dependency install, camera capture/FPS, Tailscale enrollment/HTTPS, Gmail delivery, phone connectivity aur reboot recovery abhi pending hain. Is guide ko live deployment completion na samjhein.
