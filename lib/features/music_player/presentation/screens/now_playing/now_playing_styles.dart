import 'package:flutter/material.dart';

import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';

Duration nowPlayingMotion(VyroThemeTokens tokens, Duration d) =>
    tokens.reduceAnimations ? Duration.zero : d;

/// Focus ring + tint for Material icon buttons on TV (D-pad navigation).
ButtonStyle? nowPlayingTvIconStyle(VyroThemeTokens tokens) {
  if (!VyroDevice.isTv) return null;
  return ButtonStyle(
    shape: const WidgetStatePropertyAll(CircleBorder()),
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: tokens.primary, width: 3)
          : null,
    ),
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? tokens.primary.withValues(alpha: 0.16)
          : null,
    ),
  );
}

const nowPlayingSheetShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
);

TextStyle nowPlayingSheetTitle(VyroThemeTokens tokens) =>
    VyroTypography.headingLarge.copyWith(
      fontSize: 26,
      fontWeight: FontWeight.w800,
      color: tokens.textPrimary,
    );

/// Backdrop colour for the player, taken from the cover's dominant [tint].
///
/// The tint is darkened and tamed first (lightness 0.20-0.38, saturation
/// 0.30-0.75) so a bright cover (yellow, white) still leaves the light text
/// readable, then mixed into the [background] by [strength]. Without a tint
/// the plain [background] is returned.
Color nowPlayingBackdrop(Color? tint, Color background, double strength) {
  if (tint == null) return background;
  final hsl = HSLColor.fromColor(tint);
  final tamed = hsl
      .withLightness(hsl.lightness.clamp(0.20, 0.38))
      .withSaturation(hsl.saturation.clamp(0.30, 0.75))
      .toColor();
  return Color.lerp(background, tamed, strength)!;
}
