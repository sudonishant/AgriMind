"""Modern, Pi-free Smart Farm Command Center & WhatsApp UI for AgriMind AI."""
from __future__ import annotations


def render_dashboard_html(
    lan_url: str = "",
    tunnel_url: str = "",
    *,
    static_slate_mode: bool = False,
) -> str:
    """Return the modern AgriMind dashboard HTML (usable both live and on Zoho Catalyst Slate)."""
    default_hub = tunnel_url or lan_url or ""
    logo_src = "agrimind_logo.png" if static_slate_mode else "/assets/agrimind_logo.png"
    ai_href = "ai.html" if static_slate_mode else "/ai"

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <meta name="theme-color" content="#050b09" />
  <link rel="manifest" href="manifest.json" />
  <title>AgriMind AI — Smart Farm Command Center</title>
  <style>
    :root {{
      --bg: #050b09;
      --bg-glow: radial-gradient(circle at 12% 8%, rgba(16, 185, 129, 0.16), transparent 42%),
                 radial-gradient(circle at 88% 15%, rgba(56, 189, 248, 0.13), transparent 40%),
                 radial-gradient(circle at 50% 95%, rgba(16, 185, 129, 0.08), transparent 45%);
      --glass: rgba(13, 24, 21, 0.86);
      --glass-2: rgba(18, 33, 29, 0.92);
      --border: rgba(52, 211, 153, 0.18);
      --text: #ecfdf5;
      --muted: #94a3b8;
      --emerald: #10b981;
      --emerald-bright: #34d399;
      --cyan: #38bdf8;
      --amber: #f59e0b;
      --red: #ef4444;
      --wa-green: #25d366;
      --wa-bg: #0b141a;
      --wa-bubble-in: #202c33;
      --wa-bubble-out: #005c4b;
    }}
    * {{ box-sizing: border-box; }}
    body {{
      margin: 0;
      font-family: 'Inter', 'Segoe UI', Roboto, system-ui, -apple-system, sans-serif;
      background-color: var(--bg);
      background-image: var(--bg-glow);
      background-attachment: fixed;
      color: var(--text);
      padding: 20px 16px 40px;
      line-height: 1.5;
    }}
    .shell {{ max-width: 1280px; margin: 0 auto; }}

    .navbar {{
      display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 16px;
      padding: 16px 22px; background: var(--glass); backdrop-filter: blur(16px);
      border: 1px solid var(--border); border-radius: 20px; margin-bottom: 20px;
      box-shadow: 0 18px 40px -12px rgba(0, 0, 0, 0.65);
    }}
    .brand {{ display: flex; align-items: center; gap: 14px; }}
    .logo-ring {{
      width: 54px; height: 54px; border-radius: 50%; display: grid; place-items: center;
      background: linear-gradient(135deg, rgba(16,185,129,0.35), rgba(56,189,248,0.25));
      box-shadow: 0 0 24px rgba(16, 185, 129, 0.35);
    }}
    .logo-ring img {{ width: 46px; height: 46px; border-radius: 50%; object-fit: cover; }}
    .brand h1 {{ margin: 0; font-size: 20px; font-weight: 800; letter-spacing: -0.4px; }}
    .brand .sub {{
      font-size: 11px; font-weight: 700; letter-spacing: 0.7px; color: var(--emerald-bright);
      text-transform: uppercase;
    }}
    .nav-actions {{ display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }}
    .field {{
      background: rgba(5, 11, 9, 0.85); color: var(--text); border: 1px solid var(--border);
      padding: 9px 12px; border-radius: 11px; font-size: 12.5px; outline: none;
    }}
    .field:focus {{ border-color: var(--emerald-bright); }}
    button {{
      cursor: pointer; border: none; border-radius: 11px; font-weight: 700; font-size: 12.5px;
      padding: 9px 15px; transition: transform 0.12s, filter 0.15s;
      display: inline-flex; align-items: center; gap: 6px;
    }}
    button:hover {{ filter: brightness(1.08); }}
    button:active {{ transform: scale(0.97); }}
    .btn-emerald {{ background: linear-gradient(135deg, #10b981, #059669); color: #022c22; }}
    .btn-cyan {{ background: linear-gradient(135deg, #38bdf8, #0284c7); color: #041d2e; }}
    .btn-wa {{ background: linear-gradient(135deg, #25d366, #128c7e); color: #022c22; }}
    .btn-amber {{ background: linear-gradient(135deg, #fbbf24, #d97706); color: #451a03; }}
    .btn-red {{ background: linear-gradient(135deg, #f87171, #dc2626); color: #fff; }}
    .btn-ghost {{
      background: rgba(30, 41, 59, 0.65); color: #e2e8f0;
      border: 1px solid rgba(148, 163, 184, 0.2);
    }}

    .pill {{
      display: inline-flex; align-items: center; gap: 6px; padding: 5px 11px;
      border-radius: 999px; font-size: 11px; font-weight: 800; letter-spacing: 0.3px;
      background: rgba(30, 41, 59, 0.8); color: var(--muted);
    }}
    .pill.ok {{ background: rgba(16, 185, 129, 0.16); color: #34d399; border: 1px solid rgba(16,185,129,0.4); }}
    .pill.warn {{ background: rgba(245, 158, 11, 0.16); color: #fbbf24; border: 1px solid rgba(245,158,11,0.4); }}
    .pill.err {{ background: rgba(239, 68, 68, 0.16); color: #f87171; border: 1px solid rgba(239,68,68,0.4); }}

    .kpi-grid {{
      display: grid; grid-template-columns: repeat(auto-fit, minmax(240px, 1fr));
      gap: 16px; margin-bottom: 20px;
    }}
    .kpi {{
      background: var(--glass); border: 1px solid var(--border); border-radius: 18px;
      padding: 18px; display: flex; align-items: center; justify-content: space-between; gap: 14px;
      box-shadow: 0 10px 30px -12px rgba(0, 0, 0, 0.5);
    }}
    .kpi label {{
      display: block; font-size: 11px; font-weight: 800; color: var(--muted);
      text-transform: uppercase; letter-spacing: 0.6px;
    }}
    .kpi .num {{ font-size: 25px; font-weight: 900; margin-top: 3px; letter-spacing: -0.5px; }}
    .kpi small {{ font-size: 11.5px; color: var(--muted); display: block; margin-top: 2px; }}

    .ring-wrap {{ position: relative; width: 72px; height: 72px; flex-shrink: 0; }}
    .ring-wrap svg {{ transform: rotate(-90deg); width: 72px; height: 72px; }}
    .ring-label {{
      position: absolute; inset: 0; display: grid; place-items: center;
      font-size: 13px; font-weight: 900; color: var(--cyan);
    }}

    .main-grid {{
      display: grid; grid-template-columns: 1.15fr 0.85fr; gap: 18px;
    }}
    @media (max-width: 960px) {{
      .main-grid {{ grid-template-columns: 1fr; }}
    }}
    .stack {{ display: flex; flex-direction: column; gap: 18px; }}
    .card {{
      background: var(--glass); backdrop-filter: blur(12px);
      border: 1px solid var(--border); border-radius: 20px; padding: 20px;
      box-shadow: 0 14px 36px -14px rgba(0, 0, 0, 0.6);
    }}
    .card-hdr {{
      display: flex; justify-content: space-between; align-items: center; gap: 10px;
      margin-bottom: 14px;
    }}
    .card-hdr h2 {{ margin: 0; font-size: 15.5px; font-weight: 800; color: #f8fafc; }}

    .cam-hud {{
      position: relative; width: 100%; aspect-ratio: 16 / 10; background: #030706;
      border-radius: 14px; border: 1px solid var(--border); overflow: hidden;
      display: flex; align-items: center; justify-content: center;
    }}
    .cam-hud img {{ width: 100%; height: 100%; object-fit: cover; display: none; }}
    .cam-placeholder {{ text-align: center; padding: 24px; color: var(--muted); font-size: 13px; }}
    .cam-overlay-top {{
      position: absolute; top: 10px; left: 10px; right: 10px;
      display: flex; justify-content: space-between; pointer-events: none;
    }}
    .hud-tag {{
      background: rgba(5, 11, 9, 0.78); backdrop-filter: blur(8px);
      border: 1px solid rgba(52, 211, 153, 0.35); padding: 4px 10px;
      border-radius: 8px; font-size: 11px; font-weight: 700;
    }}

    /* WhatsApp Linked Device QR Box + Studio */
    .wa-link-panel {{
      display: flex; flex-wrap: wrap; gap: 14px; align-items: center;
      background: rgba(37, 211, 102, 0.08); border: 1px solid rgba(37, 211, 102, 0.25);
      border-radius: 14px; padding: 12px; margin-bottom: 12px;
    }}
    .wa-qr-frame {{
      width: 124px; height: 124px; border-radius: 12px; background: #fff;
      display: grid; place-items: center; overflow: hidden; flex-shrink: 0;
    }}
    .wa-qr-frame img {{ width: 100%; height: 100%; object-fit: contain; display: none; }}
    .wa-box {{
      background: var(--wa-bg); border: 1px solid rgba(37, 211, 102, 0.28);
      border-radius: 16px; overflow: hidden;
    }}
    .wa-top {{
      background: #1f2c34; padding: 10px 14px; display: flex; justify-content: space-between;
      align-items: center; border-bottom: 1px solid rgba(255,255,255,0.06);
    }}
    .wa-chat {{
      height: 200px; overflow-y: auto; padding: 12px; display: flex; flex-direction: column; gap: 8px;
      background-image: radial-gradient(rgba(255,255,255,0.03) 1px, transparent 0);
      background-size: 18px 18px;
    }}
    .wa-msg {{
      max-width: 88%; padding: 8px 11px; border-radius: 10px; font-size: 12.5px;
      white-space: pre-wrap; word-break: break-word; line-height: 1.4;
    }}
    .wa-out {{ align-self: flex-end; background: var(--wa-bubble-out); color: #e9edef; }}
    .wa-in {{ align-self: flex-start; background: var(--wa-bubble-in); color: #e9edef; }}
    .wa-chips {{ display: flex; flex-wrap: wrap; gap: 6px; padding: 8px 12px; background: #141e24; }}
    .chip {{
      background: rgba(37, 211, 102, 0.14); color: #4ade80; border: 1px solid rgba(37,211,102,0.3);
      padding: 4px 10px; border-radius: 999px; font-size: 11px; font-weight: 700; cursor: pointer;
    }}
    .wa-input-row {{ display: flex; gap: 8px; padding: 10px; background: #1f2c34; }}
    .wa-input-row input {{ flex: 1; background: #2a3942; border: none; color: #fff; padding: 9px 12px; border-radius: 999px; font-size: 12.5px; outline: none; }}

    .btn-row {{ display: flex; flex-wrap: wrap; gap: 8px; margin-top: 10px; }}
    .history-grid {{
      display: grid; grid-template-columns: repeat(auto-fill, minmax(155px, 1fr)); gap: 10px;
    }}
    .cap-card {{
      background: var(--glass-2); border: 1px solid var(--border); border-radius: 12px;
      overflow: hidden; font-size: 11px;
    }}
    .cap-card img {{ width: 100%; height: 105px; object-fit: cover; display: block; }}
    .cap-meta {{ padding: 8px; }}
    .mono {{
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 11.5px;
      background: rgba(5, 11, 9, 0.9); border: 1px solid var(--border);
      padding: 7px 10px; border-radius: 9px; word-break: break-all; color: #a7f3d0;
    }}
    .footer {{
      margin-top: 26px; text-align: center; font-size: 12px; color: var(--muted);
      padding: 14px; border-top: 1px solid var(--border);
    }}
    .footer strong {{ color: var(--emerald-bright); }}
    #toast {{
      position: fixed; bottom: 20px; right: 20px; background: #0f241d; color: #ecfdf5;
      padding: 12px 18px; border-radius: 12px; border: 1px solid var(--emerald-bright);
      box-shadow: 0 12px 28px rgba(0,0,0,0.6); display: none; z-index: 999; font-weight: 700; font-size: 13px;
    }}
  </style>
</head>
<body>
<div class="shell">
  <!-- TOP NAVBAR -->
  <div class="navbar">
    <div class="brand">
      <div class="logo-ring">
        <img src="{logo_src}" alt="AgriMind AI" />
      </div>
      <div>
        <h1>AgriMind AI</h1>
        <div class="sub">Smart Farm &bull; Edge AI Vision &bull; WhatsApp Control</div>
      </div>
    </div>

    <div class="nav-actions">
      <input class="field" type="text" id="hubUrlInput" placeholder="Edge Hub URL (https://... or http://ip:8080)" style="min-width:230px;" />
      <input class="field" type="password" id="tokenInput" placeholder="Hub Access Token" style="min-width:170px;" />
      <button class="btn-emerald" onclick="connectHub()">Connect</button>
      <button id="alexaWakeBtn" class="btn-amber" type="button" onclick="toggleWakeListener()">&#127908; Hey AgriMind: OFF</button>
      <a href="{ai_href}" style="text-decoration:none;"><button class="btn-cyan" type="button">AI Crop Scanner</button></a>
      <span id="connPill" class="pill warn">Locked</span>
    </div>
  </div>

  <!-- ALEXA-STYLE VOICE ASSISTANT BAR -->
  <div id="voiceBar" style="display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:10px; padding:12px 18px; background:rgba(13,24,21,0.78); border:1px solid var(--border); border-radius:16px; margin-bottom:18px;">
    <div style="display:flex; align-items:center; gap:10px; flex:1; min-width:240px;">
      <span id="voiceOrb" class="pill warn">Voice Idle</span>
      <span id="voiceTranscript" style="font-size:12.5px; color:#cbd5e1;">Say <b>&quot;Hey AgriMind&quot;</b> (or tap Speak) for Pump, Status, Leaf Check, or Siren!</span>
    </div>
    <div style="display:flex; gap:8px; align-items:center; flex-wrap:wrap;">
      <button class="btn-emerald" style="padding:7px 12px; font-size:12px;" onclick="askVoiceOnce()">Speak Command</button>
      <button class="btn-red" style="padding:7px 12px; font-size:12px;" id="liveMicBtn" onclick="toggleLiveMic()">Live Mic: OFF</button>
      <button class="btn-ghost" style="padding:7px 12px; font-size:12px;" id="ttsToggleBtn" onclick="toggleTts()">Voice Reply: ON</button>
    </div>
  </div>

  <!-- HERO KPI ROW -->
  <div class="kpi-grid">
    <div class="kpi">
      <div>
        <label>Soil Moisture</label>
        <div class="num" id="soilKpi">--</div>
        <small id="soilMeta">Waiting for ESP32 sensor</small>
      </div>
      <div class="ring-wrap">
        <svg viewBox="0 0 72 72">
          <circle cx="36" cy="36" r="30" fill="none" stroke="rgba(56,189,248,0.16)" stroke-width="7" />
          <circle id="soilRing" cx="36" cy="36" r="30" fill="none" stroke="#38bdf8" stroke-width="7"
                  stroke-linecap="round" stroke-dasharray="188.5" stroke-dashoffset="188.5" />
        </svg>
        <div class="ring-label" id="soilRingTxt">--%</div>
      </div>
    </div>

    <div class="kpi">
      <div>
        <label>Irrigation Motor Pump</label>
        <div class="num" id="pumpKpi">UNKNOWN</div>
        <div class="btn-row" style="margin-top:8px;">
          <button class="btn-emerald" style="padding:6px 12px; font-size:11.5px;" onclick="sendPump('start')">Start</button>
          <button class="btn-red" style="padding:6px 12px; font-size:11.5px;" onclick="sendPump('stop')">Stop</button>
        </div>
      </div>
      <span id="pumpBadge" class="pill warn">Locked</span>
    </div>

    <div class="kpi">
      <div>
        <label>Edge AI Vision &amp; Leaf Watch</label>
        <div class="num" id="aiKpi" style="font-size:21px;">YOLOX-80 + Leaf</div>
        <small id="aiDetMeta">Camera awaiting connection</small>
        <small id="leafKpiMeta" style="display:block; color:var(--emerald-bright); margin-top:2px;">Leaf Health: --</small>
      </div>
      <span id="camBadge" class="pill warn">Waiting</span>
    </div>

    <div class="kpi">
      <div>
        <label>WhatsApp Control</label>
        <div class="num" id="waKpi" style="font-size:21px; color:var(--wa-green);">Ready</div>
        <small id="waMeta">QR Link &bull; Cloud API &bull; Commands</small>
      </div>
      <button class="btn-wa" style="padding:8px 12px;" onclick="connectWaQr()">Link QR</button>
    </div>
  </div>

  <!-- MAIN WORKSPACE -->
  <div class="main-grid">
    <!-- LEFT COLUMN: CAMERA + CAPTURES -->
    <div class="stack">
      <div class="card">
        <div class="card-hdr">
          <h2>Live AI Perimeter Camera</h2>
          <div style="display:flex; flex-wrap:wrap; gap:6px;">
            <button id="feedToggleBtn" class="btn-amber" onclick="toggleLiveFeed()">Live: ON</button>
            <button id="aiOverlayBtn" class="btn-cyan" onclick="toggleAiOverlay()">AI Boxes: ON</button>
            <button class="btn-emerald" onclick="scanLiveFrame()">Analyze Frame (AI)</button>
            <button class="btn-ghost" onclick="downloadSnapshot()">Snapshot</button>
          </div>
        </div>
        <div class="cam-hud">
          <img id="liveCamImg" alt="Live camera stream" />
          <div id="camPlaceholder" class="cam-placeholder">
            <div style="font-size:28px; margin-bottom:6px;">&#128249;</div>
            Enter your Hub URL &amp; Access Token at the top to stream the live camera feed &amp; AI detections.
          </div>
          <div class="cam-overlay-top">
            <span class="hud-tag" id="hudCamStatus">OFFLINE</span>
            <span class="hud-tag" id="hudDetStatus" style="color:var(--emerald-bright);">PERIMETER: --</span>
          </div>
        </div>
        <div id="aiScanOut" style="margin-top:12px; font-size:13px; color:#cbd5e1; white-space:pre-wrap;"></div>
      </div>

      <div class="card">
        <div class="card-hdr">
          <h2>Saved Intrusion &amp; Wildlife Captures (<span id="capTotal">0</span>)</h2>
          <button class="btn-ghost" onclick="loadHistory()">Reload</button>
        </div>
        <div id="historyGrid" class="history-grid">
          <div style="color:var(--muted); font-size:12.5px;">Connect hub to view recorded frames and 4-sec videos.</div>
        </div>
      </div>
    </div>

    <!-- RIGHT COLUMN: WHATSAPP HERMES-STYLE CONTROL + DETERRENT + ESP32 -->
    <div class="stack">
      <div class="card">
        <div class="card-hdr">
          <h2>WhatsApp Remote Control (Hermes-Style)</h2>
          <span id="waQrBadge" class="pill warn">Disconnected</span>
        </div>

        <!-- QR Linked Device Panel -->
        <div class="wa-link-panel">
          <div class="wa-qr-frame">
            <img id="waQrImg" alt="WhatsApp QR" />
            <span id="waQrPlaceholder" style="color:#0f172a; font-size:11px; font-weight:800; padding:8px; text-align:center;">Click Link QR to pair WhatsApp</span>
          </div>
          <div style="flex:1; min-width:170px;">
            <strong style="font-size:13px; color:#ecfdf5;">Scan QR in WhatsApp Linked Devices</strong>
            <div id="waPhoneStatus" style="font-size:11.5px; color:#94a3b8; margin:4px 0 8px;">
              Message yourself <b>STATUS</b>, <b>PHOTO</b>, <b>PUMP ON</b>, <b>SIREN</b> from anywhere once linked!
            </div>
            <div style="display:flex; flex-wrap:wrap; gap:6px;">
              <button class="btn-wa" style="padding:6px 11px; font-size:11.5px;" onclick="connectWaQr()">Generate QR</button>
              <button class="btn-red" style="padding:6px 11px; font-size:11.5px;" onclick="disconnectWaQr()">Unlink</button>
              <button class="btn-amber" id="waAlertBtn" style="padding:6px 11px; font-size:11.5px;" onclick="toggleWaAlerts()">Auto Photo Alert: OFF</button>
              <button class="btn-ghost" id="waReplyAllBtn" style="padding:6px 11px; font-size:11.5px;" onclick="toggleWaReplyAll()">Reply All Chats: ON</button>
            </div>
          </div>
        </div>

        <div class="wa-box">
          <div class="wa-top">
            <div>
              <strong style="font-size:13px; color:#e9edef;">Live Command Console</strong>
              <div style="font-size:10.5px; color:#8696a0;">Linked QR &bull; Meta Cloud API &bull; Twilio Webhook</div>
            </div>
            <button class="btn-wa" style="padding:5px 10px; font-size:11px;" onclick="sendWaCmd('STATUS')">Quick Status</button>
          </div>
          <div class="wa-chat" id="waChatLog">
            <div class="wa-msg wa-in">Namaste Kisan! Send <b>STATUS</b>, <b>PHOTO</b>, <b>PUMP ON</b>, <b>PUMP OFF</b>, <b>SCAN</b>, <b>SIREN</b>, or <b>HELP</b> on WhatsApp or right here.</div>
          </div>
          <div class="wa-chips">
            <span class="chip" onclick="sendWaCmd('STATUS')">STATUS</span>
            <span class="chip" onclick="sendWaCmd('PUMP ON')">PUMP ON</span>
            <span class="chip" onclick="sendWaCmd('PUMP OFF')">PUMP OFF</span>
            <span class="chip" onclick="sendWaCmd('SCAN')">SCAN</span>
            <span class="chip" onclick="sendWaCmd('SIREN')">SIREN</span>
            <span class="chip" onclick="sendWaCmd('HELP')">HELP</span>
          </div>
          <div class="wa-input-row">
            <input type="text" id="waInput" placeholder="Type command (e.g. motor chalu karo / status)..." onkeydown="if(event.key==='Enter') sendWaInput()" />
            <button class="btn-wa" onclick="sendWaInput()">Send</button>
          </div>
        </div>

        <div style="margin-top:12px;">
          <label style="font-size:11px; color:var(--muted); font-weight:700;">WEBHOOK URL (OPTIONAL CLOUD API / TWILIO):</label>
          <div class="mono" id="waWebhookBox" style="margin-top:4px;">Connect hub to generate webhook URL</div>
          <div style="display:flex; gap:8px; margin-top:8px;">
            <input class="field" type="text" id="waPhoneInput" placeholder="Allowed Phone (+9198...)" style="flex:1;" />
            <button class="btn-ghost" onclick="saveWaPhone()">Save Number</button>
          </div>
        </div>
      </div>

      <div class="card">
        <div class="card-hdr">
          <h2>Bio-Acoustic Deterrent &amp; ESP32 Setup</h2>
          <button id="autoDeterBtn" class="btn-amber" onclick="toggleAutoDeter()">Auto Deter: --</button>
        </div>
        <div class="btn-row" style="margin-top:0;">
          <button class="btn-ghost" onclick="testSound('voice_tiger_roar')">Tiger Roar</button>
          <button class="btn-ghost" onclick="testSound('voice_dog_bark')">Dog Bark</button>
          <button class="btn-ghost" onclick="testSound('voice_hawk_screech')">Hawk Screech</button>
          <button class="btn-ghost" onclick="testSound('voice_bee_hive_buzz')">Beehive Buzz</button>
          <button class="btn-ghost" onclick="testSound('voice_firecracker')">Firecracker</button>
          <button class="btn-ghost" onclick="testSound('voice_dhol_beat')">Dhol Beat</button>
          <button class="btn-ghost" onclick="testSound('voice_hi_intruder')">AI Hindi Alert</button>
          <button class="btn-red" onclick="stopSound()">Stop Audio</button>
        </div>

        <hr style="border:none; border-top:1px solid var(--border); margin:16px 0;" />

        <label style="font-size:11px; color:var(--muted); font-weight:700;">ACTIVITY LOG (WHAT ACTION &amp; WHY):</label>
        <div id="activityFeed" style="max-height:170px; overflow-y:auto; margin-top:6px; display:flex; flex-direction:column; gap:6px; font-size:12px;">
          <div style="color:var(--muted);">Waiting for hub activity...</div>
        </div>

        <hr style="border:none; border-top:1px solid var(--border); margin:16px 0;" />

        <label style="font-size:11px; color:var(--muted); font-weight:700;">ESP32 WI-FI CONTROLLER (SOLO NODE):</label>
        <div style="display:flex; gap:8px; margin-top:6px;">
          <input class="field" type="text" id="espUrlInput" placeholder="http://esp32.local or http://10.58.106.x" style="flex:1;" />
          <button class="btn-cyan" onclick="saveEspUrl()">Link ESP32</button>
        </div>
        <small id="espActiveMeta" style="color:var(--muted); display:block; margin-top:5px;">Not linked</small>

        <hr style="border:none; border-top:1px solid var(--border); margin:16px 0;" />

        <label style="font-size:11px; color:var(--muted); font-weight:700;">OPENROUTER FAST FREE AI POOL &amp; SIREN GATE (70-80%):</label>
        <div style="display:flex; flex-wrap:wrap; gap:8px; margin-top:6px;">
          <input class="field" type="password" id="orKeysInput" placeholder="Paste OpenRouter key(s), comma-separated" style="flex:1; min-width:190px;" />
          <select class="field" id="sirenThreshSelect" title="Auto-siren confirmation confidence">
            <option value="0.70">Siren Gate: 70%</option>
            <option value="0.72" selected>Siren Gate: 72%</option>
            <option value="0.75">Siren Gate: 75%</option>
            <option value="0.80">Siren Gate: 80%</option>
          </select>
          <button class="btn-emerald" onclick="saveAiSettings()">Save AI</button>
        </div>
        <small id="aiKeyMeta" style="color:var(--muted); display:block; margin-top:5px;">OpenRouter keys: not checked yet</small>

        <div style="margin-top:12px;">
          <label style="font-size:11px; color:var(--muted); font-weight:700;">MOBILE APK &amp; CLOUD ENDPOINTS:</label>
          <div class="mono" style="margin-top:4px;">LAN HTTP: {lan_url or "Connect local hub to see LAN IP"}</div>
          <div class="mono" style="margin-top:6px;">HTTPS URL: {tunnel_url or "Available via Cloudflare Tunnel"}</div>
        </div>
      </div>
    </div>
  </div>

  <div class="footer">
    <strong>AgriMind AI</strong> &mdash; Autonomous Edge Vision, Smart Irrigation &amp; WhatsApp Farm Automation &bull;
    Team: <strong>Prem Soumya</strong> &bull; <strong>Akhilesh Kumar</strong> &bull; <strong>Lav Kumar</strong> &bull; <strong>Rishav Rajnish</strong>
  </div>
</div>

<div id="toast"></div>

<script>
const DEFAULT_HUB = "{default_hub}";
const IS_LOCAL_HUB = window.location.protocol.startsWith('http') &&
  !window.location.hostname.includes('onslate') &&
  !window.location.hostname.includes('catalyst');
let HUB_URL = localStorage.getItem('agrimind_hub_url') || (IS_LOCAL_HUB ? window.location.origin : DEFAULT_HUB);
let TOKEN = localStorage.getItem('agrimind_hub_token') || '';
let autoDeterEnabled = true;
let waAutoAlertEnabled = false;
let waReplyAllEnabled = true;
let ttsEnabled = true;
let wakeActive = false;
let speechRec = null;
let statusTimer = null;
let camTimer = null;
let lastBlobUrl = null;

function toast(msg) {{
  const el = document.getElementById('toast');
  el.innerText = msg;
  el.style.display = 'block';
  setTimeout(() => {{ el.style.display = 'none'; }}, 3000);
}}

function syncInputs() {{
  document.getElementById('hubUrlInput').value = HUB_URL;
  document.getElementById('tokenInput').value = TOKEN;
  const whBase = (HUB_URL || window.location.origin).replace(/\\/+$/, '');
  document.getElementById('waWebhookBox').innerText = whBase + '/api/whatsapp/webhook';
}}

function connectHub() {{
  const u = document.getElementById('hubUrlInput').value.trim().replace(/\\/+$/, '');
  const t = document.getElementById('tokenInput').value.trim();
  if (u) {{ HUB_URL = u; localStorage.setItem('agrimind_hub_url', HUB_URL); }}
  if (t) {{ TOKEN = t; localStorage.setItem('agrimind_hub_token', TOKEN); }}
  syncInputs();
  if (!TOKEN) {{ toast('Enter your Hub Access Token to connect'); return; }}
  toast('Connecting to AgriMind Hub...');
  startPolling();
}}

async function apiFetch(path, opts = {{}}) {{
  const base = (HUB_URL || window.location.origin).replace(/\\/+$/, '');
  const headers = Object.assign({{}}, opts.headers || {{}});
  if (TOKEN) headers['Authorization'] = 'Bearer ' + TOKEN;
  const res = await fetch(base + path, Object.assign({{}}, opts, {{ headers }}));
  if (res.status === 401) {{
    document.getElementById('connPill').className = 'pill err';
    document.getElementById('connPill').innerText = 'Unauthorized';
    throw new Error('Invalid or missing token');
  }}
  return res;
}}

async function refreshStatus() {{
  if (!TOKEN) return;
  try {{
    const res = await apiFetch('/api/status');
    const data = await res.json();
    document.getElementById('connPill').className = 'pill ok';
    document.getElementById('connPill').innerText = 'Online · ' + (data.device_id || 'Hub');

    const camOk = data.camera && data.camera.connected;
    const dets = (data.camera && data.camera.detections) || [];
    document.getElementById('camBadge').className = camOk ? 'pill ok' : 'pill err';
    document.getElementById('camBadge').innerText = camOk ? 'Live' : 'Offline';
    document.getElementById('hudCamStatus').innerText = camOk ? 'LIVE CAMERA' : 'CAMERA OFFLINE';
    document.getElementById('hudDetStatus').innerText = dets.length ? ('DETECTED: ' + dets.join(', ').toUpperCase()) : 'PERIMETER: CLEAR';
    document.getElementById('aiDetMeta').innerText = dets.length ? ('Objects: ' + dets.join(', ')) : 'No objects in view';
    const leaf = data.leaf_analysis || {{}};
    const leafEl = document.getElementById('leafKpiMeta');
    if (leafEl) {{
      leafEl.innerText = leaf.leaf_detected
        ? ('Leaf Health: ' + leaf.health_score + '/100 (' + leaf.status + ')')
        : 'Leaf Health: No leaf in frame';
    }}
    const sg = data.siren_gate || {{}};
    if (sg.min_confidence) {{
      const sel = document.getElementById('sirenThreshSelect');
      if (sel && document.activeElement !== sel) {{
        sel.value = Number(sg.min_confidence).toFixed(2);
      }}
    }}
    const orInfo = data.openrouter || {{}};
    const aiKeyMeta = document.getElementById('aiKeyMeta');
    if (aiKeyMeta) {{
      aiKeyMeta.innerText = orInfo.configured
        ? ('OpenRouter Ready: ' + (orInfo.key_count || 0) + ' rotating key(s) ' + (orInfo.key_previews || []).join(', ') + (orInfo.last_used_model ? (' · Last: ' + orInfo.last_used_model) : ''))
        : 'OpenRouter keys: not set (offline YOLOX & Leaf CV active)';
    }}

    const soil = data.sensors && data.sensors.esp32_soil_moisture;
    const ring = document.getElementById('soilRing');
    if (soil && soil.state === 'fresh') {{
      const pct = Math.max(0, Math.min(100, Number(soil.estimated_percent || 0)));
      document.getElementById('soilKpi').innerText = pct + '%';
      document.getElementById('soilMeta').innerText = soil.category.toUpperCase() + ' · ADC ' + soil.raw_adc;
      document.getElementById('soilRingTxt').innerText = pct + '%';
      ring.style.strokeDashoffset = (188.5 - (188.5 * pct) / 100).toFixed(1);
    }} else {{
      document.getElementById('soilKpi').innerText = '--';
      document.getElementById('soilMeta').innerText = (soil && soil.reason) || 'Awaiting ESP32';
      document.getElementById('soilRingTxt').innerText = '--%';
      ring.style.strokeDashoffset = '188.5';
    }}

    const pKnown = data.pump && data.pump.state_known;
    const pState = pKnown ? data.pump.state.toUpperCase() : 'UNKNOWN';
    document.getElementById('pumpKpi').innerText = pState;
    document.getElementById('pumpBadge').className = pKnown ? (pState === 'ON' ? 'pill ok' : 'pill warn') : 'pill warn';
    document.getElementById('pumpBadge').innerText = pKnown ? 'ESP32 Linked' : 'No ESP32';

    const btRes = await apiFetch('/api/bluetooth/status');
    const bt = await btRes.json();
    autoDeterEnabled = !!bt.automatic_alerts_enabled;
    document.getElementById('autoDeterBtn').innerText = 'Auto Deter: ' + (autoDeterEnabled ? 'ON' : 'OFF');

    const espRes = await apiFetch('/api/esp32/config');
    const esp = await espRes.json();
    document.getElementById('espActiveMeta').innerText = esp.active_url ? ('Active ESP32: ' + esp.active_url) : 'ESP32 not detected on network';
    if (esp.esp32_url && !document.getElementById('espUrlInput').value) {{
      document.getElementById('espUrlInput').value = esp.esp32_url;
    }}

    await refreshWhatsAppStatus();
  }} catch (_) {{}}
}}

async function refreshWhatsAppStatus() {{
  try {{
    const waRes = await apiFetch('/api/whatsapp/config');
    const wa = await waRes.json();
    if (wa.owner_phone && !document.getElementById('waPhoneInput').value) {{
      document.getElementById('waPhoneInput').value = wa.owner_phone;
    }}
    waAutoAlertEnabled = !!wa.auto_alert_enabled;
    waReplyAllEnabled = wa.reply_all_chats !== false;
    document.getElementById('waAlertBtn').innerText = 'Auto Photo Alert: ' + (waAutoAlertEnabled ? 'ON' : 'OFF');
    const raBtn = document.getElementById('waReplyAllBtn');
    if (raBtn) raBtn.innerText = 'Reply All Chats: ' + (waReplyAllEnabled ? 'ON' : 'Allowlist');

    const qrRes = await apiFetch('/api/whatsapp/qr-status');
    const qr = await qrRes.json();
    const badge = document.getElementById('waQrBadge');
    const kpi = document.getElementById('waKpi');
    const qrImg = document.getElementById('waQrImg');
    const qrPh = document.getElementById('waQrPlaceholder');
    const stText = document.getElementById('waPhoneStatus');

    if (qr.state === 'connected') {{
      badge.className = 'pill ok';
      badge.innerText = 'Linked';
      kpi.innerText = 'Linked';
      qrImg.style.display = 'none';
      qrPh.style.display = 'block';
      qrPh.innerText = 'Linked: ' + (qr.phone || 'WhatsApp Ready');
      stText.textContent = '';
      stText.appendChild(document.createTextNode('Connected to '));
      const phoneBold = document.createElement('b');
      phoneBold.textContent = qr.phone || 'WhatsApp';
      stText.appendChild(phoneBold);
      stText.appendChild(document.createTextNode('. Text STATUS, PHOTO, PUMP ON from your phone!'));
    }} else if (qr.state === 'qr' && qr.qr_data_url) {{
      badge.className = 'pill warn';
      badge.innerText = 'Scan QR';
      kpi.innerText = 'Scan QR';
      qrImg.src = qr.qr_data_url;
      qrImg.style.display = 'block';
      qrPh.style.display = 'none';
      stText.innerText = 'Open WhatsApp > Linked Devices > Link a Device and scan this QR code.';
    }} else if (qr.state === 'connecting') {{
      badge.className = 'pill warn';
      badge.innerText = 'Connecting...';
      qrImg.style.display = 'none';
      qrPh.style.display = 'block';
      qrPh.innerText = 'Connecting WhatsApp...';
    }} else {{
      badge.className = 'pill warn';
      badge.innerText = qr.available === false ? 'Bridge Offline' : 'Disconnected';
      qrImg.style.display = 'none';
      qrPh.style.display = 'block';
      qrPh.innerText = qr.available === false ? 'QR Bridge not running' : 'Click Generate QR';
    }}
  }} catch (_) {{}}
}}

async function connectWaQr() {{
  if (!TOKEN) {{ toast('Connect hub with token first'); return; }}
  try {{
    await apiFetch('/api/whatsapp/qr-connect', {{ method: 'POST', body: '{{}}', headers: {{ 'Content-Type': 'application/json' }} }});
    toast('Starting WhatsApp QR session...');
    setTimeout(refreshWhatsAppStatus, 1200);
  }} catch (e) {{ toast(e.message); }}
}}

async function disconnectWaQr() {{
  if (!TOKEN) return;
  try {{
    await apiFetch('/api/whatsapp/qr-disconnect', {{ method: 'POST', body: '{{}}', headers: {{ 'Content-Type': 'application/json' }} }});
    toast('WhatsApp unlinked');
    refreshWhatsAppStatus();
  }} catch (e) {{ toast(e.message); }}
}}

async function toggleWaAlerts() {{
  if (!TOKEN) return;
  try {{
    await apiFetch('/api/whatsapp/config', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{ auto_alert_enabled: !waAutoAlertEnabled }})
    }});
    toast('WhatsApp auto photo alerts ' + (!waAutoAlertEnabled ? 'ENABLED' : 'PAUSED'));
    refreshWhatsAppStatus();
  }} catch (e) {{ toast(e.message); }}
}}

let liveFeedRunning = true;
let aiOverlayEnabled = true;
let camLoopActive = false;
let fpsFrames = 0;
let fpsLastTime = performance.now();
let currentFps = 0;

function toggleLiveFeed() {{
  liveFeedRunning = !liveFeedRunning;
  document.getElementById('feedToggleBtn').innerText = 'Live: ' + (liveFeedRunning ? 'ON' : 'PAUSED');
  if (liveFeedRunning && TOKEN && !camLoopActive) runCameraLoop();
}}

function toggleAiOverlay() {{
  aiOverlayEnabled = !aiOverlayEnabled;
  document.getElementById('aiOverlayBtn').innerText = 'AI Boxes: ' + (aiOverlayEnabled ? 'ON' : 'RAW');
}}

function downloadSnapshot() {{
  if (!lastBlobUrl) {{ toast('No camera frame captured yet'); return; }}
  const a = document.createElement('a');
  a.href = lastBlobUrl;
  a.download = 'agrimind-snapshot-' + Date.now() + '.jpg';
  a.click();
}}

async function refreshCamera() {{
  if (!TOKEN) return;
  try {{
    const endpoint = aiOverlayEnabled ? '/api/camera/annotated-frame' : '/api/camera/frame';
    const res = await apiFetch(endpoint);
    if (!res.ok) return;
    const blob = await res.blob();
    const url = URL.createObjectURL(blob);
    const img = document.getElementById('liveCamImg');
    img.src = url;
    img.style.display = 'block';
    document.getElementById('camPlaceholder').style.display = 'none';
    if (lastBlobUrl) URL.revokeObjectURL(lastBlobUrl);
    lastBlobUrl = url;

    fpsFrames += 1;
    const now = performance.now();
    if (now - fpsLastTime >= 1000) {{
      currentFps = (fpsFrames * 1000 / (now - fpsLastTime)).toFixed(1);
      fpsFrames = 0;
      fpsLastTime = now;
      document.getElementById('hudCamStatus').innerText = 'LIVE · ' + currentFps + ' FPS';
    }}
  }} catch (_) {{}}
}}

async function runCameraLoop() {{
  if (camLoopActive) return;
  camLoopActive = true;
  while (TOKEN && liveFeedRunning) {{
    await refreshCamera();
    await new Promise((r) => setTimeout(r, aiOverlayEnabled ? 180 : 80));
  }}
  camLoopActive = false;
}}

async function scanLiveFrame() {{
  try {{
    document.getElementById('aiScanOut').innerText = 'Running AI frame scan...';
    const res = await apiFetch('/api/ai/detect-frame');
    const d = await res.json();
    document.getElementById('aiScanOut').innerText = d.reading_hi || d.reading_en || JSON.stringify(d);
    loadHistory();
  }} catch (e) {{
    document.getElementById('aiScanOut').innerText = 'Scan failed: ' + e.message;
  }}
}}

function appendWaMsg(text, outgoing) {{
  const box = document.getElementById('waChatLog');
  const div = document.createElement('div');
  div.className = 'wa-msg ' + (outgoing ? 'wa-out' : 'wa-in');
  div.innerText = text;
  box.appendChild(div);
  box.scrollTop = box.scrollHeight;
}}

async function sendWaCmd(cmdText) {{
  if (!TOKEN) {{ toast('Connect hub with token first'); return; }}
  appendWaMsg(cmdText, true);
  try {{
    const res = await apiFetch('/api/whatsapp/command', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{ text: cmdText }})
    }});
    const d = await res.json();
    appendWaMsg(d.reply || 'Done', false);
    document.getElementById('waMeta').innerText = 'Last: ' + (d.action || cmdText);
    refreshStatus();
  }} catch (e) {{
    appendWaMsg('Error: ' + e.message, false);
  }}
}}

function sendWaInput() {{
  const inp = document.getElementById('waInput');
  const v = inp.value.trim();
  if (!v) return;
  inp.value = '';
  sendWaCmd(v);
}}

async function saveWaPhone() {{
  const phone = document.getElementById('waPhoneInput').value.trim();
  try {{
    await apiFetch('/api/whatsapp/config', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{ owner_phone: phone, allowed_phones: phone }})
    }});
    toast('Saved allowed WhatsApp number');
  }} catch (e) {{
    toast(e.message);
  }}
}}

async function testSound(soundId) {{
  try {{
    const res = await apiFetch('/api/bluetooth/test-play', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{ sound_id: soundId }})
    }});
    const d = await res.json();
    toast(d.ok ? ('Playing ' + soundId) : ('Error: ' + d.error));
  }} catch (e) {{ toast(e.message); }}
}}

async function stopSound() {{
  try {{
    await apiFetch('/api/bluetooth/stop', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: '{{}}'
    }});
    toast('Speaker stopped');
  }} catch (e) {{ toast(e.message); }}
}}

async function toggleAutoDeter() {{
  try {{
    const res = await apiFetch('/api/bluetooth/auto-toggle', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{ enabled: !autoDeterEnabled }})
    }});
    const d = await res.json();
    autoDeterEnabled = !!d.automatic_alerts_enabled;
    document.getElementById('autoDeterBtn').innerText = 'Auto Deter: ' + (autoDeterEnabled ? 'ON' : 'OFF');
  }} catch (e) {{ toast(e.message); }}
}}

async function saveEspUrl() {{
  const espUrl = document.getElementById('espUrlInput').value.trim();
  try {{
    await apiFetch('/api/esp32/config', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{ esp32_url: espUrl }})
    }});
    toast('ESP32 URL saved');
    refreshStatus();
  }} catch (e) {{ toast(e.message); }}
}}

async function sendPump(command) {{
  try {{
    const res = await apiFetch('/api/pump/command', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{ command, request_id: 'ui-' + Date.now() }})
    }});
    const d = await res.json();
    toast(d.accepted ? ('Pump ' + command.toUpperCase()) : ('Rejected: ' + d.reason));
    refreshStatus();
  }} catch (e) {{ toast(e.message); }}
}}

async function loadHistory() {{
  if (!TOKEN) return;
  try {{
    const res = await apiFetch('/api/safety/history?limit=8');
    const data = await res.json();
    document.getElementById('capTotal').innerText = data.total || 0;
    const grid = document.getElementById('historyGrid');
    grid.innerHTML = '';
    for (const c of (data.captures || [])) {{
      const card = document.createElement('div');
      card.className = 'cap-card';
      const labels = (c.detections || []).map(x => String(x.label || '')).join(', ');
      const imgEl = document.createElement('img');
      imgEl.alt = labels;
      const metaEl = document.createElement('div');
      metaEl.className = 'cap-meta';
      const lblEl = document.createElement('b');
      lblEl.textContent = labels;
      const tsEl = document.createElement('span');
      tsEl.style.color = '#94a3b8';
      tsEl.textContent = String(c.captured_at || '');
      const delBtn = document.createElement('button');
      delBtn.className = 'btn-red';
      delBtn.style.cssText = 'padding:4px 8px;margin-top:5px;font-size:10px;';
      delBtn.textContent = 'Delete';
      delBtn.addEventListener('click', () => delCap(c.capture_id));
      metaEl.append(lblEl, document.createElement('br'), tsEl, document.createElement('br'), delBtn);
      card.append(imgEl, metaEl);
      grid.appendChild(card);
      apiFetch(`/api/safety/history/${{encodeURIComponent(c.capture_id)}}/image`).then(r => r.blob()).then(b => {{
        imgEl.src = URL.createObjectURL(b);
      }}).catch(() => {{}});
    }}
    loadActivityEvents();
  }} catch (_) {{}}
}}

async function delCap(id) {{
  await apiFetch(`/api/safety/history/${{id}}`, {{ method: 'DELETE' }});
  loadHistory();
  loadActivityEvents();
  toast('Deleted capture');
}}

function encodeWav16k(floatBuf, sampleRate) {{
  const ratio = sampleRate / 16000;
  const outLen = Math.max(1, Math.floor(floatBuf.length / ratio));
  const buf = new ArrayBuffer(44 + outLen * 2);
  const view = new DataView(buf);
  const wStr = (off, s) => {{ for (let i = 0; i < s.length; i++) view.setUint8(off + i, s.charCodeAt(i)); }};
  wStr(0, 'RIFF'); view.setUint32(4, 36 + outLen * 2, true); wStr(8, 'WAVE'); wStr(12, 'fmt ');
  view.setUint32(16, 16, true); view.setUint16(20, 1, true); view.setUint16(22, 1, true);
  view.setUint32(24, 16000, true); view.setUint32(28, 32000, true);
  view.setUint16(32, 2, true); view.setUint16(34, 16, true); wStr(36, 'data');
  view.setUint32(40, outLen * 2, true);
  for (let i = 0; i < outLen; i++) {{
    const s = Math.max(-1, Math.min(1, floatBuf[Math.floor(i * ratio)] || 0));
    view.setInt16(44 + i * 2, s < 0 ? s * 0x8000 : s * 0x7FFF, true);
  }}
  return new Uint8Array(buf);
}}

let liveMicStream = null;
let liveMicCtx = null;
let liveMicBuf = [];
let liveMicTimer = null;

async function flushLiveMic() {{
  if (!liveMicBuf.length || !TOKEN) return;
  const total = liveMicBuf.reduce((a, b) => a + b.length, 0);
  if (total < 1600) {{ liveMicBuf = []; return; }}
  const merged = new Float32Array(total);
  let off = 0;
  for (const chunk of liveMicBuf) {{ merged.set(chunk, off); off += chunk.length; }}
  liveMicBuf = [];
  const wav = encodeWav16k(merged, liveMicCtx ? liveMicCtx.sampleRate : 16000);
  try {{
    await apiFetch('/api/audio/talk', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'audio/wav' }},
      body: wav
    }});
  }} catch (_) {{}}
}}

async function toggleLiveMic() {{
  const btn = document.getElementById('liveMicBtn');
  if (liveMicStream) {{
    if (liveMicTimer) clearInterval(liveMicTimer);
    liveMicTimer = null;
    await flushLiveMic();
    liveMicStream.getTracks().forEach(t => t.stop());
    liveMicStream = null;
    if (liveMicCtx) {{ liveMicCtx.close().catch(() => {{}}); liveMicCtx = null; }}
    btn.innerText = 'Live Mic: OFF';
    toast('Live Mic turned OFF');
    return;
  }}
  if (!TOKEN) {{ toast('Connect hub first'); return; }}
  try {{
    liveMicStream = await navigator.mediaDevices.getUserMedia({{ audio: true }});
    const Ctx = window.AudioContext || window.webkitAudioContext;
    liveMicCtx = new Ctx();
    const src = liveMicCtx.createMediaStreamSource(liveMicStream);
    const proc = liveMicCtx.createScriptProcessor(4096, 1, 1);
    proc.onaudioprocess = (ev) => {{
      if (liveMicStream) liveMicBuf.push(new Float32Array(ev.inputBuffer.getChannelData(0)));
    }};
    src.connect(proc);
    proc.connect(liveMicCtx.destination);
    liveMicTimer = setInterval(flushLiveMic, 1200);
    btn.innerText = 'Live Mic: ON (Speaking)';
    toast('Live Mic ON — speak into mic');
  }} catch (e) {{
    toast('Mic error: ' + e.message);
  }}
}}

async function loadActivityEvents() {{
  if (!TOKEN) return;
  try {{
    const res = await apiFetch('/api/events?limit=10');
    const data = await res.json();
    const feed = document.getElementById('activityFeed');
    const evs = data.events || [];
    if (!evs.length) {{ feed.innerHTML = '<div style="color:var(--muted);">No events recorded yet.</div>'; return; }}
    feed.innerHTML = '';
    for (const ev of evs) {{
      const row = document.createElement('div');
      row.style.cssText = 'padding:8px 10px; border-radius:10px; background:rgba(15,23,42,0.65); border:1px solid var(--border);';
      const title = document.createElement('div');
      title.style.cssText = 'font-weight:700; color:#e2e8f0;';
      title.textContent = ev.action_taken || (ev.event + (ev.accepted ? ' (OK)' : ' (Rejected)'));
      const sub = document.createElement('div');
      sub.style.cssText = 'color:var(--muted); margin-top:2px;';
      sub.textContent = 'Why: ' + (ev.reason || '--');
      row.appendChild(title);
      row.appendChild(sub);
      feed.appendChild(row);
    }}
  }} catch (_) {{}}
}}

async function toggleWaReplyAll() {{
  if (!TOKEN) return;
  try {{
    await apiFetch('/api/whatsapp/config', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{ reply_all_chats: !waReplyAllEnabled }})
    }});
    toast('WhatsApp Reply All: ' + (!waReplyAllEnabled ? 'ON' : 'Allowlist Only'));
    refreshWhatsAppStatus();
  }} catch (e) {{ toast(e.message); }}
}}

async function saveAiSettings() {{
  if (!TOKEN) {{ toast('Connect hub first'); return; }}
  const rawKeys = document.getElementById('orKeysInput').value.trim();
  const sirenThresh = parseFloat(document.getElementById('sirenThreshSelect').value || '0.72');
  const payload = {{ siren_min_confidence: sirenThresh }};
  if (rawKeys) payload.openrouter_keys = rawKeys;
  try {{
    const res = await apiFetch('/api/ai/config', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify(payload)
    }});
    const d = await res.json();
    document.getElementById('orKeysInput').value = '';
    toast('Saved AI Pool (' + (d.key_count || 0) + ' keys) & Siren >= ' + Math.round((d.siren_min_confidence || 0.72) * 100) + '%');
    refreshStatus();
  }} catch (e) {{ toast(e.message); }}
}}

function speakReply(text) {{
  if (!ttsEnabled || !('speechSynthesis' in window) || !text) return;
  try {{
    window.speechSynthesis.cancel();
    const u = new SpeechSynthesisUtterance(String(text).replace(/[*`🌾✅🛑📷🔊⚠️🚨🌿•]/g, ' ').slice(0, 320));
    u.lang = 'hi-IN';
    u.rate = 1.02;
    window.speechSynthesis.speak(u);
  }} catch (_) {{}}
}}

function toggleTts() {{
  ttsEnabled = !ttsEnabled;
  document.getElementById('ttsToggleBtn').innerText = 'Voice Reply: ' + (ttsEnabled ? 'ON' : 'OFF');
}}

function extractWakeCommand(transcript) {{
  const cleaned = String(transcript || '').trim();
  const re = /(?:hey|ok|hi|hello)?\\s*(?:agri\\s*mind|agrimind|antimind|anti\\s*mind)/i;
  const m = cleaned.match(re);
  if (!m) return null;
  return cleaned.slice(m.index + m[0].length).replace(/^[\\s,.:!?]+/, '').trim();
}}

async function dispatchVoiceQuery(queryText) {{
  if (!queryText) return;
  document.getElementById('voiceOrb').className = 'pill ok';
  document.getElementById('voiceOrb').innerText = 'Thinking...';
  document.getElementById('voiceTranscript').innerText = 'You: ' + queryText;
  if (!TOKEN) {{
    const msg = 'Please enter your Hub Access Token first to run voice commands.';
    document.getElementById('voiceTranscript').innerText = msg;
    speakReply(msg);
    return;
  }}
  try {{
    const res = await apiFetch('/api/ai/chat', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{ prompt: queryText, language: 'hi' }})
    }});
    const d = await res.json();
    const reply = d.reply || 'Command executed.';
    document.getElementById('voiceOrb').className = 'pill ok';
    document.getElementById('voiceOrb').innerText = 'AgriMind Ready';
    document.getElementById('voiceTranscript').innerText = reply;
    speakReply(reply);
    refreshStatus();
  }} catch (e) {{
    document.getElementById('voiceOrb').className = 'pill err';
    document.getElementById('voiceTranscript').innerText = 'Voice Error: ' + e.message;
  }}
}}

function askVoiceOnce() {{
  const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
  if (!SR) {{
    const manual = prompt('SpeechRecognition not supported in this browser. Type command for Hey AgriMind:');
    if (manual) dispatchVoiceQuery(manual);
    return;
  }}
  const rec = new SR();
  rec.lang = 'en-IN';
  rec.interimResults = false;
  document.getElementById('voiceOrb').className = 'pill ok';
  document.getElementById('voiceOrb').innerText = 'Listening...';
  rec.onresult = (ev) => {{
    const said = ev.results[0][0].transcript;
    const afterWake = extractWakeCommand(said);
    dispatchVoiceQuery(afterWake || said);
  }};
  rec.onerror = () => {{
    document.getElementById('voiceOrb').className = 'pill warn';
    document.getElementById('voiceOrb').innerText = 'Voice Idle';
  }};
  rec.start();
}}

function toggleWakeListener() {{
  const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
  if (!SR) {{
    toast('Browser Web Speech API unavailable — use Speak Command or Mobile App');
    return;
  }}
  wakeActive = !wakeActive;
  const btn = document.getElementById('alexaWakeBtn');
  if (!wakeActive) {{
    if (speechRec) try {{ speechRec.stop(); }} catch (_) {{}}
    btn.innerText = '🎙 Hey AgriMind: OFF';
    document.getElementById('voiceOrb').className = 'pill warn';
    document.getElementById('voiceOrb').innerText = 'Voice Idle';
    return;
  }}
  btn.innerText = '🎙 Hey AgriMind: ON';
  document.getElementById('voiceOrb').className = 'pill ok';
  document.getElementById('voiceOrb').innerText = 'Listening for "Hey AgriMind"';
  speechRec = new SR();
  speechRec.continuous = true;
  speechRec.interimResults = false;
  speechRec.lang = 'en-IN';
  speechRec.onresult = (ev) => {{
    const latest = ev.results[ev.results.length - 1][0].transcript;
    const afterWake = extractWakeCommand(latest);
    if (afterWake !== null) {{
      if (afterWake) {{
        dispatchVoiceQuery(afterWake);
      }} else {{
        document.getElementById('voiceTranscript').innerText = 'AgriMind Awake! Speak your command...';
        speakReply('Haan boliye, main sun raha hoon');
      }}
    }}
  }};
  speechRec.onend = () => {{
    if (wakeActive) try {{ speechRec.start(); }} catch (_) {{}}
  }};
  try {{ speechRec.start(); }} catch (_) {{}}
}}

function startPolling() {{
  if (statusTimer) clearInterval(statusTimer);
  refreshStatus();
  loadHistory();
  statusTimer = setInterval(refreshStatus, 4000);
  if (liveFeedRunning) runCameraLoop();
}}

syncInputs();
if (TOKEN) startPolling();
</script>
</body>
</html>"""


def render_ai_scanner_html(*, back_href: str = "/", static_slate_mode: bool = False) -> str:
    """Return secret-free AI crop & wildlife photo scanner HTML."""
    logo_src = "agrimind_logo.png" if static_slate_mode else "/assets/agrimind_logo.png"
    return f"""<!DOCTYPE html>
<html lang="hi">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>AgriMind AI — Crop &amp; Wildlife Scanner</title>
<style>
  body {{ font-family: 'Inter', system-ui, sans-serif; background: #050b09; color: #ecfdf5; margin: 0; padding: 20px; }}
  .wrap {{ max-width: 600px; margin: 0 auto; }}
  .card {{ background: rgba(13,24,21,0.92); border: 1px solid rgba(52,211,153,0.25); border-radius: 18px; padding: 20px; margin-bottom: 16px; }}
  .hdr {{ display: flex; align-items: center; gap: 12px; margin-bottom: 12px; }}
  .hdr img {{ width: 42px; height: 42px; border-radius: 50%; }}
  h1 {{ margin: 0; font-size: 20px; }}
  input, button {{ width: 100%; padding: 11px 12px; border-radius: 10px; font-size: 13.5px; box-sizing: border-box; }}
  input {{ background: #07110e; color: #ecfdf5; border: 1px solid rgba(52,211,153,0.25); margin-top: 8px; }}
  button {{ border: none; background: linear-gradient(135deg, #10b981, #059669); color: #022c22; font-weight: 800; margin-top: 12px; cursor: pointer; }}
  img#prev {{ max-width: 100%; max-height: 280px; border-radius: 12px; margin-top: 10px; display: none; }}
  pre {{ white-space: pre-wrap; background: #07110e; padding: 12px; border-radius: 10px; font-size: 13px; border: 1px solid rgba(52,211,153,0.2); }}
</style>
</head>
<body>
<div class="wrap">
  <div class="card">
    <div class="hdr">
      <img src="{logo_src}" alt="AgriMind" />
      <div>
        <h1>AgriMind AI Crop &amp; Wildlife Scanner</h1>
        <small style="color:#34d399;">Leaf Disease, Pest &amp; Intruder Vision</small>
      </div>
    </div>
    <input type="text" id="hub" placeholder="Edge Hub URL (https://... or http://ip:8080)" />
    <input type="password" id="tok" placeholder="Enter Hub Access Token" />
    <input type="file" id="fileInput" accept="image/*" capture="environment" onchange="previewFile(this)" />
    <img id="prev" alt="Preview" />
    <input type="text" id="prompt" value="इस फ़ोटो की पूरी जाँच करें, रोग/कीट या ख़तरा पहचानें और हिंदी में सलाह दें।" />
    <button onclick="scan()">Analyze Image (AI Vision)</button>
    <a href="{back_href}" style="display:block;text-align:center;margin-top:12px;color:#38bdf8;font-weight:700;text-decoration:none;">&larr; Back to Command Center</a>
  </div>
  <div class="card" id="outCard" style="display:none;">
    <pre id="out"></pre>
  </div>
</div>
<script>
let b64 = null;
const hubEl = document.getElementById('hub');
const tokEl = document.getElementById('tok');
hubEl.value = localStorage.getItem('agrimind_hub_url') || window.location.origin;
tokEl.value = localStorage.getItem('agrimind_hub_token') || '';
function previewFile(inp) {{
  const f = inp.files[0]; if (!f) return;
  const r = new FileReader();
  r.onload = e => {{ b64 = e.target.result.split(',')[1]; const p = document.getElementById('prev'); p.src = e.target.result; p.style.display = 'block'; }};
  r.readAsDataURL(f);
}}
async function scan() {{
  const hub = hubEl.value.trim().replace(/\\/+$/, '');
  const token = tokEl.value.trim();
  if (!token) {{ alert('Enter Hub Token first'); return; }}
  localStorage.setItem('agrimind_hub_url', hub);
  localStorage.setItem('agrimind_hub_token', token);
  const res = await fetch(hub + '/api/ai/detect-frame', {{
    method: 'POST',
    headers: {{ 'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json' }},
    body: JSON.stringify({{ image_base64: b64, prompt: document.getElementById('prompt').value, auto_deter: true, language: 'hi' }})
  }});
  const data = await res.json();
  document.getElementById('outCard').style.display = 'block';
  document.getElementById('out').innerText = (data.reading_hi || '') + "\\n\\n" + JSON.stringify(data, null, 2);
}}
</script>
</body>
</html>"""
