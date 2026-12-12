import 'package:flutter/material.dart';

import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_focusable.dart';
import 'now_playing_styles.dart';

/// Icon button without a box: mint when active, mist otherwise.
class VyroQuietIcon extends StatelessWidget {
  final VyroThemeTokens tokens;
  final IconData icon;
  final bool active;
  final bool plain;
  final bool expand;
  final double size;
  final String tooltip;
  final VoidCallback onTap;

  const VyroQuietIcon({
    super.key,
    required this.tokens,
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onTap,
    this.plain = false,
    this.expand = false,
    this.size = 24,
  });

  @override
  Widget build(BuildContext context) {
    final color = active
        ? tokens.primary
        : (plain ? tokens.textPrimary : tokens.textSecondary);
    final tv = VyroDevice.isTv;
    final button = IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      constraints: BoxConstraints(
        minWidth: tv ? 56 : 44,
        minHeight: tv ? 56 : 44,
      ),
      padding: EdgeInsets.zero,
      style: nowPlayingTvIconStyle(tokens),
      icon: AnimatedSwitcher(
        duration: nowPlayingMotion(tokens, VyroMotion.fast),
        child: Icon(
          icon,
          key: ValueKey('$icon$active'),
          size: tv ? size * 1.15 : size,
          color: color,
        ),
      ),
    );
    return expand ? Expanded(child: Center(child: button)) : button;
  }
}

/// Play button that morphs circle <-> squircle with the playing state.
class VyroPlayMorphButton extends StatelessWidget {
  final VyroThemeTokens tokens;
  final bool isPlaying;
  final VoidCallback onTap;
  final double size;
  final String? tooltip;
  final bool autofocus;

  /// TV only: lets the host move focus here (e.g. when controls are revealed).
  final FocusNode? focusNode;

  const VyroPlayMorphButton({
    super.key,
    required this.tokens,
    required this.isPlaying,
    required this.onTap,
    this.size = 76,
    this.tooltip,
    this.autofocus = false,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    Widget button = Semantics(
      button: true,
      label: isPlaying ? 'Pausar' : 'Reproducir',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: nowPlayingMotion(tokens, VyroMotion.base),
            curve: VyroMotion.snap,
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: tokens.primary,
              borderRadius: BorderRadius.circular(
                isPlaying ? size * 0.34 : size / 2,
              ),
            ),
            child: Center(
              child: AnimatedSwitcher(
                duration: nowPlayingMotion(tokens, VyroMotion.fast),
                child: Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  key: ValueKey(isPlaying),
                  color: tokens.onPrimary,
                  size: size * 0.52,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (VyroDevice.isTv) {
      return VyroFocusable(
        semanticLabel: isPlaying ? 'Pausar' : 'Reproducir',
        autofocus: autofocus,
        focusNode: focusNode,
        onTap: onTap,
        borderRadius: isPlaying ? size * 0.34 : size / 2,
        focusScale: 1.08,
        ringWidth: 3,
        child: button,
      );
    }
    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

/// Tonal selectable pill for sheets: elevated surface, mint when selected.
class VyroChoicePill extends StatelessWidget {
  final VyroThemeTokens tokens;
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  final bool autofocus;

  const VyroChoicePill({
    super.key,
    required this.tokens,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tokens.onPrimary : tokens.textPrimary;
    final tv = VyroDevice.isTv;
    final pill = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: nowPlayingMotion(tokens, VyroMotion.base),
        curve: VyroMotion.snap,
        constraints: BoxConstraints(minHeight: tv ? 56 : 44),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? tokens.primary : tokens.elevated,
          borderRadius: BorderRadius.circular(selected ? 22 : 16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: selected ? fg : tokens.textSecondary),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: VyroTypography.label.copyWith(
                fontSize: tv ? 16 : 14,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
    if (!tv) return pill;
    return VyroFocusable(
      semanticLabel: label,
      onTap: onTap,
      autofocus: autofocus,
      borderRadius: selected ? 22 : 16,
      focusScale: 1.05,
      child: pill,
    );
  }
}

class VyroSheetHandle extends StatelessWidget {
  const VyroSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Center(
        child: Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: tokens.textSecondary.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}
