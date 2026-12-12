import 'dart:io';

import 'package:flutter/widgets.dart';

import '../services/native_platform_service.dart';

/// Form factor the UI is laid out for.
enum VyroFormFactor { phone, desktop, tv }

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

  /// Action-safe margins for TV overscan (5% of each axis, per Android TV guidance).
  static EdgeInsets tvSafeInsets(BuildContext context) {
    if (!_isTv) return EdgeInsets.zero;
    final size = MediaQuery.sizeOf(context);
    return EdgeInsets.symmetric(
      horizontal: size.width * 0.05,
      vertical: size.height * 0.05,
    );
  }
}
