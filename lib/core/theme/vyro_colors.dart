import 'package:flutter/material.dart';

/// Official VYRO Color System (Obsidian, Slate, Graphite, Mint Pulse, Ice, Mist).
class VyroColors {
  VyroColors._();

  // ==========================================
  // VYRO DARK (Primary Official Identity)
  // ==========================================
  static const obsidian = Color(0xFF0C1117);
  static const slate = Color(0xFF151C24);
  static const graphite = Color(0xFF222C36);
  static const mintPulse = Color(0xFF42DDB5);
  static const onMint = Color(0xFF071A15);
  static const ice = Color(0xFFF1F5F7);
  static const mist = Color(0xFF8D9BAA);
  static const border = Color(0xFF28333D);
  static const darkDisabled = Color(0xFF566371);
  static const darkProgressTrack = Color(0xFF222C36);

  // Semantic colors
  static const success = Color(0xFF42DDB5);
  static const error = Color(0xFFFF6B72);
  static const warning = Color(0xFFF0B96B);

  // ==========================================
  // AMOLED PURE BLACK OPTION
  // ==========================================
  static const amoledBackground = Color(0xFF000000);
  static const amoledSurface = Color(0xFF0B1016);
  static const amoledElevated = Color(0xFF151C24);
  static const amoledBorder = Color(0xFF202933);

  // ==========================================
  // VYRO LIGHT (Optional Light Mode)
  // ==========================================
  static const lightBackground = Color(0xFFF4F7F9);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightElevated = Color(0xFFEAF0F4);
  static const lightMint = Color(0xFF0B7D61);
  static const lightOnMint = Color(0xFFFFFFFF);
  static const lightTextPrimary = Color(0xFF0C1117);
  static const lightTextSecondary = Color(0xFF5B6978);
  static const lightBorder = Color(0xFFD9E1E8);
  static const lightDisabled = Color(0xFFA0ACB8);
  static const lightProgressTrack = Color(0xFFE2E9EF);
  static const lightError = Color(0xFFD93848);
  static const lightWarning = Color(0xFFB87414);

  static const white = Color(0xFFFFFFFF);
  static const black = Color(0xFF000000);
}

@immutable
class VyroThemeTokens extends ThemeExtension<VyroThemeTokens> {
  final Color background;
  final Color surface;
  final Color elevated;
  final Color primary;
  final Color onPrimary;
  final Color success;
  final Color error;
  final Color warning;
  final Color textPrimary;
  final Color textSecondary;
  final Color border;
  final Color disabled;
  final Color progressTrack;
  final bool isDark;
  final bool isAmoled;
  final bool reduceAnimations;

  const VyroThemeTokens({
    required this.background,
    required this.surface,
    required this.elevated,
    required this.primary,
    required this.onPrimary,
    required this.success,
    required this.error,
    required this.warning,
    required this.textPrimary,
    required this.textSecondary,
    required this.border,
    required this.disabled,
    required this.progressTrack,
    required this.isDark,
    required this.isAmoled,
    required this.reduceAnimations,
  });

  // Compatibility getters so semantic roles stay uniform across screens.
  Color get card => surface;
  Color get divider => border;
  Color get audio => primary;
  Color get video => primary;
  Color get secondary => mistFallback;
  Color get mistFallback => textSecondary;

  static VyroThemeTokens of(BuildContext context) {
    final ext = Theme.of(context).extension<VyroThemeTokens>();
    if (ext != null) return ext;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? defaultDark : defaultLight;
  }

  static const VyroThemeTokens defaultDark = VyroThemeTokens(
    background: VyroColors.obsidian,
    surface: VyroColors.slate,
    elevated: VyroColors.graphite,
    primary: VyroColors.mintPulse,
    onPrimary: VyroColors.onMint,
    success: VyroColors.success,
    error: VyroColors.error,
    warning: VyroColors.warning,
    textPrimary: VyroColors.ice,
    textSecondary: VyroColors.mist,
    border: VyroColors.border,
    disabled: VyroColors.darkDisabled,
    progressTrack: VyroColors.darkProgressTrack,
    isDark: true,
    isAmoled: false,
    reduceAnimations: false,
  );

  static const VyroThemeTokens defaultLight = VyroThemeTokens(
    background: VyroColors.lightBackground,
    surface: VyroColors.lightSurface,
    elevated: VyroColors.lightElevated,
    primary: VyroColors.lightMint,
    onPrimary: VyroColors.lightOnMint,
    success: VyroColors.lightMint,
    error: VyroColors.lightError,
    warning: VyroColors.lightWarning,
    textPrimary: VyroColors.lightTextPrimary,
    textSecondary: VyroColors.lightTextSecondary,
    border: VyroColors.lightBorder,
    disabled: VyroColors.lightDisabled,
    progressTrack: VyroColors.lightProgressTrack,
    isDark: false,
    isAmoled: false,
    reduceAnimations: false,
  );

  @override
  VyroThemeTokens copyWith({
    Color? background,
    Color? surface,
    Color? elevated,
    Color? primary,
    Color? onPrimary,
    Color? success,
    Color? error,
    Color? warning,
    Color? textPrimary,
    Color? textSecondary,
    Color? border,
    Color? disabled,
    Color? progressTrack,
    bool? isDark,
    bool? isAmoled,
    bool? reduceAnimations,
  }) {
    return VyroThemeTokens(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      elevated: elevated ?? this.elevated,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      success: success ?? this.success,
      error: error ?? this.error,
      warning: warning ?? this.warning,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      border: border ?? this.border,
      disabled: disabled ?? this.disabled,
      progressTrack: progressTrack ?? this.progressTrack,
      isDark: isDark ?? this.isDark,
      isAmoled: isAmoled ?? this.isAmoled,
      reduceAnimations: reduceAnimations ?? this.reduceAnimations,
    );
  }

  @override
  VyroThemeTokens lerp(ThemeExtension<VyroThemeTokens>? other, double t) {
    if (other is! VyroThemeTokens) return this;
    return VyroThemeTokens(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      elevated: Color.lerp(elevated, other.elevated, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      success: Color.lerp(success, other.success, t)!,
      error: Color.lerp(error, other.error, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      border: Color.lerp(border, other.border, t)!,
      disabled: Color.lerp(disabled, other.disabled, t)!,
      progressTrack: Color.lerp(progressTrack, other.progressTrack, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
      isAmoled: t < 0.5 ? isAmoled : other.isAmoled,
      reduceAnimations: t < 0.5 ? reduceAnimations : other.reduceAnimations,
    );
  }
}
