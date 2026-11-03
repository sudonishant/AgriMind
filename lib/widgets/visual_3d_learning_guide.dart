import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';

class Visual3dLearningGuide extends StatefulWidget {
  final AgriMindState state;

  const Visual3dLearningGuide({super.key, required this.state});

  @override
  State<Visual3dLearningGuide> createState() => _Visual3dLearningGuideState();
}

class _Visual3dLearningGuideState extends State<Visual3dLearningGuide>
    with SingleTickerProviderStateMixin {
  int _activeLesson = 0;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _speakLesson(String text, bool isHindi) async {
    await widget.state.audio.speak(text: text, isHindi: isHindi);
    if (!mounted) return;
    final error = widget.state.audio.lastError;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  List<Map<String, dynamic>> _getLessons(bool isHi) {
    return [
      {
        "title": isHi
            ? "1. दोहरे प्रोब (15cm व 30cm) लगाना"
            : "1. Installing Dual Depth Probes",
        "subtitle": isHi
            ? "रूट-जोन की सटीक गहराई पर सेंसर स्थापना"
            : "Root-zone precision depth installation",
        "image": "assets/images/probes_3d.jpg",
        "tag": "3D DEPTH DIAGRAM",
        "tagColor": AppTheme.accentCyan,
        "toolsRequired": isHi
            ? [
                "15cm ऊपरी प्रोब (Cyan)",
                "30cm निचला प्रोब (Green)",
                "मिट्टी बरमा / खुरपी",
              ]
            : [
                "15cm Upper Probe (Cyan)",
                "30cm Deep Probe (Green)",
                "Soil Coring Auger",
              ],
        "toolsMissingAlt": isHi
            ? "यदि डिजिटल प्रोब न हो, तो 15cm व 30cm पर मिट्टी का गोला बनाकर नमी महसूस करें।"
            : "Desi Alt: Form a soil ribbon/ball at 15cm and 30cm to feel moist plasticity.",
        "steps": isHi
            ? [
                "चरण 1: पौधे के तने से 15-20 सेमी दूरी पर बरमे से सीधा छेद बनाएं।",
                "चरण 2: पहले प्रोब को ठीक 15 सेमी निशान तक और दूसरे को 30 सेमी तक दबाएं।",
                "चरण 3: मिट्टी को हल्के हाथ से दबाएं ताकि प्रोब के चारों ओर कोई हवा (Air Pocket) न रहे।",
              ]
            : [
                "Step 1: Core a vertical hole 15-20 cm from plant base.",
                "Step 2: Push Probe 1 to 15cm depth ring, Probe 2 to 30cm ring.",
                "Step 3: Tamp soil around probes to eliminate distorting air pockets.",
              ],
        "speech": isHi
            ? "किसान भाई, प्रोब लगाते समय ध्यान रखें कि पहला प्रोब 15 सेंटीमीटर यानी ऊपरी जड़ों में और दूसरा 30 सेंटीमीटर यानी निचली जड़ों में हो। चारों ओर मिट्टी दबाएं ताकि हवा न रहे।"
            : "Install the first probe at 15cm in the upper root zone and the second probe at 30cm deep. Tamp soil gently to eliminate air pockets.",
      },
      {
        "title": isHi
            ? "2. मिट्टी का pH लिटमस टेस्ट कैसे करें?"
            : "2. Soil pH Litmus Strip Test",
        "subtitle": isHi
            ? "रंग मिलान द्वारा मिट्टी की अम्लीयता/क्षारीयता जाँच"
            : "Acidity & Alkalinity test via color strip",
        "image": "assets/images/soil_sample.jpg",
        "tag": "pH TEST ILLUSTRATION",
        "tagColor": AppTheme.accentYellow,
        "toolsRequired": isHi
            ? [
                "pH इंडिकेटर स्ट्रिप",
                "साफ डिस्टिल्ड पानी",
                "प्लास्टिक कप व चम्मच",
              ]
            : ["pH Litmus Strip", "Distilled Water", "Clean Cup & Stirrer"],
        "toolsMissingAlt": isHi
            ? "स्ट्रिप या मीटर न हो तो मिट्टी की जाँच लैब से कराएं। घरेलू झाग वाला परीक्षण सटीक pH नहीं बताता।"
            : "Without a suitable strip or meter, use a soil-testing lab. Household fizz tests do not provide a reliable pH measurement.",
        "steps": isHi
            ? [
                "चरण 1: 1 चम्मच खेत की मिट्टी में 2 चम्मच साफ पानी मिलाकर 1 मिनट तक अच्छी तरह घोलें।",
                "चरण 2: घोल को 3 मिनट बैठने दें, फिर साफ पानी की सतह पर pH स्ट्रिप 3 सेकंड डुबोएं।",
                "चरण 3: निर्माता के समय और रंग-चार्ट के अनुसार परिणाम पढ़ें। उपयुक्त pH फसल और मिट्टी पर निर्भर है।",
              ]
            : [
                "Step 1: Mix 1 part soil with 2 parts clean water for 1 minute.",
                "Step 2: Let sediment settle 3 minutes, dip pH strip for 3 seconds.",
                "Step 3: Follow the strip manufacturer's timing and color chart. Appropriate pH depends on the crop and soil.",
              ],
        "speech": isHi
            ? "मिट्टी के pH की जाँच में अपने किट के निर्देश और रंग-चार्ट का पालन करें। किसी एक रंग या pH को हर फसल के लिए सही न मानें। ज़रूरत पर मिट्टी की लैब जाँच कराएं।"
            : "Follow your soil pH kit's instructions and color chart. Do not assume one color or pH is right for every crop. Use a soil-testing lab when needed.",
      },
      {
        "title": isHi
            ? "3. पत्ती रोग की AI विज़ुअल पहचान"
            : "3. Visual Leaf Disease Diagnosis",
        "subtitle": isHi
            ? "पीले छल्लों और झुलसा रोग के लक्षणों की जांच"
            : "Target-ring identification & IPM cure",
        "image": "assets/images/leaf_sample.jpg",
        "tag": "LEAF INSPECTION",
        "tagColor": AppTheme.accentGreen,
        "toolsRequired": isHi
            ? ["मोबाइल कैमरा (अच्छी रोशनी में)", "रोगग्रस्त पत्ती का ऊपरी भाग"]
            : ["Smartphone Camera (Daylight)", "Upper infected leaf lamina"],
        "toolsMissingAlt": isHi
            ? "धब्बों और पीलेपन के कई कारण हो सकते हैं। फोटो या अकेले एक लक्षण से रोग की पुष्टि नहीं होती।"
            : "Spots and yellowing can have several causes. A photo or a single symptom does not confirm a disease.",
        "steps": isHi
            ? [
                "चरण 1: सुबह की धूप में रोगग्रस्त पत्ती को हथेली पर स्थिर रखें।",
                "चरण 2: कैमरे को 10-15 सेमी की दूरी पर रखकर फोकस करें।",
                "चरण 3: AI का उत्तर केवल सहायक जानकारी मानें। उपचार से पहले स्थानीय कृषि विशेषज्ञ से पुष्टि और उत्पाद-लेबल की जाँच करें।",
              ]
            : [
                "Step 1: Place affected leaf on palm under natural daylight.",
                "Step 2: Focus camera from 10-15 cm distance without shadows.",
                "Step 3: Treat AI output as supporting information. Confirm with a local crop expert and follow product labels before treatment.",
              ],
        "speech": isHi
            ? "पत्ती की साफ फोटो लें और फसल की जानकारी दें। AI की बात को पक्का निदान न मानें। उपचार या छिड़काव से पहले कृषि विशेषज्ञ से पुष्टि करें।"
            : "Take a clear leaf photo and include crop context. AI output is not a definitive diagnosis. Confirm with a crop expert before applying a treatment.",
      },
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isHi = widget.state.isHindi;
    final lessons = _getLessons(isHi);
    final cur = lessons[_activeLesson];

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Card with Logo
          _buildHeader(isHi),

          const SizedBox(height: 12),

          // Lesson Selector Tabs
          Row(
            children: List.generate(lessons.length, (idx) {
              final isSel = _activeLesson == idx;
              return Expanded(
                child: InkWell(
                  onTap: () {
                    setState(() => _activeLesson = idx);
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    margin: EdgeInsets.only(
                      right: idx < lessons.length - 1 ? 6 : 0,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: isSel
                          ? AppTheme.accentGreen.withValues(alpha: 0.2)
                          : AppTheme.surfaceCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSel
                            ? AppTheme.accentGreen
                            : AppTheme.borderSubtle,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        isHi ? "पाठ ${idx + 1}" : "Lesson ${idx + 1}",
                        style: TextStyle(
                          color: isSel
                              ? AppTheme.accentGreen
                              : AppTheme.textSecondary,
                          fontSize: 11,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),

          const SizedBox(height: 14),

          // 3D Visual Illustration Box with Floating Depth Animation
          _buildAnimatedVisualBox(cur, isHi),

          const SizedBox(height: 14),

          // Voice Audio Lesson Bar (Indian Voice)
          _buildVoiceAudioBar(cur, isHi),

          const SizedBox(height: 14),

          // Tools Checklist (क्या है / क्या नहीं है)
          _buildToolsCard(cur, isHi),

          const SizedBox(height: 14),

          // Step-by-Step Instructions
          _buildStepsCard(cur, isHi),

          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildHeader(bool isHi) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassBox(
        color: AppTheme.surfaceCard,
        borderColor: AppTheme.accentGreen.withValues(alpha: 0.4),
      ),
      child: Row(
        children: [
          Image.asset('assets/images/agrimind_logo.png', width: 36, height: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "VISUAL 3D ACADEMY & DEMO",
                  style: const TextStyle(
                    color: AppTheme.accentGreen,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                Text(
                  isHi
                      ? "छवि और 3D एनीमेशन से सीखें"
                      : "Learn via 3D Animation & Visuals",
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  isHi
                      ? "उपकरण लगाने का सही तरीका, गहराई और गुणवत्ता सत्यापन सीधे 3D में देखें।"
                      : "Visual diagrams and voice explanations for accurate sensor installation.",
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnimatedVisualBox(Map<String, dynamic> cur, bool isHi) {
    return Container(
      height: 260,
      width: double.infinity,
      decoration: AppTheme.glassBox(
        color: Colors.black,
        borderColor: (cur["tagColor"] as Color).withValues(alpha: 0.5),
        glow: true,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          children: [
            // Background 3D Diagram Asset
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  return Transform.scale(
                    scale: 1.0 + (_pulseController.value * 0.02),
                    child: Image.asset(
                      cur["image"] as String,
                      fit: BoxFit.cover,
                    ),
                  );
                },
              ),
            ),

            // Soft Gradient Vignette
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.55),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.75),
                    ],
                  ),
                ),
              ),
            ),

            // Top Pill Tag
            Positioned(
              top: 12,
              left: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: (cur["tagColor"] as Color).withValues(alpha: 0.6),
                  ),
                ),
                child: Text(
                  cur["tag"] as String,
                  style: TextStyle(
                    color: cur["tagColor"] as Color,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),

            // Bottom Title & Subtitle overlay
            Positioned(
              bottom: 12,
              left: 14,
              right: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cur["title"] as String,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    cur["subtitle"] as String,
                    style: TextStyle(
                      color: cur["tagColor"] as Color,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVoiceAudioBar(Map<String, dynamic> cur, bool isHi) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: AppTheme.glassBox(
        color: AppTheme.surfaceCard,
        borderColor: AppTheme.accentGreen.withValues(alpha: 0.4),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.accentGreen.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.record_voice_over_rounded,
              color: AppTheme.accentGreen,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isHi
                      ? "डिवाइस की आवाज़ में सुनें:"
                      : "Listen with device voice:",
                  style: const TextStyle(
                    color: AppTheme.accentGreen,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  cur["speech"] as String,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: () => _speakLesson(cur["speech"] as String, isHi),
            icon: const Icon(
              Icons.play_circle_fill_rounded,
              color: AppTheme.accentGreen,
              size: 30,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolsCard(Map<String, dynamic> cur, bool isHi) {
    final tools = cur["toolsRequired"] as List<String>;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(color: AppTheme.surfaceDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.construction_rounded,
                color: AppTheme.accentCyan,
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isHi ? "जरूरी उपकरण (Tools Required):" : "Tools Checklist:",
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...tools.map((t) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: AppTheme.accentGreen,
                    size: 14,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.borderSubtle),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.lightbulb_outline,
                  color: AppTheme.accentYellow,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "${cur["toolsMissingAlt"]}",
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepsCard(Map<String, dynamic> cur, bool isHi) {
    final steps = cur["steps"] as List<String>;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(color: AppTheme.surfaceCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.format_list_numbered_rounded,
                color: AppTheme.accentGreen,
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isHi ? "चरण-दर-चरण सही विधि:" : "Step-by-Step Procedure:",
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...steps.map((st) {
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.surfaceDark,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.borderSubtle),
              ),
              child: Text(
                st,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
