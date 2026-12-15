import 'dart:io';

import 'package:flutter/widgets.dart';

import '../services/native_platform_service.dart';

/// Form factor the UI is laid out for.
enum VyroFormFactor { phone, desktop, tv }

/// How much of the TV edge is kept clear of content (overscan margin).
/// Backgrounds always paint edge to edge; only content respects it.
enum VyroTvMargin {
  none(0, 0, 'Sin márgenes'),
  normal(0.02, 0.025, 'Normal'),
  wide(0.05, 0.05, 'Amplio');

  const VyroTvMargin(this.horizontal, this.vertical, this.label);

  /// Fraction of the screen width / height kept clear on each side.
  final double horizontal;
  final double vertical;
  final String label;

  static VyroTvMargin parse(String? raw) => VyroTvMargin.values.firstWhere(
    (m) => m.name == raw,
    orElse: () => VyroTvMargin.normal,
  );
}

/// Resolves what kind of device VYRO runs on.
///
/// TV is detected natively (UiModeManager / leanback feature) once at startup
/// via [VyroDevice.initialize]. Phone vs. desktop is decided by width in the
/// layout code, but a TV always wins: it is driven by a D-pad remote, so it
/// needs focus navigation and ten-foot sizing regardless of resolution.
class VyroDevice {
  VyroDevice._();

  static bool _isTv = false;

  /// True on Android TV, Google TV and Fire TV.
  static bool get isTv => _isTv;

  /// True when no touch or mouse is the primary input (TV remote).
  static bool get usesDirectionalPad => _isTv;

  static Future<void> initialize() async {
    if (!Platform.isAndroid) {
      _isTv = false;
      return;
    }
    try {
      _isTv = await NativePlatformService.instance.isTelevision();
    } catch (_) {
      _isTv = false;
    }
  }

  @visibleForTesting
  static set debugIsTv(bool value) => _isTv = value;

  /// Layout breakpoint between phone and desktop/tablet composition.
  static const double desktopBreakpoint = 840;

  static VyroFormFactor of(BuildContext context) {
    if (_isTv) return VyroFormFactor.tv;
    final width = MediaQuery.sizeOf(context).width;
    return width >= desktopBreakpoint
        ? VyroFormFactor.desktop
        : VyroFormFactor.phone;
  }

  /// User-chosen TV margin (Ajustes > Márgenes de pantalla). Modern TVs show
  /// the whole panel, so the default is small; "Amplio" is the classic 5%
  /// for sets that still overscan.
  static VyroTvMargin tvMargin = VyroTvMargin.normal;

  /// Margins that keep TV content clear of the screen edge (see [tvMargin]).
  static EdgeInsets tvSafeInsets(BuildContext context) {
    if (!_isTv) return EdgeInsets.zero;
    final size = MediaQuery.sizeOf(context);
    return EdgeInsets.symmetric(
      horizontal: size.width * tvMargin.horizontal,
      vertical: size.height * tvMargin.vertical,
    );
  }
}
