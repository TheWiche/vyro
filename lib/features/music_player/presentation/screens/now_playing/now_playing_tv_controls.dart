import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../shared/widgets/vyro_autoplay_toggle.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../data/models/vyro_audio_track.dart';
import '../../bloc/music_player_cubit.dart';
import '../../bloc/music_player_state.dart';
import '../../widgets/vyro_playlist_picker_sheet.dart';
import 'now_playing_controls.dart';
import 'now_playing_sheets.dart';

/// How far the TV "-10 s" / "+10 s" buttons move the playhead per press.
const int kNowPlayingTvSkipSeconds = 10;

/// While a skip button is held, the step grows 10 -> 20 -> 30 s.
const int kNowPlayingTvSkipMaxSeconds = 30;

/// Minimum time between two held-key steps.
const Duration kNowPlayingTvSkipRepeat = Duration(milliseconds: 400);

/// Read-only progress line for TV: a thin bar with elapsed / total. Not
/// focusable and not scrubbable (the skip buttons move the playhead). Only
/// rebuilds when the second changes and repaints in isolation.
class NowPlayingTvProgress extends StatelessWidget {
  final VyroThemeTokens tokens;

  const NowPlayingTvProgress({super.key, required this.tokens});

  @override
  Widget build(BuildContext context) {
    final timeStyle = VyroTypography.label.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: tokens.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (p, c) =>
          p.position.inSeconds != c.position.inSeconds ||
          p.duration != c.duration ||
          p.currentTrack?.path != c.currentTrack?.path,
      builder: (context, state) {
        final totalMs = math.max(
          state.duration.inMilliseconds,
          state.currentTrack?.durationMs ?? 0,
        );
        final posMs = state.position.inMilliseconds.clamp(
          0,
          totalMs > 0 ? totalMs : 0,
        );
        final fraction = totalMs > 0 ? (posMs / totalMs).clamp(0.0, 1.0) : 0.0;
        final elapsed = Formatters.formatDuration(
          Duration(milliseconds: posMs),
        );
        final total = totalMs > 0
            ? Formatters.formatDuration(Duration(milliseconds: totalMs))
            : '--:--';
        return RepaintBoundary(
          child: Semantics(
            container: true,
            label: 'Progreso',
            value: '$elapsed de $total',
            child: ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: 6,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(
                            color: tokens.textSecondary.withValues(alpha: 0.25),
                          ),
                          FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: fraction,
                            child: ColoredBox(color: tokens.primary),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(elapsed, style: timeStyle),
                      Text(total, style: timeStyle),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Moves the playhead by [seconds] (negative = back), clamped to the track.
void nowPlayingSeekBy(MusicPlayerCubit cubit, int seconds) {
  final s = cubit.state;
  final totalMs = math.max(
    s.duration.inMilliseconds,
    s.currentTrack?.durationMs ?? 0,
  );
  final raw = s.position.inMilliseconds + seconds * 1000;
  final target = totalMs > 0 ? raw.clamp(0, totalMs) : math.max(0, raw);
  cubit.seekTo(Duration(milliseconds: target));
}

bool _isSelectKey(LogicalKeyboardKey k) =>
    k == LogicalKeyboardKey.select ||
    k == LogicalKeyboardKey.enter ||
    k == LogicalKeyboardKey.numpadEnter ||
    k == LogicalKeyboardKey.gameButtonA;

/// TV "-10 s" / "+10 s" button (48 dp). One step per press; while the OK key
/// stays held it repeats every [kNowPlayingTvSkipRepeat], accelerating up to
/// [kNowPlayingTvSkipMaxSeconds].
class NowPlayingTvSkipButton extends StatefulWidget {
  final VyroThemeTokens tokens;
  final bool forward;

  const NowPlayingTvSkipButton({
    super.key,
    required this.tokens,
    required this.forward,
  });

  @override
  State<NowPlayingTvSkipButton> createState() => _NowPlayingTvSkipButtonState();
}

class _NowPlayingTvSkipButtonState extends State<NowPlayingTvSkipButton> {
  bool _focused = false;
  int _repeatSteps = 0;
  DateTime _lastStep = DateTime.fromMillisecondsSinceEpoch(0);

  void _step(int seconds) {
    _lastStep = DateTime.now();
    nowPlayingSeekBy(
      context.read<MusicPlayerCubit>(),
      widget.forward ? seconds : -seconds,
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_isSelectKey(event.logicalKey)) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      _repeatSteps = 0;
      _step(kNowPlayingTvSkipSeconds);
    } else if (event is KeyRepeatEvent) {
      if (DateTime.now().difference(_lastStep) >= kNowPlayingTvSkipRepeat) {
        _repeatSteps++;
        final seconds = _repeatSteps < 2
            ? kNowPlayingTvSkipSeconds
            : _repeatSteps < 4
            ? 2 * kNowPlayingTvSkipSeconds
            : kNowPlayingTvSkipMaxSeconds;
        _step(seconds);
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final label = widget.forward
        ? 'Adelantar 10 segundos'
        : 'Retroceder 10 segundos';
    return Semantics(
      button: true,
      label: label,
      onTap: () => _step(kNowPlayingTvSkipSeconds),
      child: ExcludeSemantics(
        child: Focus(
          onFocusChange: (v) => setState(() => _focused = v),
          onKeyEvent: _onKey,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _step(kNowPlayingTvSkipSeconds),
            child: Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _focused
                    ? tokens.primary.withValues(alpha: 0.16)
                    : Colors.transparent,
                border: Border.all(
                  color: _focused ? tokens.primary : Colors.transparent,
                  width: 3,
                ),
              ),
              child: Icon(
                widget.forward
                    ? Icons.forward_10_rounded
                    : Icons.replay_10_rounded,
                size: 28,
                color: tokens.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Primary TV transport: previous, -10 s, play/pause, +10 s, next, more.
class NowPlayingTvControls extends StatelessWidget {
  final VyroThemeTokens tokens;
  final MusicPlayerState state;
  final FocusNode playNode;
  final bool moreOpen;
  final VoidCallback onToggleMore;

  const NowPlayingTvControls({
    super.key,
    required this.tokens,
    required this.state,
    required this.playNode,
    required this.moreOpen,
    required this.onToggleMore,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicPlayerCubit>();
    const gap = SizedBox(width: 8);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          VyroQuietIcon(
            tokens: tokens,
            icon: Icons.skip_previous_rounded,
            active: false,
            plain: true,
            size: 28,
            tooltip: 'Anterior',
            onTap: cubit.previousTrack,
          ),
          gap,
          NowPlayingTvSkipButton(tokens: tokens, forward: false),
          gap,
          VyroPlayMorphButton(
            tokens: tokens,
            isPlaying: state.isPlaying,
            onTap: cubit.togglePlayPause,
            size: 60,
            focusNode: playNode,
          ),
          gap,
          NowPlayingTvSkipButton(tokens: tokens, forward: true),
          gap,
          VyroQuietIcon(
            tokens: tokens,
            icon: Icons.skip_next_rounded,
            active: false,
            plain: true,
            size: 28,
            tooltip: 'Siguiente',
            onTap: cubit.nextTrack,
          ),
          const SizedBox(width: 16),
          VyroQuietIcon(
            tokens: tokens,
            icon: moreOpen ? Icons.expand_less_rounded : Icons.tune_rounded,
            active: moreOpen,
            size: 22,
            tooltip: moreOpen ? 'Ocultar opciones' : 'Más opciones',
            onTap: onToggleMore,
          ),
        ],
      ),
    );
  }
}

/// Secondary TV actions revealed by "Más opciones": shuffle, repeat, favorite,
/// equalizer, speed, sleep timer, playlist, track details and autoplay.
class NowPlayingTvTools extends StatelessWidget {
  final VyroThemeTokens tokens;
  final MusicPlayerState state;
  final VyroAudioTrack track;

  const NowPlayingTvTools({
    super.key,
    required this.tokens,
    required this.state,
    required this.track,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicPlayerCubit>();
    final isFav = state.favoritePaths.contains(track.path);
    final speedActive = (state.playbackSpeed - 1.0).abs() > 0.01;
    return SingleChildScrollView(
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          VyroQuietIcon(
            tokens: tokens,
            icon: Icons.shuffle_rounded,
            active: state.shuffleEnabled,
            tooltip: 'Aleatorio',
            onTap: cubit.toggleShuffle,
          ),
          VyroQuietIcon(
            tokens: tokens,
            icon: state.repeatMode == VyroRepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            active: state.repeatMode != VyroRepeatMode.off,
            tooltip: 'Repetir',
            onTap: cubit.cycleRepeatMode,
          ),
          VyroQuietIcon(
            tokens: tokens,
            icon: isFav
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            active: isFav,
            tooltip: isFav ? 'Quitar de favoritos' : 'Añadir a favoritos',
            onTap: () => cubit.toggleFavorite(track.path),
          ),
          VyroQuietIcon(
            tokens: tokens,
            icon: Icons.equalizer_rounded,
            active: state.equalizerEnabled,
            tooltip: 'Ecualizador',
            onTap: () => showNowPlayingEqualizerSheet(context),
          ),
          VyroQuietIcon(
            tokens: tokens,
            icon: Icons.speed_rounded,
            active: speedActive,
            tooltip: 'Velocidad ${nowPlayingSpeedLabel(state)}',
            onTap: () => showNowPlayingSpeedSheet(context, tokens, state),
          ),
          VyroQuietIcon(
            tokens: tokens,
            icon: Icons.bedtime_outlined,
            active: state.hasSleepTimerActive,
            tooltip: nowPlayingSleepLabel(state),
            onTap: () => showNowPlayingSleepTimerSheet(context, tokens, state),
          ),
          VyroQuietIcon(
            tokens: tokens,
            icon: Icons.library_add_outlined,
            active: false,
            tooltip: 'Añadir a playlist',
            onTap: () => VyroPlaylistPickerSheet.show(context, track),
          ),
          VyroQuietIcon(
            tokens: tokens,
            icon: Icons.info_outline_rounded,
            active: false,
            tooltip: 'Detalles de la canción',
            onTap: () => showNowPlayingTrackInfo(context, tokens, track),
          ),
          const VyroAutoplayToggle(compact: true),
        ],
      ),
    );
  }
}
