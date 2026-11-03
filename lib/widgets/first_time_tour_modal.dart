import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';

class FirstTimeTourModal extends StatelessWidget {
  final AgriMindState state;

  const FirstTimeTourModal({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final step = state.onboardingStep;
    final isHi = state.isHindi;

    final stepsData = [
      {
        "icon": Icons.psychology_outlined,
        "titleEn": "Welcome to AgriMind AI",
        "titleHi": "AgriMind AI में आपका स्वागत है",
        "subtitleEn": "The offline-capable brain between your soil and pump.",
        "subtitleHi": "मिट्टी और मोटर के बीच काम करने वाला खेत का दिमाग।",
        "descEn": "Instead of guessing when to turn on the motor, AgriMind measures root-zone water, checks 72-hour rain forecast, and decides the exact litres needed.",
        "descHi": "अंदाजे से मोटर चलाने के बजाय, AgriMind जड़ों की नमी मापता है, 72 घंटे की बारिश देखता है, और सही लीटर व समय तय करता है।",
        "badgeEn": "STEP 1 OF 5 • OVERVIEW",
        "badgeHi": "चरण 1 / 5 • परिचय",
      },
      {
        "icon": Icons.help_outline_rounded,
        "titleEn": "The 3 Questions + 1 That Matters",
        "titleHi": "3 सवाल + 1 सबसे जरूरी सवाल",
        "subtitleEn": "Irrigate? How long? How much? And WHY?",
        "subtitleHi": "सिंचाई करें? कितनी देर? कितना पानी? और क्यों (WHY)?",
        "descEn": "Every single decision is explainable. The system never just turns a switch on; it gives a plain sentence explanation ('WHY') so you always know the scientific reason.",
        "descHi": "हर निर्णय पारदर्शी है। सिस्टम कभी बिना कारण मोटर नहीं चलाता; यह किसान को एक सीधे वाक्य में बताता है कि यह निर्णय क्यों लिया गया।",
        "badgeEn": "STEP 2 OF 5 • EXPLAINABILITY",
        "badgeHi": "चरण 2 / 5 • कारण (WHY)",
      },
      {
        "icon": Icons.tune_rounded,
        "titleEn": "Live Inline Simulator Controls",
        "titleHi": "इनलाइन कंट्रोल: हाथ से टेस्ट करें",
        "subtitleEn": "Test moisture, weather, and crops in real-time.",
        "subtitleHi": "नमी और मौसम बदलकर तुरंत निर्णय देखें।",
        "descEn": "Use the interactive sliders on the Dashboard and Water Balance tab to change 15cm/30cm soil moisture, rain forecast, and crop stage. Watch the FAO-56 math recalculate live!",
        "descHi": "डैशबोर्ड पर 15cm व 30cm नमी और बारिश के स्लाइडर हिलाकर देखें—AI तुरंत निर्णय, लीटर और समय को आपके सामने बदलता है!",
        "badgeEn": "STEP 3 OF 5 • INTERACTIVITY",
        "badgeHi": "चरण 3 / 5 • इनलाइन कंट्रोल",
      },
      {
        "icon": Icons.security_rounded,
        "titleEn": "Safety latch and physical inspection",
        "titleHi": 'सुरक्षा लॉक और मौके पर जांच',
        "subtitleEn": 'Independent electrical protection is required.',
        "subtitleHi": 'स्वतंत्र विद्युत सुरक्षा जरूरी है।',
        "descEn": 'Safety simulations are not physical protection tests. Reset needs deliberate confirmation and fresh safe readings. No fixed trip time or physical isolation is verified by the app.',
        "descHi": 'सुरक्षा सिमुलेशन वास्तविक हार्डवेयर टेस्ट नहीं है। रीसेट के लिए स्पष्ट पुष्टि और ताज़ा सुरक्षित रीडिंग चाहिए। ऐप निश्चित ट्रिप समय या वास्तविक अलगाव सत्यापित नहीं करता।',
        "badgeEn": "STEP 4 OF 5 • PUMP SAFETY",
        "badgeHi": "चरण 4 / 5 • फॉल्ट प्रोटेक्शन",
      },
      {
        "icon": Icons.touch_app_rounded,
        "titleEn": "Manual Override: Farmer is Boss",
        "titleHi": "किसान का नियंत्रण सर्वोपरि",
        "subtitleEn": 'Backend acknowledgement is not an emergency stop.',
        "subtitleHi": 'ऐप कमांड स्वतंत्र इमरजेंसी स्टॉप का विकल्प नहीं है।',
        "descEn": 'Pump requests require a configured connection and acknowledgement. Unknown or failed responses do not confirm physical OFF. Use an independent local emergency stop.',
        "descHi": 'पंप अनुरोध के लिए कॉन्फिगर किया हुआ कनेक्शन और पुष्टि चाहिए। अज्ञात या असफल उत्तर वास्तविक OFF की पुष्टि नहीं है। स्वतंत्र स्थानीय इमरजेंसी स्टॉप रखें।',
        "badgeEn": "STEP 5 OF 5 • YOU ARE READY",
        "badgeHi": "चरण 5 / 5 • तैयार हैं!",
      },
    ];

    final current = stepsData[step];

    return Container(
      color: Colors.black.withValues(alpha: 0.85),
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
          constraints: const BoxConstraints(maxWidth: 480),
          decoration: AppTheme.glassBox(
            color: AppTheme.surfaceDark,
            borderColor: AppTheme.accentGreen,
            glow: true,
            radius: 28,
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Tag & Language Button
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.accentGreen.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppTheme.accentGreen.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        (isHi ? current["badgeHi"] : current["badgeEn"])
                            as String,
                        style: const TextStyle(
                          color: AppTheme.accentGreen,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => state.toggleLanguage(),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceCardHigh,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.language,
                              size: 14,
                              color: AppTheme.accentCyan,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isHi ? "English" : "हिंदी",
                              style: const TextStyle(
                                color: AppTheme.accentCyan,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // Icon & Title
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceCardHigh,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.accentGreen.withValues(alpha: 0.5),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.accentGreen.withValues(alpha: 0.2),
                            blurRadius: 16,
                          ),
                        ],
                      ),
                      child: Icon(
                        current["icon"] as IconData,
                        color: AppTheme.accentGreen,
                        size: 32,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (isHi ? current["titleHi"] : current["titleEn"])
                                as String,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            (isHi
                                    ? current["subtitleHi"]
                                    : current["subtitleEn"])
                                as String,
                            style: const TextStyle(
                              color: AppTheme.accentCyan,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Description Box
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceCard,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  child: Text(
                    (isHi ? current["descHi"] : current["descEn"]) as String,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 13,
                      height: 1.55,
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // Progress Dots & Navigation Buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Step Indicator Dots
                    Row(
                      children: List.generate(5, (index) {
                        final isActive = index == step;
                        return Container(
                          margin: const EdgeInsets.only(right: 6),
                          width: isActive ? 22 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: isActive
                                ? AppTheme.accentGreen
                                : AppTheme.surfaceCardHigh,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        );
                      }),
                    ),

                    // Actions
                    Row(
                      children: [
                        if (step > 0)
                          TextButton(
                            onPressed: () => state.previousOnboardingStep(),
                            child: Text(
                              isHi ? "पीछे" : "Back",
                              style: const TextStyle(
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          onPressed: () => state.nextOnboardingStep(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.accentGreen,
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                          ),
                          child: Row(
                            children: [
                              Text(
                                step == 4
                                    ? (isHi ? "शुरू करें" : "Get Started")
                                    : (isHi ? "आगे" : "Next"),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                step == 4
                                    ? Icons.check_circle
                                    : Icons.arrow_forward_rounded,
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
