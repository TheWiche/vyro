import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';

/// Concentric mint rings that expand outward; the mic level widens them.
class ListeningPulse extends StatelessWidget {
  final Animation<double> animation;
  final double level;
  final bool analyzing;
  final VyroThemeTokens tokens;

  const ListeningPulse({
    super.key,
    required this.animation,
    required this.level,
    required this.analyzing,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    const box = 260.0;
    const core = 96.0;
    return SizedBox(
      width: box,
      height: box,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: RingsPainter(
                  animation: animation,
                  level: level,
                  color: tokens.primary,
                  coreRadius: core / 2,
                  still: tokens.reduceAnimations,
                ),
              ),
            ),
          ),
          AnimatedScale(
            scale: 1.0 + level * 0.14,
            duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.fast,
            curve: VyroMotion.settle,
            child: Container(
              width: core,
              height: core,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tokens.primary,
              ),
              child: Icon(
                analyzing ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                size: 38,
                color: tokens.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RingsPainter extends CustomPainter {
  final Animation<double> animation;
  final double level;
  final Color color;
  final double coreRadius;
  final bool still;

  RingsPainter({
    required this.animation,
    required this.level,
    required this.color,
    required this.coreRadius,
    required this.still,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;
    const rings = 3;
    for (var i = 0; i < rings; i++) {
      final double phase = still
          ? (i + 1) / (rings + 1)
          : (animation.value + i / rings) % 1.0;
      final eased = Curves.easeOutCubic.transform(phase);
      final reach = (1.0 + level * 0.18).clamp(1.0, 1.2);
      final r = math.min(
        coreRadius + (maxR - coreRadius) * eased * reach,
        maxR * 1.15,
      );
      final fade = still ? 0.5 : (1 - phase);
      final boost = 0.55 + 0.45 * level;
      final alpha = (fade * boost).clamp(0.0, 1.0);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: alpha * 0.10),
      );
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = color.withValues(alpha: alpha * 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(RingsPainter old) =>
      old.level != level ||
      old.color != color ||
      old.still != still ||
      old.coreRadius != coreRadius;
}
