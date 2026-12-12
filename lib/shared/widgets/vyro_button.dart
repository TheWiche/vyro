import 'package:flutter/material.dart';
import '../../core/platform/vyro_device.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_dimensions.dart';
import '../../core/theme/vyro_typography.dart';
import 'vyro_focus_ring.dart';
import 'vyro_focusable.dart';

enum VyroButtonVariant {
  /// Mint filled.
  primary,

  /// Tonal fill, no border.
  secondary,

  /// Red-tinted tonal fill.
  danger,

  /// Text only, no fill.
  ghost,
}

class VyroButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool isLoading;
  final VyroButtonVariant variant;
  final double? height;

  /// Requests initial focus (remote / keyboard users).
  final bool autofocus;

  const VyroButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.isLoading = false,
    this.variant = VyroButtonVariant.primary,
    this.height,
    this.autofocus = false,
  });

  static const _radius = BorderRadius.all(Radius.circular(16));

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final enabled = onPressed != null && !isLoading;
    final isTv = VyroDevice.isTv;
    // TV: minimum 56 dp focus target, and remote Select activates via VyroFocusable.
    final baseHeight = height ?? VyroDimensions.buttonHeight;
    final btnHeight = isTv && baseHeight < 56 ? 56.0 : baseHeight;
    final tap = enabled ? onPressed : null;

    final (Color bg, Color fg) = switch (variant) {
      VyroButtonVariant.primary => (
          enabled ? tokens.primary : tokens.elevated,
          enabled ? tokens.onPrimary : tokens.disabled,
        ),
      VyroButtonVariant.secondary => (
          tokens.elevated,
          enabled ? tokens.textPrimary : tokens.disabled,
        ),
      VyroButtonVariant.danger => (
          tokens.error.withValues(alpha: enabled ? 0.14 : 0.06),
          tokens.error,
        ),
      VyroButtonVariant.ghost => (
          Colors.transparent,
          enabled ? tokens.primary : tokens.disabled,
        ),
    };

    Widget buildButton(bool focused) => SizedBox(
      height: btnHeight,
      width: double.infinity,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: VyroFocusStyle.fill(bg, focused),
          borderRadius: _radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            autofocus: autofocus && !isTv,
            onTap: isTv ? null : tap,
            borderRadius: _radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: VyroDimensions.space4,
              ),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (isLoading) ...[
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: fg,
                        ),
                      ),
                      const SizedBox(width: VyroDimensions.space3),
                    ] else if (icon != null) ...[
                      Icon(icon, size: 20, color: fg),
                      const SizedBox(width: VyroDimensions.space2),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: VyroTypography.button.copyWith(color: fg),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (!isTv) return buildButton(false);
    return VyroFocusable(
      onTap: tap,
      autofocus: autofocus,
      borderRadius: 16,
      semanticLabel: label,
      child: Builder(
        builder: (ctx) => buildButton(VyroFocusHighlight.of(ctx)),
      ),
    );
  }
}
