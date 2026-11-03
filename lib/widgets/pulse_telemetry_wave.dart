import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class PulseTelemetryWave extends StatefulWidget {
  final bool isRunning;
  final double flowLpm;
  final double pressureBar;

  const PulseTelemetryWave({
    super.key,
    required this.isRunning,
    required this.flowLpm,
    required this.pressureBar,
  });

  @override
  State<PulseTelemetryWave> createState() => _PulseTelemetryWaveState();
}

class _PulseTelemetryWaveState extends State<PulseTelemetryWave>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          size: const Size(double.infinity, 54),
          painter: _WavePainter(
            progress: _controller.value,
            isRunning: widget.isRunning,
            flowLpm: widget.flowLpm,
            pressureBar: widget.pressureBar,
          ),
        );
      },
    );
  }
}

class _WavePainter extends CustomPainter {
  final double progress;
  final bool isRunning;
  final double flowLpm;
  final double pressureBar;

  _WavePainter({
    required this.progress,
    required this.isRunning,
    required this.flowLpm,
    required this.pressureBar,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = isRunning
          ? AppTheme.accentCyan
          : AppTheme.textMuted.withValues(alpha: 0.4)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    final glowPaint = Paint()
      ..color = isRunning
          ? AppTheme.accentCyan.withValues(alpha: 0.25)
          : Colors.transparent
      ..strokeWidth = 6.0
      ..style = PaintingStyle.stroke;

    final path = Path();
    final midY = size.height / 2.0;

    path.moveTo(0, midY);

    final amplitude = isRunning ? min(18.0, 6.0 + (flowLpm / 15.0)) : 1.5;
    final waveLength = size.width / 3.0;

    for (double x = 0; x <= size.width; x += 4) {
      double y;
      if (isRunning) {
        // High-tech medical ECG / pulse wave hybrid
        final phase = (x / waveLength * 2 * pi) - (progress * 2 * pi);
        final pulsePeak = sin(phase);
        final spike = (sin(phase * 3).abs() > 0.85)
            ? sin(phase * 4) * amplitude * 1.5
            : 0;
        y = midY + pulsePeak * amplitude * 0.5 + spike;
      } else {
        y =
            midY +
            sin((x / size.width * 4 * pi) - (progress * 2 * pi)) * amplitude;
      }
      path.lineTo(x, y);
    }

    // Draw shadow / glow
    if (isRunning) {
      canvas.drawPath(path, glowPaint);
    }
    canvas.drawPath(path, linePaint);

    // Draw moving radar dot
    if (isRunning) {
      final dotX = (progress * size.width) % size.width;
      final dotY = midY;
      final dotPaint = Paint()
        ..color = AppTheme.accentGreen
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(dotX, dotY), 3.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isRunning != isRunning ||
        oldDelegate.flowLpm != flowLpm;
  }
}
