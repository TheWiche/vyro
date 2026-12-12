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
