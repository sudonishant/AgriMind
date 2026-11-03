import 'package:flutter/material.dart';

import '../models/agrimind_state.dart';
import '../theme/app_theme.dart';

class Hero3dDisplay extends StatefulWidget {
  final AgriMindState state;

  const Hero3dDisplay({super.key, required this.state});

  @override
  State<Hero3dDisplay> createState() => _Hero3dDisplayState();
}

class _Hero3dDisplayState extends State<Hero3dDisplay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final pumpColor = s.pumpStateIsKnown
        ? (s.isPumpRunning ? AppTheme.accentGreen : AppTheme.textSecondary)
        : AppTheme.accentYellow;
    final pumpLabel = s.pumpCommandPending
        ? (s.isHindi ? 'पंप स्थिति जाँची जा रही है' : 'VERIFYING PUMP STATE')
        : s.pumpStateIsKnown
        ? (s.isPumpRunning
              ? (s.isHindi
                    ? 'पंप चालू • पुष्टि हुई'
                    : 'PUMP RUNNING • CONFIRMED')
              : (s.isHindi ? 'पंप बंद • पुष्टि हुई' : 'PUMP OFF • CONFIRMED'))
        : (s.isHindi ? 'पंप स्थिति अज्ञात' : 'PUMP STATE UNKNOWN');
    final isFresh = s.currentFieldSensorDataFresh;
    final sourceLabel = isFresh
        ? (s.isHindi ? 'ताज़ा रीडिंग' : 'FRESH READING')
        : (s.isHindi ? 'नमूना डेटा • लाइव नहीं' : 'SAMPLE DATA • NOT LIVE');

    return Container(
      height: 274,
      width: double.infinity,
      decoration: AppTheme.glassBox(
        color: AppTheme.surfaceDark,
        borderColor: pumpColor.withValues(alpha: 0.55),
        radius: 26,
        glow: s.pumpStateIsKnown && s.isPumpRunning,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: _animController,
              builder: (context, child) => Transform.scale(
                scale: 1.015 + (_animController.value * 0.018),
                child: child,
              ),
              child: Image.asset(
                'assets/images/agrimind_3d_core.jpg',
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => const ColoredBox(
                  color: AppTheme.surfaceCard,
                  child: Center(
                    child: Icon(
                      Icons.grass_rounded,
                      color: AppTheme.accentGreen,
                      size: 54,
                    ),
                  ),
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xCC07110D),
                    Color(0x1A07110D),
                    Color(0xDD07110D),
                  ],
                  stops: [0, 0.42, 1],
                ),
              ),
            ),
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final pumpPill = _StatusPill(
                    color: pumpColor,
                    icon: s.pumpStateIsKnown && s.isPumpRunning
                        ? Icons.water_drop_rounded
                        : Icons.info_outline_rounded,
                    text: pumpLabel,
                  );
                  final dataPill = _StatusPill(
                    color: isFresh
                        ? AppTheme.accentGreen
                        : AppTheme.accentYellow,
                    icon: isFresh
                        ? Icons.sensors_rounded
                        : Icons.science_outlined,
                    text: sourceLabel,
                  );
                  if (constraints.maxWidth < 350) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [pumpPill, const SizedBox(height: 6), dataPill],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: pumpPill),
                      const SizedBox(width: 8),
                      dataPill,
                    ],
                  );
                },
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: 94,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.isHindi ? 'खेत नियंत्रण केंद्र' : 'FIELD COMMAND CENTER',
                    style: const TextStyle(
                      color: AppTheme.accentGreen,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.8,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    s.currentField.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 25,
                      height: 1.05,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${s.cropName}  •  ${s.fieldAreaAcres.toStringAsFixed(1)} ${s.isHindi ? 'एकड़' : 'acres'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Row(
                children: [
                  Expanded(
                    child: _SensorPill(
                      label: s.isHindi ? 'नमी • 15 सेमी' : 'SOIL • 15 CM',
                      value: '${s.soilMoisture15cm.toInt()}%',
                      color: AppTheme.accentGreen,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _SensorPill(
                      label: s.isHindi ? 'नमी • 30 सेमी' : 'SOIL • 30 CM',
                      value: '${s.soilMoisture30cm.toInt()}%',
                      color: AppTheme.accentCyan,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _SensorPill(
                      label: s.isHindi ? 'मॉडल अनुमान' : 'MODEL ESTIMATE',
                      value: '${s.rootZoneDepletionDr.toInt()} mm',
                      color: AppTheme.accentYellow,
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
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.bgDark.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 8,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorPill extends StatelessWidget {
  const _SensorPill({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.bgDark.withValues(alpha: 0.91),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 8,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 17,
              height: 1,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }
}
