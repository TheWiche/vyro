import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/services/native_platform_service.dart';
import '../../features/music_player/presentation/bloc/music_player_cubit.dart';
import '../../features/music_player/presentation/bloc/music_player_state.dart';

/// Keeps the TV screen awake while a track is playing.
///
/// Android TV puts the box into standby / screensaver after a while without
/// remote input, even when music is playing. Holding `FLAG_KEEP_SCREEN_ON`
/// only while playback is active avoids the "TV turned itself off" problem and
/// lets the system sleep normally when paused or stopped.
class VyroTvKeepAwake extends StatefulWidget {
  final Widget child;

  const VyroTvKeepAwake({super.key, required this.child});

  @override
  State<VyroTvKeepAwake> createState() => _VyroTvKeepAwakeState();
}

class _VyroTvKeepAwakeState extends State<VyroTvKeepAwake> {
  bool _applied = false;

  void _apply(bool keepOn) {
    if (_applied == keepOn) return;
    _applied = keepOn;
    NativePlatformService.instance.setKeepScreenOn(keepOn);
  }

  @override
  void initState() {
    super.initState();
    final playing = context.read<MusicPlayerCubit>().state.isPlaying;
    if (playing) _apply(true);
  }

  @override
  void dispose() {
    if (_applied) NativePlatformService.instance.setKeepScreenOn(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<MusicPlayerCubit, MusicPlayerState>(
      listenWhen: (a, b) => a.isPlaying != b.isPlaying,
      listener: (_, state) => _apply(state.isPlaying),
      child: widget.child,
    );
  }
}
