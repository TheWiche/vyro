import 'package:flutter/material.dart';
import '../../core/theme/vyro_colors.dart';

class VyroCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final BorderRadius? borderRadius;
  final Color? backgroundColor;

  /// Border is OFF unless a color is passed explicitly.
  final Color? borderColor;
  final VoidCallback? onTap;

  const VyroCard({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius,
    this.backgroundColor,
    this.borderColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final radius = borderRadius ?? const BorderRadius.all(Radius.circular(20));
    final bg = backgroundColor ?? tokens.surface;

    final inner =
        padding != null ? Padding(padding: padding!, child: child) : child;

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: borderColor != null
            ? BorderSide(color: borderColor!, width: 1)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap != null
          ? InkWell(
              onTap: onTap,
              borderRadius: radius,
              child: inner,
            )
          : inner,
    );
  }
}
