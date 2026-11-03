import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';

enum MeasurementTopic { waterLevel, soilMoisture, soilPh, pumpFlow }

class ToolGuidedInputSheet extends StatefulWidget {
  final MeasurementTopic topic;
  final AgriMindState state;
  final Function(double) onValueConfirmed;

  const ToolGuidedInputSheet({
    super.key,
    required this.topic,
    required this.state,
    required this.onValueConfirmed,
  });

  @override
  State<ToolGuidedInputSheet> createState() => _ToolGuidedInputSheetState();
}

class _ToolGuidedInputSheetState extends State<ToolGuidedInputSheet> {
  int _currentStep =
      0; // 0: Tools Checklist, 1: Step-by-Step Guide, 2: Verification Check

  // Checklist states
  final Map<int, bool> _hasTools = {};
  final Map<int, bool> _verifiedChecks = {};
  double _measuredValue = 24.0;

  @override
  void initState() {
    super.initState();
    if (widget.topic == MeasurementTopic.waterLevel) {
      _measuredValue = widget.state.currentField.waterLevelMeters;
    } else if (widget.topic == MeasurementTopic.soilMoisture) {
      _measuredValue = widget.state.soilMoisture15cm;
    } else if (widget.topic == MeasurementTopic.soilPh) {
      _measuredValue = widget.state.soilPh;
    } else {
      _measuredValue = 180.0;
    }
  }

  Map<String, dynamic> _getTopicData(bool isHi) {
    switch (widget.topic) {
      case MeasurementTopic.waterLevel:
        return {
          "title": isHi
              ? "बोरवेल जल स्तर जाँच (Water Level)"
              : "Borewell Water Level Guide",
          "unit": "Meters (मीटर)",
          "min": 10.0,
          "max": 100.0,
          "tools": [
            {
              "name": isHi
                  ? "डिप-मीटर / इलेक्ट्रिक टेप प्रोब"
                  : "Electric Dip-Meter Sounder Tape",
              "req": true,
              "alt": isHi
                  ? "वैकल्पिक: वजनदार धागा या फ्लोट"
                  : "Alt: Weighted cord + float",
            },
            {
              "name": isHi
                  ? "मापने का फीता (Measuring Tape)"
                  : "Casing Measuring Tape",
              "req": true,
              "alt": isHi
                  ? "केसिंग की ऊंचाई घटाने के लिए"
                  : "To deduct casing height",
            },
            {
              "name": isHi
                  ? "टॉर्च / मोबाइल लाइट"
                  : "Torch / Mobile Flashlight",
              "req": false,
              "alt": isHi
                  ? "पाइप में रुकावट देखने हेतु"
                  : "To inspect casing opening",
            },
          ],
          "steps": [
            isHi
                ? "1. बोरवेल के मुंह (Casing Pipe) को साफ करें और मोटर को 30 मिनट पहले बंद रखें।"
                : "1. Clean casing lip. Ensure pump has rested 30 mins for static water level.",
            isHi
                ? "2. डिप-मीटर प्रोब को धीरे-धीरे केसिंग में नीचे उतारें जब तक बीप (Buzzer) की आवाज न आए।"
                : "2. Slowly lower sensor tape until audible acoustic beep signals water contact.",
            isHi
                ? "3. केसिंग के ऊपरी किनारे पर टेप का सटीक निशान पढ़ें और केसिंग ऊंचाई घटाएं।"
                : "3. Hold tape at casing lip, record depth, and subtract pipe height above ground.",
          ],
          "checks": [
            isHi
                ? "क्या प्रोब तार बीच में कहीं अटका नहीं है? (No snagging)"
                : "Was probe free from snagging on delivery pipe?",
            isHi
                ? "क्या मोटर बंद स्थिति में रीडिंग ली गई है? (Static Level)"
                : "Was static reading taken while pump is idle?",
            isHi
                ? "क्या शून्य-बिंदु केसिंग के किनारे से मिलाया गया है?"
                : "Was reference zero aligned with casing rim?",
          ],
        };

      case MeasurementTopic.soilMoisture:
        return {
          "title": isHi
              ? "मिट्टी नमी जांच (15cm & 30cm Probes)"
              : "Dual Soil Probe Protocol",
          "unit": "% Moisture",
          "min": 10.0,
          "max": 50.0,
          "tools": [
            {
              "name": isHi
                  ? "15 सेमी ऊपरी जड़ प्रोब (Sensor 1)"
                  : "15 cm Upper Root Probe",
              "req": true,
              "alt": isHi
                  ? "सटीक FAO-56 रीडिंग हेतु"
                  : "Primary root zone sensor",
            },
            {
              "name": isHi
                  ? "30 सेमी गहरी जड़ प्रोब (Sensor 2)"
                  : "30 cm Deep Subsoil Probe",
              "req": true,
              "alt": isHi
                  ? "गहरी जड़ों की नमी नापने हेतु"
                  : "Subsoil taproot sensor",
            },
            {
              "name": isHi
                  ? "मिट्टी बरमा / खुरपी (Soil Auger)"
                  : "Soil Auger / Coring Trowel",
              "req": true,
              "alt": isHi
                  ? "बिना जड़ काटे सुराख बनाने हेतु"
                  : "To core probe hole",
            },
          ],
          "steps": [
            isHi
                ? "1. फसल के मुख्य तने से 15-20 सेमी दूरी पर बरमे से सीधा छेद बनाएं।"
                : "1. Core hole 15-20 cm from plant base without cutting main lateral roots.",
            isHi
                ? "2. प्रोब को 15 सेमी व 30 सेमी निशान तक सीधा मिट्टी में दबाएं।"
                : "2. Firmly push calibrated probes to exact 15cm and 30cm depth rings.",
            isHi
                ? "3. आसपास की मिट्टी को हल्के हाथ से दबाएं ताकि प्रोब के चारों ओर हवा न रहे।"
                : "3. Gently pack soil around probe so no air pockets distort capacitance.",
          ],
          "checks": [
            isHi
                ? "क्या प्रोब 15 सेमी और 30 सेमी गहराई पर सही स्थापित है?"
                : "Are probes installed at exact 15cm and 30cm markers?",
            isHi
                ? "क्या प्रोब के चारों तरफ मिट्टी अच्छी तरह कसी हुई है? (No Air Gap)"
                : "Is soil compacted without air gaps around probe face?",
            isHi
                ? "क्या रीडिंग धूप या पानी देने के तुरंत बाद नहीं ली जा रही?"
                : "Is sensor stabilized for at least 10 minutes?",
          ],
        };

      case MeasurementTopic.soilPh:
        return {
          "title": isHi
              ? "मिट्टी का pH लिटमस टेस्ट (Soil pH Guide)"
              : "Soil pH Litmus Protocol",
          "unit": "pH Level (0-14)",
          "min": 4.0,
          "max": 9.5,
          "tools": [
            {
              "name": isHi
                  ? "pH लिटमस इंडिकेटर स्ट्रिप"
                  : "Universal pH Litmus Strip",
              "req": true,
              "alt": isHi
                  ? "रंग मिलान चार्ट के साथ"
                  : "With comparison color chart",
            },
            {
              "name": isHi
                  ? "साफ पानी (Distilled / Filter Water)"
                  : "Distilled / Filtered Water",
              "req": true,
              "alt": isHi
                  ? "नल के खारे पानी का प्रयोग न करें"
                  : "Do not use alkaline tap water",
            },
            {
              "name": isHi
                  ? "प्लास्टिक का डिस्पोजेबल कप व चम्मच"
                  : "Clean Cup & Stirrer Spoon",
              "req": true,
              "alt": isHi
                  ? "मिट्टी का घोल बनाने के लिए"
                  : "To prepare 1:2 soil slurry",
            },
          ],
          "steps": [
            isHi
                ? "1. खेत के 4 कोनों से 15 सेमी गहराई की मिट्टी लेकर अच्छी तरह मिलाएं।"
                : "1. Take composite soil sample from 15cm depth across 4 plot points.",
            isHi
                ? "2. 1 चम्मच मिट्टी में 2 चम्मच साफ पानी मिलाकर 1 मिनट तक अच्छी तरह घोलें।"
                : "2. Mix 1 part soil with 2 parts clean water and stir slurry for 1 minute.",
            isHi
                ? "3. घोल को 3 मिनट बैठने दें, फिर pH स्ट्रिप को 3 सेकंड के लिए डुबोएं।"
                : "3. Allow sediment to settle, then immerse pH strip for exactly 3 seconds.",
          ],
          "checks": [
            isHi
                ? "क्या स्ट्रिप का रंग 30-60 सेकंड के अंदर देखा गया?"
                : "Was color matched within 30-60 seconds before drying?",
            isHi
                ? "क्या सादे साफ पानी का उपयोग किया गया था? (Neutral Water)"
                : "Was clean non-saline water used for sample preparation?",
            isHi
                ? "क्या रंग चार्ट से तुलना करके 6.5 - 7.5 के बीच मान मिला?"
                : "Did color match reference chart accurately?",
          ],
        };

      case MeasurementTopic.pumpFlow:
        return {
          "title": isHi
              ? "पंप डिस्चार्ज कैलिब्रेशन (Flow Calibration)"
              : "Pump Discharge Calibration",
          "unit": "Litres/Minute",
          "min": 50.0,
          "max": 400.0,
          "tools": [
            {
              "name": isHi
                  ? "इनलाइन पल्स फ्लोमीटर (Digital Flowmeter)"
                  : "Inline Pulse Flowmeter",
              "req": false,
              "alt": isHi
                  ? "वैकल्पिक: 20 लीटर की बाल्टी व स्टॉपवॉच"
                  : "Alt: 20-Litre bucket + stopwatch",
            },
            {
              "name": isHi
                  ? "मोबाइल स्टॉपवॉच (Timer)"
                  : "Mobile Phone Stopwatch",
              "req": true,
              "alt": isHi ? "सेकंड नापने हेतु" : "For accurate seconds timing",
            },
            {
              "name": isHi
                  ? "20 लीटर मापने की बाल्टी (20L Bucket)"
                  : "Calibrated 20-Litre Bucket",
              "req": true,
              "alt": isHi ? "पारंपरिक सटीक माप" : "For physical volume test",
            },
          ],
          "steps": [
            isHi ? "1. डिलीवरी पाइप के आउटलेट पर 20 लीटर की बाल्टी रखें।" : "1. Place 20L calibrated bucket directly under main discharge pipe.",
            isHi
                ? "2. पानी गिरने के साथ स्टॉपवॉच चालू करें और भरने पर तुरंत रोकें।"
                : "2. Start stopwatch the instant water enters, stop when 20L mark is reached.",
            isHi
                ? "3. फॉर्मूला लगाएं: डिस्चार्ज = 1200 / सेकंड (उदा. 6.6s में भरी = 180 LPM)।"
                : "3. Calculate: LPM = 1200 / time_in_seconds (e.g. 6.6s = 180 L/min).",
          ],
          "checks": [
            isHi
                ? "क्या बाल्टी पूरे 20 लीटर के निशान तक भरी गई?"
                : "Was container filled to precise 20L boundary?",
            isHi
                ? "क्या टेस्ट 3 बार दोहराकर औसत समय निकाला गया?"
                : "Was test repeated 3 times to get stable average?",
            isHi
                ? "क्या मोटर पूरा प्रेशर पकड़ने के बाद समय नापा गया?"
                : "Was motor at full steady RPM before timing?",
          ],
        };
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHi = widget.state.isHindi;
    final data = _getTopicData(isHi);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: const BoxDecoration(
        color: AppTheme.surfaceDark,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.borderSubtle,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Header Title
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  data["title"] as String,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(
                  Icons.close_rounded,
                  color: AppTheme.textMuted,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // 3 Progress Tabs
          Row(
            children: [
              _buildStepTab(
                0,
                isHi ? "1. उपकरण चेकलिस्ट" : "1. Tools Check",
                Icons.checklist_rounded,
              ),
              const SizedBox(width: 6),
              _buildStepTab(
                1,
                isHi ? "2. कैसे नापें?" : "2. How-To Guide",
                Icons.menu_book_rounded,
              ),
              const SizedBox(width: 6),
              _buildStepTab(
                2,
                isHi ? "3. सत्यापन व इनपुट" : "3. Verify & Enter",
                Icons.verified_rounded,
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Step Content
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: _buildCurrentStepContent(data, isHi),
            ),
          ),

          const SizedBox(height: 12),

          // Bottom Navigation Buttons
          Row(
            children: [
              if (_currentStep > 0)
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setState(() => _currentStep--),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textPrimary,
                      side: const BorderSide(color: AppTheme.borderSubtle),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(isHi ? "पीछे" : "Previous"),
                  ),
                ),
              if (_currentStep > 0) const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  onPressed: () {
                    if (_currentStep < 2) {
                      setState(() => _currentStep++);
                    } else if ((data["checks"] as List<String>)
                        .asMap()
                        .entries
                        .any(
                          (entry) => !(_verifiedChecks[entry.key] ?? false),
                        )) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isHi
                                ? "जारी रखने से पहले प्रत्येक जांच स्वयं सत्यापित करें"
                                : "Confirm each checklist item before saving your manual reading",
                          ),
                        ),
                      );
                    } else {
                      widget.onValueConfirmed(_measuredValue);
                      Navigator.pop(context);
                      widget.state.audio.speak(
                        text: isHi
                            ? "हाथ से दर्ज माप: $_measuredValue ${data["unit"]}"
                            : "Manual value: $_measuredValue ${data["unit"]}. It was not verified by a connected sensor; saving is only supported for some topics.",
                        isHindi: isHi,
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accentGreen,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    _currentStep == 2
                        ? (isHi
                              ? "सत्यापित कर मान दर्ज करें"
                              : "Confirm & Save Reading")
                        : (isHi ? "अगला चरण" : "Next Step"),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStepTab(int stepIndex, String title, IconData icon) {
    final isActive = _currentStep == stepIndex;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _currentStep = stepIndex),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isActive
                ? AppTheme.accentGreen.withValues(alpha: 0.18)
                : AppTheme.surfaceCard,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive ? AppTheme.accentGreen : AppTheme.borderSubtle,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 16,
                color: isActive ? AppTheme.accentGreen : AppTheme.textMuted,
              ),
              const SizedBox(height: 2),
              Text(
                title,
                style: TextStyle(
                  color: isActive ? AppTheme.accentGreen : AppTheme.textMuted,
                  fontSize: 9,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                ),
                textAlign: TextAlign.center,
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStepContent(Map<String, dynamic> data, bool isHi) {
    if (_currentStep == 0) {
      // Step 0: Tools Checklist (कौन सा टूल है / कौन सा नहीं है)
      final tools = data["tools"] as List<Map<String, dynamic>>;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHi
                ? "उपकरण चेकलिस्ट (जो वास्तव में उपलब्ध हों उन्हें चुनें):"
                : "Equipment checklist (select only tools you have):",
            style: const TextStyle(
              color: AppTheme.accentCyan,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isHi
                ? "यदि कोई डिजिटल उपकरण नहीं है, तो उसके सामने दिए गए वैकल्पिक देसी तरीके का उपयोग करें।"
                : "Confirm available equipment. Desi/manual alternatives provided if digital sensor is missing.",
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11),
          ),
          const SizedBox(height: 12),
          ...List.generate(tools.length, (idx) {
            final t = tools[idx];
            final has = _hasTools[idx] ?? false;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: has
                      ? AppTheme.accentGreen.withValues(alpha: 0.4)
                      : AppTheme.borderSubtle,
                ),
              ),
              child: Row(
                children: [
                  Checkbox(
                    value: has,
                    activeColor: AppTheme.accentGreen,
                    checkColor: Colors.black,
                    onChanged: (val) {
                      setState(() {
                        _hasTools[idx] = val ?? false;
                      });
                    },
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t["name"] as String,
                          style: TextStyle(
                            color: has
                                ? AppTheme.textPrimary
                                : AppTheme.textMuted,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          has
                              ? (isHi ? "✓ उपलब्ध है" : "✓ Available")
                              : "${t["alt"]}",
                          style: TextStyle(
                            color: has
                                ? AppTheme.accentGreen
                                : AppTheme.accentYellow,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      );
    } else if (_currentStep == 1) {
      // Step 1: Step-by-Step Instructions
      final steps = data["steps"] as List<String>;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHi
                ? "चरण-दर-चरण सही तरीका (Step-by-Step Guide):"
                : "Standard Measurement Method:",
            style: const TextStyle(
              color: AppTheme.accentCyan,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          ...steps.map((st) {
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.borderSubtle),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.arrow_right_rounded,
                    color: AppTheme.accentGreen,
                    size: 24,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      st,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      );
    } else {
      // Step 2: Quality Verification Checklist & Value Input
      final checks = data["checks"] as List<String>;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHi
                ? "अंतिम गुणवत्ता सत्यापन (क्या टूल सही से लगा है?):"
                : "Pre-Flight Verification Checklist:",
            style: const TextStyle(
              color: AppTheme.accentYellow,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          ...List.generate(checks.length, (idx) {
            final c = checks[idx];
            final ok = _verifiedChecks[idx] ?? false;
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.surfaceCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: ok
                      ? AppTheme.accentGreen.withValues(alpha: 0.3)
                      : AppTheme.borderSubtle,
                ),
              ),
              child: Row(
                children: [
                  Switch(
                    value: ok,
                    activeThumbColor: AppTheme.accentGreen,
                    onChanged: (val) {
                      setState(() {
                        _verifiedChecks[idx] = val;
                      });
                    },
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      c,
                      style: TextStyle(
                        color: ok ? AppTheme.textPrimary : AppTheme.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 16),

          // Slider represents a farmer-entered measurement, not a sensor reading.
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.surfaceDark,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppTheme.accentGreen.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isHi
                          ? "हाथ से मापा मान दर्ज करें:"
                          : "Enter a manual measurement:",
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      "${_measuredValue.toStringAsFixed(1)} ${data["unit"]}",
                      style: const TextStyle(
                        color: AppTheme.accentGreen,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _measuredValue,
                  min: (data["min"] as num).toDouble(),
                  max: (data["max"] as num).toDouble(),
                  activeColor: AppTheme.accentGreen,
                  onChanged: (val) {
                    setState(() {
                      _measuredValue = val;
                    });
                  },
                ),
              ],
            ),
          ),
        ],
      );
    }
  }
}
