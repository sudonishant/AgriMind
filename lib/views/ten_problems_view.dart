import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';

class TenProblemsMasterView extends StatefulWidget {
  final AgriMindState state;
  final Function(int tabIndex)? onNavigateTab;
  const TenProblemsMasterView({
    super.key,
    required this.state,
    this.onNavigateTab,
  });

  @override
  State<TenProblemsMasterView> createState() => _TenProblemsMasterViewState();
}

class _FieldTool {
  final String title;
  final String detail;
  final String status;
  final int category;
  final int tab;
  final String action;
  const _FieldTool(
    this.title,
    this.detail,
    this.status,
    this.category,
    this.tab,
    this.action,
  );
}

class _TenProblemsMasterViewState extends State<TenProblemsMasterView> {
  int _category = 0;

  Future<void> _speak(String text) async {
    await widget.state.audio.speak(text: text, isHindi: widget.state.isHindi);
    if (!mounted) return;
    final error = widget.state.audio.lastError;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  List<_FieldTool> _tools() {
    final s = widget.state;
    final hi = s.isHindi;
    final soil = s.currentFieldSensorDataFresh
        ? (s.currentFieldSensorDataSimulated
              ? (hi ? 'ताज़ा सिमुलेटेड नमी' : 'Fresh SIMULATED moisture')
              : (hi
                    ? 'ताज़ा दर्ज नमी; स्रोत जांचें'
                    : 'Fresh recorded moisture; check source'))
        : (hi ? 'ताज़ा नमी उपलब्ध नहीं' : 'Fresh moisture unavailable');
    final pump = !s.pumpStateKnown
        ? (hi ? 'स्थिति अज्ञात' : 'State UNKNOWN')
        : s.pumpStateIsSimulated
        ? 'SIMULATION ${s.isPumpRunning ? "ON" : "OFF"}'
        : 'Controller ${s.isPumpRunning ? "ON" : "OFF"}; physical output unverified';
    return [
      _FieldTool(
        hi ? '1. सिंचाई कब करें?' : '1. When to irrigate?',
        s.decisionWhy,
        soil,
        1,
        0,
        hi ? 'खेत और निर्णय' : 'Field & decision',
      ),
      _FieldTool(
        hi ? '2. पानी और समय का अनुमान' : '2. Water & runtime estimate',
        hi
            ? 'अनुमान: ${s.decisionLitres} लीटर / ${s.decisionDurationMinutes} मिनट। यह मात्रा मापी हुई खपत या स्वचालित पंप आदेश नहीं है। मॉडल में 300 मिमी जड़ क्षेत्र, 35% नमी लक्ष्य और 75% दक्षता मान्य हैं; खेत के अनुसार जांच जरूरी है।'
            : 'Estimate: ${s.decisionLitres} L / ${s.decisionDurationMinutes} min. This is not measured consumption or an automatic command. The model assumes a 300mm root zone, 35% moisture target and 75% efficiency; field calibration is required.',
        s.configuredPlanningFlowLpm > 0
            ? 'Planning calibration: ${s.configuredPlanningFlowLpm.toStringAsFixed(1)} L/min'
            : (hi
                  ? 'योजना के लिए फ्लो दर सेट करें'
                  : 'Configure planning flow rate'),
        1,
        3,
        hi ? 'फ्लो सेटिंग' : 'Flow setting',
      ),
      _FieldTool(
        hi ? '3. खेत और फसल प्रोफाइल' : '3. Field & crop profile',
        '${s.currentField.name} • ${s.currentField.cropName} • ${s.currentField.cropStage}\n${hi ? "प्रोफाइल स्थानीय सेव होती है। प्रोफाइल बदलना वास्तविक वाल्व/जोन स्विचिंग नहीं है।" : "Profiles persist locally. Selecting a profile is not verified physical valve/zone switching."}',
        hi ? 'मैनुअल कॉन्फिगरेशन' : 'Manual configuration',
        1,
        0,
        hi ? 'प्रोफाइल खोलें' : 'Open profile',
      ),
      _FieldTool(
        hi ? '4. मौसम के अनुसार रोकें' : '4. Weather-aware hold',
        hi
            ? 'सही स्थान और ताज़ा प्रदाता डेटा चाहिए। मौसम अनुपलब्ध या पुराना होने पर अनुमान रोका जाता है। पूर्वानुमान वास्तविक वर्षा का माप नहीं है।'
            : 'Requires the correct location and fresh provider data. Unavailable or stale weather blocks planning. A forecast is not measured rainfall.',
        s.isWeatherDataFresh
            ? (hi ? 'प्रदाता डेटा ताज़ा है' : 'Provider data is fresh')
            : (s.weatherError ??
                  (hi ? 'मौसम उपलब्ध नहीं' : 'Weather unavailable')),
        1,
        0,
        hi ? 'मौसम सेट करें' : 'Set weather',
      ),
      _FieldTool(
        hi
            ? '5. पंप सुरक्षा और स्पष्ट रीसेट'
            : '5. Pump safety & deliberate reset',
        hi
            ? 'सुरक्षा लॉक को पंप टॉगल साफ नहीं करता। मौके की जांच और ताज़ा सुरक्षित रीडिंग के बाद ही रीसेट करें। ऐप वास्तविक OFF या किसी निश्चित ट्रिप समय की गारंटी नहीं देता।'
            : 'Pump toggles do not clear a safety latch. Reset only after inspection and fresh safe readings. The app cannot guarantee physical OFF or a fixed trip time.',
        '${s.hasTripped ? "LATCH ACTIVE • " : ""}$pump',
        2,
        6,
        hi ? 'सुरक्षा खोलें' : 'Open safety',
      ),
      _FieldTool(
        hi ? '6. वन्यजीव और Pi कैमरा' : '6. Wildlife & Pi camera',
        hi
            ? 'वन्यजीव परिदृश्य केवल डेमो हैं। इस बिल्ड में सत्यापित लाइव वन्यजीव पहचान या स्वचालित डिटरेंस नहीं है। कॉन्फिगर किया हुआ वास्तविक Pi कैमरा अलग से स्नैपशॉट दे सकता है।'
            : 'Wildlife scenarios are demonstrations. This build has no verified live wildlife detector or automatic deterrence. A configured real Pi camera can separately provide snapshots.',
        hi
            ? 'डिटेक्टर उपलब्ध नहीं; डेमो को माप न मानें'
            : 'Detector unavailable; demos are not observations',
        3,
        3,
        hi ? 'Pi कैमरा' : 'Pi camera',
      ),
      _FieldTool(
        hi
            ? '7. पत्ती की वास्तविक फोटो का विश्लेषण'
            : '7. Analyze an actual leaf photo',
        hi
            ? 'कैमरा या गैलरी से अपनी फोटो चुनें। विश्लेषण को कॉन्फिगर किए हुए बैकएंड और AI प्रदाता की जरूरत है। उत्तर निश्चित रोग-निदान नहीं है; उपचार से पहले स्थानीय विशेषज्ञ की पुष्टि लें।'
            : 'Choose your own camera/gallery photo. Analysis requires a configured backend and AI provider. Output is not a definitive diagnosis; confirm treatment with a local crop expert.',
        s.hasApiCredentials
            ? (hi
                  ? 'बैकएंड सेट है; प्रदाता प्रतिक्रिया जरूरी'
                  : 'Backend configured; provider response required')
            : (hi ? 'बैकएंड सेट नहीं है' : 'Backend not configured'),
        3,
        4,
        hi ? 'फोटो चुनें' : 'Choose photo',
      ),
      _FieldTool(
        hi ? '8. निर्णय और ऑडिट इतिहास' : '8. Decisions & audit history',
        hi
            ? 'सत्र इतिहास और बैकएंड डेटाबेस अलग हैं। बैकएंड रिकॉर्ड HTTPS और अनुमति के बाद लोड होते हैं। खाली इतिहास को नमूना रिकॉर्ड से नहीं भरा जाता।'
            : 'Session history and backend storage are separate. Backend records load over authenticated HTTPS. Empty history is not filled with sample records.',
        hi
            ? 'स्रोत और सिमुलेशन लेबल देखें'
            : 'Check source and simulation labels',
        2,
        7,
        hi ? 'ऑडिट खोलें' : 'Open audit',
      ),
      _FieldTool(
        hi ? '9. पानी और ऊर्जा का रिकॉर्ड' : '9. Water & energy records',
        hi
            ? 'वास्तविक खपत के लिए कैलिब्रेटेड मीटर, सही इंटीग्रेशन और टिकाऊ रिकॉर्ड जरूरी हैं। सिमुलेटेड काउंटर या सिफारिश को मापी हुई खपत/बचत न मानें।'
            : 'Actual consumption requires calibrated meters, correct integration and durable records. Simulated counters or recommendations are not measured usage or savings.',
        hi
            ? 'संचयी हार्डवेयर खपत सत्यापित नहीं'
            : 'Cumulative physical consumption unverified',
        2,
        7,
        hi ? 'रिकॉर्ड देखें' : 'View records',
      ),
      _FieldTool(
        hi
            ? '10. सुरक्षित ऐप–बैकएंड–Pi कनेक्शन'
            : '10. Secure app–backend–Pi connection',
        hi
            ? 'ऐप HTTPS और मालिक की API कुंजी इस्तेमाल करती है। AI/मौसम की कुंजियां सर्वर पर रहें। हार्डवेयर को स्पष्ट कॉन्फिगरेशन और अलग विद्युत सुरक्षा चाहिए। इस बिल्ड में सत्यापित पूर्ण ऑटोपायलट नहीं है।'
            : 'The app uses HTTPS and the owner API credential. AI/weather keys stay on the server. Hardware needs explicit configuration and independent electrical protection. This build does not provide a verified full autopilot.',
        s.isPiConnected
            ? (s.isSimulationMode
                  ? 'SIMULATION API reachable'
                  : 'Hardware-mode API reachable; physical output unverified')
            : (hi ? 'कनेक्शन सत्यापित नहीं' : 'Connection unverified'),
        4,
        3,
        hi ? 'कनेक्शन सेट करें' : 'Configure connection',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final hi = widget.state.isHindi;
    final categories = hi
        ? ['सभी 10', 'पानी और फसल', 'सुरक्षा और रिकॉर्ड', 'कैमरा', 'कनेक्शन']
        : [
            'All 10',
            'Water & crop',
            'Safety & records',
            'Camera',
            'Connection',
          ];
    final tools = _tools().where(
      (tool) => _category == 0 || tool.category == _category,
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hi
                ? '10 खेत उपकरण: वास्तविक उपलब्धता'
                : '10 field tools: actual availability',
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppTheme.accentGreen,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hi
                ? 'डेमो, अनुमान और वास्तविक माप अलग हैं। अधूरी कॉन्फिगरेशन पर सफलता या सुरक्षा का दावा नहीं किया जाता।'
                : 'Demonstrations, estimates and observations are different. Missing configuration is not reported as success or proof of safety.',
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < categories.length; i++)
                ChoiceChip(
                  label: Text(categories[i]),
                  selected: _category == i,
                  onSelected: (_) => setState(() => _category = i),
                ),
            ],
          ),
          const SizedBox(height: 16),
          for (final tool in tools)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.glassBox(
                color: AppTheme.surfaceCard,
                borderColor: AppTheme.accentCyan.withValues(alpha: 0.25),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tool.title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tool.status,
                    style: const TextStyle(
                      color: AppTheme.accentYellow,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tool.detail,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: widget.onNavigateTab == null
                            ? null
                            : () => widget.onNavigateTab!(tool.tab),
                        child: Text(tool.action),
                      ),
                      TextButton.icon(
                        onPressed: () => _speak(
                          '${tool.title}. ${tool.status}. ${tool.detail}',
                        ),
                        icon: const Icon(Icons.volume_up_outlined, size: 18),
                        label: Text(hi ? 'सुनें' : 'Listen'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
