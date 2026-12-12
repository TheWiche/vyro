import 'package:flutter/material.dart';

import '../../../../core/platform/vyro_device.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';

/// Draws a mint focus ring around any focusable descendant (InkWell, buttons,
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
    this.width = 3,
  });

  final Widget child;
  final double radius;
  final double width;

  @override
  Widget build(BuildContext context) {
    if (!VyroDevice.isTv) return child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused || !context.mounted) return;
        Scrollable.ensureVisible(
          context,
          alignment: 0.5,
          duration: VyroMotion.fast,
          curve: VyroMotion.settle,
        );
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
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: focused
                      ? VyroThemeTokens.of(ctx).primary
                      : Colors.transparent,
                  width: width,
                ),
              ),
              child: child,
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
