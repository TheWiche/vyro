import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_focus_ring.dart';
import '../../../../../shared/widgets/vyro_focusable.dart';
import '../../../../../shared/widgets/vyro_pulse.dart';

/// TV only: D-pad focus + ring around a custom tappable. Passthrough elsewhere.
Widget musicTvWrap({
  required Widget child,
  required VoidCallback onTap,
  bool autofocus = false,
  double radius = 14,
}) {
  if (!VyroDevice.isTv) return child;
  return VyroFocusable(
    onTap: onTap,
    autofocus: autofocus,
    borderRadius: radius,
    focusScale: 1.03,
    child: child,
  );
}

/// Focus ring around a text field while it (or a descendant) has focus.
class MusicTvFocusRing extends StatefulWidget {
  final VyroThemeTokens tokens;
  final double radius;
  final Widget child;

  const MusicTvFocusRing({
    super.key,
    required this.tokens,
    required this.radius,
    required this.child,
  });

  @override
  State<MusicTvFocusRing> createState() => _MusicTvFocusRingState();
}

class _MusicTvFocusRingState extends State<MusicTvFocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (v) => setState(() => _focused = v),
      child: VyroFocusRing(
        focused: _focused,
        radius: widget.radius,
        scale: 1.0,
        reduceMotion: widget.tokens.reduceAnimations,
        child: widget.child,
      ),
    );
  }
}

TextStyle musicRowTitle(Color color) => VyroTypography.label.copyWith(
  fontSize: 15,
  fontWeight: FontWeight.w600,
  color: color,
  height: 1.25,
);

TextStyle musicRowMeta(VyroThemeTokens tokens) => VyroTypography.bodySmall
    .copyWith(fontSize: 12, color: tokens.textSecondary, height: 1.3);

/// Borderless row with a tonal press state.
class VyroRowShell extends StatelessWidget {
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final Widget child;

  const VyroRowShell({
    super.key,
    required this.tokens,
    required this.onTap,
    this.onLongPress,
    this.autofocus = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (VyroDevice.isTv) {
      return VyroFocusable(
        onTap: onTap,
        onLongPress: onLongPress,
        autofocus: autofocus,
        borderRadius: 18,
        focusScale: 1.02,
        ringWidth: 2,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: child,
        ),
      );
    }
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(18),
      onSecondaryTapDown: onLongPress == null ? null : (_) => onLongPress!(),
      highlightColor: tokens.surface,
      splashColor: tokens.primary.withValues(alpha: 0.08),
      hoverColor: tokens.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: child,
      ),
    );
  }
}

class VyroPulseLoader extends StatelessWidget {
  final VyroThemeTokens tokens;
  final String label;

  const VyroPulseLoader({super.key, required this.tokens, required this.label});

  @override
  Widget build(BuildContext context) {
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 168,
          height: 44,
          child: VyroWaveform(
            seed: 'vyro-loading',
            progress: 0,
            height: 44,
            loading: true,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          label,
          style: VyroTypography.bodySmall.copyWith(color: tokens.textSecondary),
        ),
      ],
    );
    return Center(child: body);
  }
}

class VyroEmptyNote extends StatelessWidget {
  final VyroThemeTokens tokens;
  final IconData icon;
  final String title;
  final String body;

  const VyroEmptyNote({
    super.key,
    required this.tokens,
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 80),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(icon, size: 28, color: tokens.textSecondary),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: VyroTypography.headingSmall.copyWith(
                fontSize: 18,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VyroTonalAction extends StatelessWidget {
  final VyroThemeTokens tokens;
  final IconData icon;
  final String label;
  final bool filled;
  final bool autofocus;
  final VoidCallback onTap;

  const VyroTonalAction({
    super.key,
    required this.tokens,
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = filled ? tokens.onPrimary : tokens.textPrimary;
    Widget button(bool focused) => Material(
      color: VyroFocusStyle.fill(
        filled ? tokens.primary : tokens.elevated,
        focused,
      ),
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        autofocus: autofocus,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: VyroDevice.isTv ? 56 : 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: VyroTypography.label.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!VyroDevice.isTv) return button(false);
    return VyroTvFocusRing(
      radius: 22,
      scale: VyroFocusStyle.scale,
      child: Builder(builder: (ctx) => button(VyroFocusHighlight.of(ctx))),
    );
  }
}

/// Text chip: tonal, no border. Active chips morph from pill to squircle.
class VyroChip extends StatelessWidget {
  final String label;
  final bool active;
  final bool autofocus;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const VyroChip({
    super.key,
    required this.label,
    required this.active,
    required this.tokens,
    required this.onTap,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.base;
    final tv = VyroDevice.isTv;
    final chip = Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedContainer(
            duration: dur,
            curve: VyroMotion.snap,
            height: tv ? 44 : 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active
                  ? tokens.primary.withValues(alpha: 0.18)
                  : tokens.surface,
              borderRadius: BorderRadius.circular(active ? 12 : 18),
            ),
            child: Text(
              label,
              style: VyroTypography.bodySmall.copyWith(
                fontSize: 13,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active ? tokens.primary : tokens.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
    if (!tv) return chip;
    return Center(
      child: VyroFocusable(
        semanticLabel: label,
        onTap: onTap,
        autofocus: autofocus,
        borderRadius: 22,
        focusScale: 1.05,
        child: chip,
      ),
    );
  }
}
