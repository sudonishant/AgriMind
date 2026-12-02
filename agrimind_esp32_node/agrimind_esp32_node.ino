/*
 * AgriMind ESP32 Field Node - Soil Moisture Sensor + Wi-Fi Water Pump / Relay Switch
 * ===================================================================================
 * Works directly with AgriMind Laptop Hub (esp32_bridge.py) via Wi-Fi!
 *
 * Wiring (ESP32 30/38-pin DevKit):
 * 1) Relay / Pump Module (existing wiring preserved):
 *    - Relay VCC  --> ESP32 VIN (5V)
 *    - Relay GND  --> ESP32 GND
 *    - Relay IN   --> ESP32 GPIO 26   (Active-LOW: LOW = ON, HIGH = OFF)
 *
 * 2) Soil Moisture Sensor (Capacitive v1.2/v2.0 OR Analog 3-pin Sensor):
 *    - Sensor VCC --> ESP32 3.3V      (Use 3.3V so ADC stays within safe 0..3.3V range!)
 *    - Sensor GND --> ESP32 GND
 *    - Sensor AOUT--> ESP32 GPIO 34   (ADC1_CH6 - works cleanly while Wi-Fi is active)
 *
 * Notes:
 * - Always calibrate SOIL_WET_ADC & SOIL_DRY_ADC in serial monitor for your probe.
 * - Defaults match AgriMind Hub (laptop_hub/esp32_bridge.py): DRY=4095, WET=1050.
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

// Hotspot + Home/Laptop Wi-Fi (AP+STA mode)
const char* ap_ssid   = "ESP32-Smart-Switch";
const char* ap_pass   = "12345678";
const char* home_ssid = "NEE";
const char* home_pass = "YOUR_WIFI_PASSWORD";

WebServer server(80);
bool pumpOn = false;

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

void applyPumpState(bool on) {
  pumpOn = on;
  digitalWrite(RELAY_PIN, pumpOn ? RELAY_ON : RELAY_OFF);
}

void sendStatusJson() {
  int raw = readSoilAdcAveraged();
  int pct = soilAdcToPercent(raw);
  const char* cat = soilCategory(pct);
  String json = "{";
  json += "\"state\":" + String(pumpOn ? "true" : "false") + ",";
  json += "\"pump\":\"" + String(pumpOn ? "on" : "off") + "\",";
  json += "\"pump_state\":\"" + String(pumpOn ? "on" : "off") + "\",";
  json += "\"soil_raw\":" + String(raw) + ",";
  json += "\"soil_percent\":" + String(pct) + ",";
  json += "\"category\":\"" + String(cat) + "\",";
  json += "\"ip\":\"" + WiFi.localIP().toString() + "\"";
  json += "}";
  server.send(200, "application/json", json);
}

void handleRoot() {
  int raw = readSoilAdcAveraged();
  int pct = soilAdcToPercent(raw);
  String html = "<!DOCTYPE html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>";
  html += "<title>AgriMind ESP32 Node</title><style>body{font-family:sans-serif;background:#0f172a;color:#e2e8f0;text-align:center;padding:30px;}";
  html += ".card{max-width:340px;margin:auto;background:#1e293b;padding:24px;border-radius:16px;}";
  html += "a.btn{display:inline-block;margin:8px;padding:12px 22px;border-radius:10px;text-decoration:none;color:#fff;font-weight:bold;}";
  html += ".on{background:#10b981;}.off{background:#ef4444;}</style></head><body><div class='card'>";
  html += "<h2>AgriMind ESP32 Node</h2>";
  html += "<p>Soil Moisture: <b>" + String(pct) + "%</b> (ADC " + String(raw) + ")</p>";
  html += "<p>Pump / Switch: <b>" + String(pumpOn ? "ON" : "OFF") + "</b></p>";
  html += "<a class='btn on' href='/pump/on'>Pump ON</a>";
  html += "<a class='btn off' href='/pump/off'>Pump OFF</a>";
  html += "</div></body></html>";
  server.send(200, "text/html", html);
}

void setup() {
  Serial.begin(115200);
  analogReadResolution(12);
  analogSetPinAttenuation(SOIL_PIN, ADC_11db);

  pinMode(RELAY_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  applyPumpState(false);

  WiFi.mode(WIFI_AP_STA);
  WiFi.softAP(ap_ssid, ap_pass);
  if (strlen(home_ssid) > 0 && strcmp(home_pass, "YOUR_WIFI_PASSWORD") != 0) {
    WiFi.begin(home_ssid, home_pass);
    unsigned long t0 = millis();
    while (WiFi.status() != WL_CONNECTED && millis() - t0 < 12000) {
      delay(300);
    }
  }

  MDNS.begin("agrimind"); // Resolves http://agrimind.local on PC/Laptop

  server.on("/", handleRoot);
  server.on("/status", sendStatusJson);
  server.on("/pump/on", []() {
    applyPumpState(true);
    sendStatusJson();
  });
  server.on("/pump/off", []() {
    applyPumpState(false);
    sendStatusJson();
  });
  server.on("/toggle", []() {
    applyPumpState(!pumpOn);
    sendStatusJson();
  });
  server.begin();

  Serial.print("AP IP: ");
  Serial.println(WiFi.softAPIP());
  Serial.print("LAN IP: ");
  Serial.println(WiFi.localIP());
}

void loop() {
  server.handleClient();
  static unsigned long lastDebounce = 0;
  static int lastBtn = HIGH;
  int btn = digitalRead(BUTTON_PIN);
  if (btn == LOW && lastBtn == HIGH && millis() - lastDebounce > 250) {
    lastDebounce = millis();
    applyPumpState(!pumpOn);
  }
  lastBtn = btn;
}
