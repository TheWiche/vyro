import 'package:flutter/material.dart';

/// Motion tokens. One language: things arrive fast and settle slowly.
class VyroMotion {
  VyroMotion._();

  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 460);

  /// Quick start, long soft landing.
  static const settle = Cubic(0.16, 1, 0.3, 1);

  /// Slight overshoot, used for state morphs (play/pause, selection).
  static const snap = Cubic(0.34, 1.4, 0.64, 1);
}
