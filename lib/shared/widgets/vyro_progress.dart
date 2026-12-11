import 'package:flutter/material.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';

/// Thin rounded progress thread. Determinate values glide to their target;
/// a null [value] falls back to the indeterminate sweep.
class VyroProgress extends StatelessWidget {
  final double? value;
  final Color? color;
  final double height;

  const VyroProgress({
    super.key,
    this.value,
    this.color,
    this.height = 3,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final fill = color ?? tokens.primary;
    final radius = BorderRadius.circular(height);

    if (value == null) {
      return ClipRRect(
        borderRadius: radius,
        child: LinearProgressIndicator(
          minHeight: height,
          backgroundColor: tokens.progressTrack,
          valueColor: AlwaysStoppedAnimation<Color>(fill),
        ),
      );
    }

    final target = value!.clamp(0.0, 1.0);
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.progressTrack,
          borderRadius: radius,
        ),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: target),
          duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.base,
          curve: VyroMotion.settle,
          builder: (context, v, _) => Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: v,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(color: fill, borderRadius: radius),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
