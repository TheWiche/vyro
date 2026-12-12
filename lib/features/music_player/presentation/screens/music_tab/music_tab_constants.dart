import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import '../../../../../core/platform/vyro_device.dart';

/// Height of one track row. Also used as the grid extent on wide screens.
const double kMusicRowExtent = 68;

/// Space reserved at the end of every scroll for the floating dock.
const double kMusicDockSpace = 160;

/// Content width from which the desktop composition replaces the phone one.
const double kMusicDesktopBreakpoint = 700;

/// Content width from which track lists become a table (title / artist / album).
const double kMusicTableBreakpoint = 1000;

/// Height of one row of the desktop track table.
const double kMusicTableRowExtent = 60;

/// Horizontal page padding on desktop.
const double kMusicDesktopPad = 40;

/// Bottom space at the end of a scroll: the dock only exists below 840px.
double musicDockSpace(BuildContext context) =>
    VyroDevice.isTv || MediaQuery.sizeOf(context).width >= 840
    ? 32
    : kMusicDockSpace;

/// Height of the horizontal chip rows (taller on TV for the focus ring).
double get musicChipRowHeight => VyroDevice.isTv ? 56 : 48;

/// Mouse-drag scrolling and no overscroll glow for desktop carousels.
class MusicDesktopScrollBehavior extends MaterialScrollBehavior {
  const MusicDesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
