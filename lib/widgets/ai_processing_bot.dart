import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A calm, local-only status indicator for a request that is actually pending.
///
/// The caller owns request state and should only mount this while work is active.
class AiProcessingBot extends StatefulWidget {
  final String message;

  const AiProcessingBot({super.key, required this.message});

  @override
  State<AiProcessingBot> createState() => _AiProcessingBotState();
}

class _AiProcessingBotState extends State<AiProcessingBot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  bool _reduceMotion = false;
  bool? _motionPreference;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shouldReduceMotion = MediaQuery.of(context).disableAnimations;
    if (shouldReduceMotion == _motionPreference) return;
    _motionPreference = shouldReduceMotion;
    _reduceMotion = shouldReduceMotion;
    if (_reduceMotion) {
      _animation
        ..stop()
        ..value = 0;
    } else {
      _animation.repeat();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      label: widget.message,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.borderLight),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _animation,
                builder: (context, child) {
                  final bob = _reduceMotion
                      ? 0.0
                      : math.sin(_animation.value * math.pi * 2) * 2;
                  return Transform.translate(
                    offset: Offset(0, bob),
                    child: child,
                  );
                },
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceCardHigh,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppTheme.accentGreen.withValues(alpha: 0.55),
                    ),
                  ),
                  child: const Icon(
                    Icons.smart_toy_rounded,
                    size: 19,
                    color: AppTheme.accentGreen,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  widget.message,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              for (var index = 0; index < 3; index++) ...[
                if (index > 0) const SizedBox(width: 3),
                _ThinkingDot(animation: _animation, index: index),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ThinkingDot extends StatelessWidget {
  final Animation<double> animation;
  final int index;

  const _ThinkingDot({required this.animation, required this.index});

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final phase = (animation.value * 3 - index).abs() % 3;
        final active = !reduceMotion && phase < 1;
        return Opacity(
          opacity: reduceMotion ? 0.65 : (active ? 1 : 0.35),
          child: child,
        );
      },
      child: Container(
        width: 4,
        height: 4,
        decoration: const BoxDecoration(
          color: AppTheme.accentGreen,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}
