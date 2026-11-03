import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';

class WaterBalanceView extends StatelessWidget {
  final AgriMindState state;

  const WaterBalanceView({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final isHi = s.isHindi;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Banner
          _buildHeader(isHi),

          const SizedBox(height: 14),

          // FAO-56 estimate card (computed from entered inputs and available state).
          _buildMathCard(s, isHi),

          const SizedBox(height: 14),

          // Inline Crop & Field Configuration
          _buildFieldConfigCard(s, isHi),

          const SizedBox(height: 14),

          const SizedBox(height: 14),

          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildHeader(bool isHi) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(
        color: AppTheme.surfaceCard,
        borderColor: AppTheme.accentGreen.withValues(alpha: 0.4),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.accentGreen.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.water_drop,
              color: AppTheme.accentGreen,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "P1 & P2 • FAO-56 ENGINE",
                  style: TextStyle(
                    color: AppTheme.accentCyan,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isHi
                      ? "रूट-जोन जल संतुलन एवं सटीक माप"
                      : "Precision Water Balance & Runtime",
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  isHi
                      ? "आदत से नहीं, जड़ों की कमी (Dr) को सटीक लीटर में मापकर सिंचाई।"
                      : "Pumping stops at exact measured litres, not at an estimated habit.",
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMathCard(AgriMindState s, bool isHi) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(color: AppTheme.surfaceDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHi
                ? "दर्ज इनपुट पर आधारित गणना (FAO-56)"
                : "ESTIMATE FROM ENTERED INPUTS (FAO-56)",
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildFormulaBox(
                "Root Depletion Dr",
                "${s.rootZoneDepletionDr.toStringAsFixed(1)} mm",
                AppTheme.accentYellow,
              ),
              const Icon(
                Icons.arrow_forward,
                size: 14,
                color: AppTheme.textMuted,
              ),
              _buildFormulaBox(
                "Target Volume",
                "${(s.decisionLitres / 1000).toStringAsFixed(1)}k L",
                AppTheme.accentCyan,
              ),
              const Icon(
                Icons.arrow_forward,
                size: 14,
                color: AppTheme.textMuted,
              ),
              _buildFormulaBox(
                "Pump Runtime",
                "${s.decisionDurationMinutes} min",
                AppTheme.accentGreen,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              isHi
                  ? "फॉर्मूला: ETc = 4.2 × Kc(${s.cropKc.toStringAsFixed(2)}) = ${s.etcDaily.toStringAsFixed(1)} मिमी/दिन। आवश्यक गहराई = Dr(${s.rootZoneDepletionDr.toStringAsFixed(1)}mm) → ${s.decisionLitres} लीटर।"
                  : "Formula: ETc = ET0(4.2) × Kc(${s.cropKc.toStringAsFixed(2)}) = ${s.etcDaily.toStringAsFixed(1)} mm/day. Estimated depth → ${s.decisionLitres} L. Runtime unavailable without a verified flow rate.",
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 11,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormulaBox(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
        ),
      ],
    );
  }

  Widget _buildFieldConfigCard(AgriMindState s, bool isHi) {
    final crops = [
      "Wheat (गेहूं)",
      "Rice/Paddy (धान)",
      "Tomato (टमाटर)",
      "Mustard (सरसों)",
      "Cotton (कपास)",
    ];
    final stages = [
      "Initial / Seedling",
      "Vegetative",
      "Flowering / Mid",
      "Maturity / Late",
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(color: AppTheme.surfaceCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHi ? "फसल एवं खेत की सेटिंग्स" : "CROP & FIELD PARAMETERS",
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 12),

          // Crop Dropdown
          Text(
            isHi ? "फसल चुनें" : "Select Crop",
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceDark,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.borderSubtle),
            ),
            child: DropdownButton<String>(
              value: crops.contains(s.cropName) ? s.cropName : null,
              hint: Text(isHi ? 'अपनी फसल चुनें' : 'Select your crop'),
              isExpanded: true,
              underline: const SizedBox(),
              dropdownColor: AppTheme.surfaceDark,
              items: crops
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (val) {
                if (val != null) s.setCropName(val);
              },
            ),
          ),

          const SizedBox(height: 12),

          // Crop Stage
          Text(
            isHi ? "फसल विकास अवस्था" : "Growth Stage",
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceDark,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.borderSubtle),
            ),
            child: DropdownButton<String>(
              value: stages.contains(s.cropStage) ? s.cropStage : null,
              hint: Text(isHi ? 'फसल अवस्था चुनें' : 'Select growth stage'),
              isExpanded: true,
              underline: const SizedBox(),
              dropdownColor: AppTheme.surfaceDark,
              items: stages
                  .map((st) => DropdownMenuItem(value: st, child: Text(st)))
                  .toList(),
              onChanged: (val) {
                if (val != null) s.setCropStage(val);
              },
            ),
          ),

          const SizedBox(height: 14),

          // Field Area Slider
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                isHi ? "खेत का क्षेत्रफल" : "Field Area",
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 12,
                ),
              ),
              Text(
                "${s.fieldAreaAcres.toStringAsFixed(1)} Acres (एकड़)",
                style: const TextStyle(
                  color: AppTheme.accentGreen,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Slider(
            value: s.fieldAreaAcres.clamp(0.5, 10.0),
            min: 0.5,
            max: 10.0,
            divisions: 19,
            activeColor: AppTheme.accentGreen,
            onChanged: (val) => s.setFieldAreaAcres(val),
          ),
        ],
      ),
    );
  }
}
