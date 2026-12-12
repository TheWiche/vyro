import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/platform/vyro_device.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';
import 'vyro_focus_reveal.dart';

/// The ONE focus treatment for remote / keyboard navigation.
///
/// A double ring: [ring] (ice) on the outside and [gap] (obsidian) on the
/// inside. Whatever the surface is (mint, white, obsidian, cover art), at
/// least one of the two bands contrasts with it by >= 3:1 and the two bands
/// contrast with each other (see test/vyro_focus_style_test.dart), so the
/// cursor is always findable. A slight lift (scale + shadow) comes with it.
class VyroFocusStyle {
  VyroFocusStyle._();

  static const Color ring = VyroColors.ice;
  static const Color gap = VyroColors.obsidian;
  static const double ringWidth = 3;
  static const double gapWidth = 2;

  /// Default lift for focusable cards, buttons and rows.
  static const double scale = 1.05;

  /// Total thickness of both bands.
  static double thickness(double outer) =>
      math.max(outer, ringWidth) + gapWidth;

  /// Fill treatment for filled controls (mint buttons...): light fills get
  /// slightly darker, everything else slightly lighter, while focused.
  static Color fill(Color base, bool focused) {
    if (!focused) return base;
    if (base.a < 0.5) return base;
    return base.computeLuminance() > 0.75
        ? Color.lerp(base, VyroColors.mist, 0.18)!
        : Color.lerp(base, VyroColors.ice, 0.2)!;
  }
}

/// Tells descendants (and the global TV overlay) that a [VyroFocusable] or
/// [VyroTvFocusRing] already draws the focus treatment for this subtree.
class VyroFocusHighlight extends InheritedWidget {
  const VyroFocusHighlight({
    super.key,
    required this.focused,
    required super.child,
  });

  final bool focused;

  /// Whether the nearest owner currently shows its focus treatment. Lets
  /// children (filled buttons) adjust their fill.
  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<VyroFocusHighlight>()
          ?.focused ??
      false;

  /// Whether some owner draws the ring for [context] (no dependency created).
  static bool owns(BuildContext context) =>
      context.getInheritedWidgetOfExactType<VyroFocusHighlight>() != null;

  @override
  bool updateShouldNotify(VyroFocusHighlight oldWidget) =>
      focused != oldWidget.focused;
}

/// Paints the double ring inside its bounds ([t] = 0..1 fades it in).
class VyroFocusRingPainter extends CustomPainter {
  const VyroFocusRingPainter({
    required this.t,
    required this.radius,
    this.outerWidth = VyroFocusStyle.ringWidth,
  });

  final double t;
  final double radius;
  final double outerWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || size.isEmpty) return;
    final outer = math.max(outerWidth, VyroFocusStyle.ringWidth);
    const inner = VyroFocusStyle.gapWidth;
    final alpha = t.clamp(0.0, 1.0);

    RRect band(double inset, double r) => RRect.fromRectAndRadius(
      Rect.fromLTWH(
        inset,
        inset,
        math.max(0, size.width - inset * 2),
        math.max(0, size.height - inset * 2),
      ),
      Radius.circular(math.max(0, r)),
    );

    final outerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = outer
      ..isAntiAlias = true
      ..color = VyroFocusStyle.ring.withValues(alpha: alpha);
    final innerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = inner
      ..isAntiAlias = true
      ..color = VyroFocusStyle.gap.withValues(alpha: alpha);

    canvas.drawRRect(band(outer / 2, radius - outer / 2), outerPaint);
    canvas.drawRRect(
      band(outer + inner / 2, radius - outer - inner / 2),
      innerPaint,
    );
  }

  @override
  bool shouldRepaint(VyroFocusRingPainter old) =>
      old.t != t || old.radius != radius || old.outerWidth != outerWidth;
}

/// Wraps [child] with the focus treatment: double ring, lift (scale) and a soft
/// shadow, all animated with [VyroMotion.fast] (instant when [reduceMotion]).
class VyroFocusRing extends StatelessWidget {
  const VyroFocusRing({
    super.key,
    required this.focused,
    required this.child,
    this.radius = 14,
    this.scale = VyroFocusStyle.scale,
    this.ringWidth = VyroFocusStyle.ringWidth,
    this.reduceMotion = false,
  });

  final bool focused;
  final Widget child;
  final double radius;
  final double scale;
  final double ringWidth;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: focused ? 1 : 0),
      duration: reduceMotion ? Duration.zero : VyroMotion.fast,
      curve: VyroMotion.settle,
      child: child,
      builder: (context, t, child) {
        // Constant structure: the child must never be re-mounted on focus.
        return Transform.scale(
          scale: 1 + (scale - 1) * t,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: t == 0
                  ? const []
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.38 * t),
                        blurRadius: 18 * t,
                        offset: Offset(0, 6 * t),
                      ),
                    ],
            ),
            child: CustomPaint(
              foregroundPainter: VyroFocusRingPainter(
                t: t,
                radius: radius,
                outerWidth: ringWidth,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Draws the focus ring around any focusable descendant (InkWell, buttons,
/// text fields, popup menus) and keeps it in view while D-pad navigating.
///
/// It is a pure pass-through everywhere except on TV, so phone and desktop
/// output stays identical. The child keeps owning its own focus node. When
/// rings are nested, only the innermost ring around the focused node shows.
class VyroTvFocusRing extends StatelessWidget {
  const VyroTvFocusRing({
    super.key,
    required this.child,
    this.radius = 14,
    this.width = VyroFocusStyle.ringWidth,
    this.scale = 1.0,
  });

  final Widget child;
  final double radius;
  final double width;

  /// Lift while focused (1.0 = ring only; use for isolated buttons/chips).
  final double scale;

  @override
  Widget build(BuildContext context) {
    if (!VyroDevice.isTv) return child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused && context.mounted) vyroRevealFocused(context);
      },
      child: Builder(
        builder: (ctx) {
          final node = Focus.of(ctx);
          final primaryContext = FocusManager.instance.primaryFocus?.context;
          final owner = primaryContext
              ?.getInheritedWidgetOfExactType<_RingScope>();
          final focused = node.hasFocus && identical(owner?.node, node);
          return _RingScope(
            node: node,
            child: VyroFocusHighlight(
              focused: focused,
              child: VyroFocusRing(
                focused: focused,
                radius: radius,
                ringWidth: width,
                scale: scale,
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RingScope extends InheritedWidget {
  const _RingScope({required this.node, required super.child});

  final FocusNode node;

  @override
  bool updateShouldNotify(_RingScope oldWidget) => node != oldWidget.node;
}

/// Minimum interactive height for ten-foot UI (56 dp) on TV, [phone] elsewhere.
double vyroTvMinTarget(double phone) =>
    VyroDevice.isTv && phone < 56 ? 56 : phone;
