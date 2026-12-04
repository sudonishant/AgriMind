/*
 * AgriMind ESP32 Field Node - Soil Moisture Sensor + Wi-Fi Water Pump / Relay Switch
 * ===================================================================================
 * Works directly with the AgriMind Laptop Hub (laptop_hub/esp32_bridge.py) and the
 * Pi backend (Pi_Backend/agrimind_pi.py) over Wi-Fi.
 *
 * Wiring (ESP32 30/38-pin DevKit):
 * 1) Relay / Pump Module:
 *    - Relay VCC  --> ESP32 VIN (5V)
 *    - Relay GND  --> ESP32 GND
 *    - Relay IN   --> ESP32 GPIO 26   (Active-LOW: LOW = ON, HIGH = OFF)
 *
 * 2) Soil Moisture Sensor (Capacitive v1.2/v2.0 OR Analog 3-pin):
 *    - Sensor VCC --> ESP32 3.3V      (keeps ADC input inside the safe 0..3.3V range)
 *    - Sensor GND --> ESP32 GND
 *    - Sensor AOUT--> ESP32 GPIO 34   (ADC1_CH6 - reliable while Wi-Fi is active)
 *
 * SECURITY / SAFETY (read before deploying)
 * -----------------------------------------
 * - Every pump-changing request must carry the shared node token, either as
 *   `X-Node-Token: <token>` or `Authorization: Bearer <token>`. Read-only /status
 *   stays open so the hub can discover soil telemetry without credentials.
 * - Set NODE_TOKEN below to a long random string BEFORE flashing. The firmware
 *   refuses to actuate the relay while the placeholder token is unchanged.
 * - Set AP_PASS to a strong password. The fallback hotspot is only started when
 *   ENABLE_FALLBACK_AP is true.
 * - Pump mutations are POST-only. GET /pump/on|off are no longer accepted, so a
 *   browser prefetch, link preview, or CSRF cannot start the motor.
 * - A firmware watchdog force-stops the pump after MAX_PUMP_ON_MS so a crashed
 *   hub, lost Wi-Fi, or forgotten command cannot flood a field or burn a motor.
 *
 * Calibration: tune SOIL_WET_ADC & SOIL_DRY_ADC in the serial monitor for your probe.
 */

#include <WiFi.h>
#include <WebServer.h>
#include <ESPmDNS.h>

// Pins
const int RELAY_PIN = 26;   // Pump / Smart Switch Relay (Active LOW)
const int SOIL_PIN  = 34;   // Soil Moisture Analog Input (ADC1)
const int BUTTON_PIN = 0;   // On-board BOOT button for manual local toggle

const int RELAY_ON  = LOW;
const int RELAY_OFF = HIGH;

// Calibration (matches laptop_hub/esp32_bridge.py defaults)
const int SOIL_DRY_ADC = 4095;
const int SOIL_WET_ADC = 1050;

// ---------------------------------------------------------------------------
// Commissioning values: change these for your farm, then flash.
// ---------------------------------------------------------------------------
const char* NODE_TOKEN = "CHANGE_ME_TO_A_LONG_RANDOM_NODE_TOKEN";
const char* home_ssid  = "YOUR_WIFI_SSID";
const char* home_pass  = "YOUR_WIFI_PASSWORD";

// Fallback hotspot is OFF by default; enable only while commissioning.
const bool  ENABLE_FALLBACK_AP = false;
const char* ap_ssid = "AgriMind-Field-Node";
const char* ap_pass = "CHANGE_ME_STRONG_AP_PASSWORD";

// Hard safety limit on continuous pump runtime (15 minutes).
const unsigned long MAX_PUMP_ON_MS = 15UL * 60UL * 1000UL;

WebServer server(80);
bool pumpOn = false;
unsigned long pumpStartedAt = 0;

bool tokenIsCommissioned() {
  return strlen(NODE_TOKEN) >= 16 &&
         strcmp(NODE_TOKEN, "CHANGE_ME_TO_A_LONG_RANDOM_NODE_TOKEN") != 0;
}

bool requestAuthorized() {
  if (!tokenIsCommissioned()) return false;
  String supplied = "";
  if (server.hasHeader("X-Node-Token")) {
    supplied = server.header("X-Node-Token");
  } else if (server.hasHeader("Authorization")) {
    String auth = server.header("Authorization");
    if (auth.startsWith("Bearer ")) supplied = auth.substring(7);
  }
  supplied.trim();
  return supplied.length() > 0 && supplied.equals(NODE_TOKEN);
}

void sendUnauthorized() {
  server.send(401, "application/json",
              "{\"error\":\"unauthorized\",\"message\":\"Valid X-Node-Token required\"}");
}

void applyPumpState(bool on) {
  pumpOn = on;
  digitalWrite(RELAY_PIN, pumpOn ? RELAY_ON : RELAY_OFF);
  pumpStartedAt = (pumpOn ? millis() : 0);
}

int readSoilAdcAveraged(int samples = 8) {
  long sum = 0;
  for (int i = 0; i < samples; i++) {
    sum += analogRead(SOIL_PIN);
    delay(4);
  }
  return (int)(sum / samples);
}

int soilAdcToPercent(int rawAdc) {
  int clamped = constrain(rawAdc, SOIL_WET_ADC, SOIL_DRY_ADC);
  int pct = map(clamped, SOIL_DRY_ADC, SOIL_WET_ADC, 0, 100);
  return constrain(pct, 0, 100);
}

const char* soilCategory(int pct) {
  if (pct < 20) return "dry";
  if (pct < 70) return "moist";
  return "wet";
}

void sendStatusJson() {
  int raw = readSoilAdcAveraged();
  int pct = soilAdcToPercent(raw);
  const char* cat = soilCategory(pct);
  unsigned long remaining = 0;
  if (pumpOn) {
    unsigned long elapsed = millis() - pumpStartedAt;
    remaining = (elapsed >= MAX_PUMP_ON_MS) ? 0 : (MAX_PUMP_ON_MS - elapsed) / 1000UL;
  }
  String json = "{";
  json += "\"state\":" + String(pumpOn ? "true" : "false") + ",";
  json += "\"pump\":\"" + String(pumpOn ? "on" : "off") + "\",";
  json += "\"pump_state\":\"" + String(pumpOn ? "on" : "off") + "\",";
  json += "\"soil_raw\":" + String(raw) + ",";
  json += "\"soil_percent\":" + String(pct) + ",";
  json += "\"category\":\"" + String(cat) + "\",";
  json += "\"max_on_seconds_remaining\":" + String(remaining) + ",";
  json += "\"token_configured\":" + String(tokenIsCommissioned() ? "true" : "false") + ",";
  json += "\"ip\":\"" + WiFi.localIP().toString() + "\"";
  json += "}";
  server.send(200, "application/json", json);
}

// Pump mutations: POST + token only.
void handlePumpMutation(bool desired) {
  if (!requestAuthorized()) { sendUnauthorized(); return; }
  if (!tokenIsCommissioned()) {
    server.send(503, "application/json",
                "{\"error\":\"node_not_commissioned\",\"message\":\"Set NODE_TOKEN before enabling the relay\"}");
    return;
  }
  applyPumpState(desired);
  sendStatusJson();
}

void handleToggle() {
  if (!requestAuthorized()) { sendUnauthorized(); return; }
  applyPumpState(!pumpOn);
  sendStatusJson();
}

void handleRoot() {
  int raw = readSoilAdcAveraged();
  int pct = soilAdcToPercent(raw);
  String html = "<!DOCTYPE html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>";
  html += "<title>AgriMind ESP32 Node</title><style>body{font-family:sans-serif;background:#0f172a;color:#e2e8f0;text-align:center;padding:30px;}";
  html += ".card{max-width:360px;margin:auto;background:#1e293b;padding:24px;border-radius:16px;}";
  html += "input{width:100%;padding:10px;margin:8px 0;border-radius:8px;border:1px solid #334155;background:#0f172a;color:#e2e8f0;}";
  html += "button{margin:6px;padding:12px 20px;border-radius:10px;border:0;color:#fff;font-weight:bold;cursor:pointer;}";
  html += ".on{background:#10b981;}.off{background:#ef4444;}</style></head><body><div class='card'>";
  html += "<h2>AgriMind ESP32 Node</h2>";
  html += "<p>Soil Moisture: <b>" + String(pct) + "%</b> (ADC " + String(raw) + ")</p>";
  html += "<p>Pump / Switch: <b>" + String(pumpOn ? "ON" : "OFF") + "</b></p>";
  html += "<input id='tok' type='password' placeholder='Node token'>";
  html += "<div><button class='on' onclick='cmd(\"on\")'>Pump ON</button>";
  html += "<button class='off' onclick='cmd(\"off\")'>Pump OFF</button></div>";
  html += "<p id='msg' style='font-size:12px;color:#94a3b8;'></p>";
  html += "<script>async function cmd(a){const t=document.getElementById('tok').value.trim();";
  html += "const r=await fetch('/pump/'+a,{method:'POST',headers:{'X-Node-Token':t}});";
  html += "document.getElementById('msg').textContent=r.ok?'OK: '+await r.text():'Denied: '+r.status;}</script>";
  html += "</div></body></html>";
  server.send(200, "text/html", html);
}

void setup() {
  Serial.begin(115200);
  analogReadResolution(12);
  analogSetPinAttenuation(SOIL_PIN, ADC_11db);

  pinMode(RELAY_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  applyPumpState(false);   // Always boot with the pump OFF.

  if (ENABLE_FALLBACK_AP) {
    WiFi.mode(WIFI_AP_STA);
    WiFi.softAP(ap_ssid, ap_pass);
  } else {
    WiFi.mode(WIFI_STA);
  }
  if (strlen(home_ssid) > 0 && strcmp(home_ssid, "YOUR_WIFI_SSID") != 0) {
    WiFi.begin(home_ssid, home_pass);
    unsigned long t0 = millis();
    while (WiFi.status() != WL_CONNECTED && millis() - t0 < 12000) {
      delay(300);
    }
  }

  MDNS.begin("agrimind"); // Resolves http://agrimind.local on the hub

  // Collect the auth headers we need to read back.
  const char* headerKeys[] = {"X-Node-Token", "Authorization"};
  server.collectHeaders(headerKeys, 2);

  server.on("/", HTTP_GET, handleRoot);
  server.on("/status", HTTP_GET, sendStatusJson);
  server.on("/pump/on", HTTP_POST, []() { handlePumpMutation(true); });
  server.on("/pump/off", HTTP_POST, []() { handlePumpMutation(false); });
  server.on("/toggle", HTTP_POST, handleToggle);
  server.onNotFound([]() {
    server.send(404, "application/json", "{\"error\":\"not_found\"}");
  });
  server.begin();

  if (!tokenIsCommissioned()) {
    Serial.println("[SAFETY] NODE_TOKEN is still the placeholder: pump commands are DISABLED.");
  }
  Serial.print("AP IP: ");   Serial.println(WiFi.softAPIP());
  Serial.print("LAN IP: ");  Serial.println(WiFi.localIP());
}

void loop() {
  server.handleClient();

  // Firmware-side runtime watchdog: never let the motor run unbounded.
  if (pumpOn && (millis() - pumpStartedAt) >= MAX_PUMP_ON_MS) {
    applyPumpState(false);
    Serial.println("[SAFETY] Pump watchdog: maximum runtime reached, relay forced OFF.");
  }

  static unsigned long lastDebounce = 0;
  static int lastBtn = HIGH;
  int btn = digitalRead(BUTTON_PIN);
  if (btn == LOW && lastBtn == HIGH && millis() - lastDebounce > 250) {
    lastDebounce = millis();
    applyPumpState(!pumpOn);   // Local physical override stays available.
  }
  lastBtn = btn;
}
