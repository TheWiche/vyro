import 'package:flutter/material.dart';
import '../../core/platform/vyro_device.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';
import '../../core/theme/vyro_typography.dart';
import 'vyro_focusable.dart';

/// Section switcher set in type: the active title is large, the others sit
/// beside it small and quiet. Replaces pill/segmented tab bars.
class VyroEditorialTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final EdgeInsetsGeometry padding;
  final double activeSize;
  final double idleSize;

  /// Optional trailing widget (e.g. an action button) aligned to the right.
  final Widget? trailing;

  const VyroEditorialTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.padding = const EdgeInsets.fromLTRB(20, 4, 20, 8),
    this.activeSize = 32,
    this.idleSize = 17,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.base;
    final isTv = VyroDevice.isTv;
    // Ten-foot UI on TV: larger type, and each tab is a focus target.
    final scale = isTv ? 1.15 : 1.0;

    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Semantics(
                      button: true,
                      selected: i == index,
                      label: labels[i],
                      child: Builder(
                        builder: (_) {
                          final label = AnimatedDefaultTextStyle(
                            duration: dur,
                            curve: VyroMotion.settle,
                            style: VyroTypography.headingLarge.copyWith(
                              fontSize:
                                  (i == index ? activeSize : idleSize) * scale,
                              fontWeight: i == index
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              letterSpacing: i == index ? -1.2 : -0.2,
                              height: 1.05,
                              color: i == index
                                  ? tokens.textPrimary
                                  : tokens.textSecondary.withValues(
                                      alpha: 0.75,
                                    ),
                            ),
                            child: Text(labels[i], maxLines: 1),
                          );
                          // Hit area >= 48dp tall without changing the type.
                          final padded = ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              widthFactor: 1,
                              heightFactor: 1,
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: i == labels.length - 1 ? 0 : 18,
                                  top: isTv ? 10 : 6,
                                  bottom: isTv ? 10 : 6,
                                ),
                                child: label,
                              ),
                            ),
                          );
                          if (isTv) {
                            return VyroFocusable(
                              onTap: () => onChanged(i),
                              borderRadius: 8,
                              focusScale: 1.0,
                              ringWidth: 2,
                              semanticLabel: labels[i],
                              child: padded,
                            );
                          }
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onChanged(i),
                            child: padded,
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
