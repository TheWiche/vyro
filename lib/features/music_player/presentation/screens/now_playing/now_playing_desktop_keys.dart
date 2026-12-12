import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/platform/vyro_device.dart';
import '../../bloc/music_player_cubit.dart';
import 'now_playing_queue_lift.dart';

/// Keyboard shortcuts for the desktop room. Uses a hardware key handler so it
/// works regardless of which control has focus, and only while this route is
/// the topmost one (sheets and dialogs keep their own keys).
class NowPlayingDesktopKeys extends StatefulWidget {
  final Widget child;
  final VoidCallback onClose;

  const NowPlayingDesktopKeys({
    super.key,
    required this.child,
    required this.onClose,
  });

  @override
  State<NowPlayingDesktopKeys> createState() => _NowPlayingDesktopKeysState();
}

class _NowPlayingDesktopKeysState extends State<NowPlayingDesktopKeys> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || event is KeyUpEvent) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) {
      return false;
    }
    final key = event.logicalKey;
    final isDown = event is KeyDownEvent;
    final cubit = context.read<MusicPlayerCubit>();

    if (key == LogicalKeyboardKey.escape && isDown) {
      // While a queue row is lifted (TV), Escape/Back cancels the move
      // instead of closing the player.
      if (VyroQueueLiftController.anyLifted) return false;
      widget.onClose();
      return true;
    }
    // On TV the D-pad drives focus navigation; arrows / Select must reach the
    // focused control (the scrubber seeks on its own), so no global shortcuts.
    if (VyroDevice.isTv) return false;
    if (key == LogicalKeyboardKey.space && isDown) {
      cubit.togglePlayPause();
      return true;
    }
    if (key == LogicalKeyboardKey.keyN && isDown) {
      cubit.nextTrack();
      return true;
    }
    if (key == LogicalKeyboardKey.keyP && isDown) {
      cubit.previousTrack();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final s = cubit.state;
      final totalMs = math.max(
        s.duration.inMilliseconds,
        s.currentTrack?.durationMs ?? 0,
      );
      if (totalMs <= 0) return true;
      final delta = key == LogicalKeyboardKey.arrowLeft ? -5000 : 5000;
      final target = (s.position.inMilliseconds + delta).clamp(0, totalMs);
      cubit.seekTo(Duration(milliseconds: target));
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
