import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';
import '../../core/theme/vyro_typography.dart';
import '../../features/music_player/presentation/bloc/music_player_cubit.dart';
import '../../features/music_player/presentation/bloc/music_player_state.dart';
import '../../features/music_player/presentation/screens/now_playing/now_playing_tv_controls.dart';
import '../widgets/vyro_art.dart';
import '../widgets/vyro_focusable.dart';
import '../widgets/vyro_logo.dart';
import '../widgets/vyro_pulse.dart';
import '../widgets/vyro_track_waveform.dart';
import 'vyro_dock.dart';

/// App-wide media-key handling (remote / keyboard media keys) wired to the
/// [MusicPlayerCubit]. Used on TV and desktop.
///
/// When [autofocus] is true an invisible root focus node is added so the keys
/// still work when nothing else holds focus.
class VyroMediaKeys extends StatelessWidget {
  final Widget child;
  final bool autofocus;

  const VyroMediaKeys({super.key, required this.child, this.autofocus = false});

  @override
  Widget build(BuildContext context) {
    MusicPlayerCubit cubit() => context.read<MusicPlayerCubit>();

    void playPause() => cubit().togglePlayPause();
    void play() {
      if (!cubit().state.isPlaying) cubit().togglePlayPause();
    }

    void pause() {
      if (cubit().state.isPlaying) cubit().togglePlayPause();
    }

    void seekBy(Duration delta) {
      final s = cubit().state;
      var target = s.position + delta;
      if (target < Duration.zero) target = Duration.zero;
      if (s.duration > Duration.zero && target > s.duration) {
        target = s.duration;
      }
      cubit().seekTo(target);
    }

    final Widget shortcuts = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): playPause,
        const SingleActivator(LogicalKeyboardKey.mediaPlay): play,
        const SingleActivator(LogicalKeyboardKey.mediaPause): pause,
        const SingleActivator(LogicalKeyboardKey.mediaStop): () =>
            cubit().stop(),
        const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () =>
            cubit().nextTrack(),
        const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () =>
            cubit().previousTrack(),
        const SingleActivator(LogicalKeyboardKey.mediaFastForward): () =>
            seekBy(const Duration(seconds: 10)),
        const SingleActivator(LogicalKeyboardKey.mediaRewind): () =>
            seekBy(const Duration(seconds: -10)),
      },
      child: autofocus
          ? Focus(autofocus: true, skipTraversal: true, child: child)
          : child,
    );
    return shortcuts;
  }
}

/// Rail icons per destination (same order as [kVyroDockDestinations]). TV has
/// no downloads, so "Guardadas" shows a music-library glyph, not a download one.
const _kTvRailIcons = <IconData>[
  Icons.explore_outlined,
  Icons.album_outlined,
  Icons.library_music_outlined,
];

/// Left rail of the TV shell: logo, destinations and "Ajustes".
/// Saving by link is intentionally not offered on TV (typing with a remote
/// is impractical); the TV is a music player.
/// Labels are always visible; every row is a D-pad focus target.
class VyroTvRail extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onOpenSettings;

  /// Optional focus nodes: one per destination, then one for "Ajustes". Lets
  /// the shell hand focus to the current destination's item.
  final List<FocusNode>? focusNodes;

  const VyroTvRail({
    super.key,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.onOpenSettings,
    this.focusNodes,
  });

  static const double width = 220;

  FocusNode? _nodeAt(int i) {
    final nodes = focusNodes;
    return nodes != null && i < nodes.length ? nodes[i] : null;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final count = kVyroDockDestinations.length;
    final selectedIndex = currentIndex.clamp(0, count - 1);

    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.isDark
            ? Color.lerp(tokens.background, tokens.surface, 0.6)
            : tokens.surface,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 8, 8, 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: VyroLogo(size: 28, showWordmark: true),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (var i = 0; i < count; i++)
                    _RailItem(
                      focusNode: _nodeAt(i),
                      tokens: tokens,
                      // TV has no downloads, only the songs kept from listening.
                      label: i == 2
                          ? 'Guardadas'
                          : kVyroDockDestinations[i].label,
                      selected: i == selectedIndex,
                      leading: i == selectedIndex
                          ? BlocSelector<
                              MusicPlayerCubit,
                              MusicPlayerState,
                              bool
                            >(
                              selector: (s) => s.isPlaying,
                              builder: (_, playing) => Center(
                                child: VyroPulseGlyph(
                                  active: playing,
                                  size: 22,
                                ),
                              ),
                            )
                          : Icon(
                              i < _kTvRailIcons.length
                                  ? _kTvRailIcons[i]
                                  : kVyroDockDestinations[i].icon,
                              size: 26,
                              color: tokens.textSecondary,
                            ),
                      onTap: () => onDestinationSelected(i),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          _RailItem(
            focusNode: _nodeAt(count),
            tokens: tokens,
            label: 'Ajustes',
            selected: false,
            leading: Icon(
              Icons.settings_outlined,
              size: 26,
              color: tokens.textSecondary,
            ),
            onTap: onOpenSettings,
          ),
        ],
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  final VyroThemeTokens tokens;
  final Widget leading;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  const _RailItem({
    this.focusNode,
    required this.tokens,
    required this.leading,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final duration = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: VyroFocusable(
        focusNode: focusNode,
        onTap: onTap,
        borderRadius: 18,
        focusScale: 1.04,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: duration,
          curve: VyroMotion.settle,
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: selected
                ? tokens.primary.withValues(alpha: 0.10)
                : Colors.transparent,
          ),
          child: Row(
            children: [
              SizedBox(width: 28, height: 28, child: leading),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.label.copyWith(
                    fontSize: 17,
                    color: selected ? tokens.primary : tokens.textPrimary,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _fmt(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final m = total ~/ 60;
  final s = total % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Bottom now-playing bar for TV. Focus targets: artwork opens the full
/// player, prev / -10 s / play / +10 s / next (the -10 s and +10 s buttons
/// only when the bar is wide enough) and the queue. The waveform is a
/// read-only progress display: the TV never scrubs, it skips.
class VyroTvNowBar extends StatelessWidget {
  final VoidCallback onOpenFullPlayer;
  final VoidCallback onOpenQueue;

  const VyroTvNowBar({
    super.key,
    required this.onOpenFullPlayer,
    required this.onOpenQueue,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (prev, curr) =>
          prev.currentTrack?.path != curr.currentTrack?.path ||
          prev.isPlaying != curr.isPlaying ||
          prev.isBuffering != curr.isBuffering ||
          prev.duration != curr.duration ||
          prev.queue.length != curr.queue.length ||
          prev.position.inSeconds != curr.position.inSeconds ||
          (prev.progress * 400).round() != (curr.progress * 400).round(),
      builder: (context, state) {
        final track = state.currentTrack;
        if (track == null) return const SizedBox.shrink();

        final cubit = context.read<MusicPlayerCubit>();
        final totalMs = state.duration.inMilliseconds > track.durationMs
            ? state.duration.inMilliseconds
            : track.durationMs;
        final total = Duration(milliseconds: totalMs < 0 ? 0 : totalMs);
        var remaining = total - state.position;
        if (remaining.isNegative) remaining = Duration.zero;
        final timeStyle = VyroTypography.metricSmall.copyWith(
          fontSize: 12,
          color: tokens.textSecondary,
        );

        return LayoutBuilder(
          builder: (context, bar) {
            final showSkips = bar.maxWidth >= 860;
            return Container(
              height: 108,
              margin: const EdgeInsets.only(top: 16),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.isDark
                    ? Color.lerp(tokens.surface, tokens.elevated, 0.35)
                    : tokens.surface,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Row(
                children: [
                  // Artwork + title (opens the full player).
                  Expanded(
                    flex: 4,
                    child: VyroFocusable(
                      onTap: onOpenFullPlayer,
                      borderRadius: 18,
                      focusScale: 1.02,
                      semanticLabel: 'Abrir reproductor',
                      child: Row(
                        children: [
                          VyroArt(
                            artworkPath: track.artworkPath,
                            thumbnailUrl: track.thumbnailUrl,
                            size: 68,
                            radius: 16,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: VyroTypography.label.copyWith(
                                    fontSize: 17,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  state.isBuffering
                                      ? '${track.displayArtist} · Cargando...'
                                      : track.displayArtist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: VyroTypography.bodySmall.copyWith(
                                    fontSize: 14,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Transport.
                  _TransportButton(
                    icon: Icons.skip_previous_rounded,
                    label: 'Anterior',
                    tokens: tokens,
                    onTap: cubit.previousTrack,
                  ),
                  if (showSkips) ...[
                    const SizedBox(width: 6),
                    NowPlayingTvSkipButton(tokens: tokens, forward: false),
                  ],
                  const SizedBox(width: 6),
                  _PlayButton(
                    playing: state.isPlaying,
                    tokens: tokens,
                    onTap: cubit.togglePlayPause,
                  ),
                  if (showSkips) ...[
                    const SizedBox(width: 6),
                    NowPlayingTvSkipButton(tokens: tokens, forward: true),
                  ],
                  const SizedBox(width: 6),
                  _TransportButton(
                    icon: Icons.skip_next_rounded,
                    label: 'Siguiente',
                    tokens: tokens,
                    onTap: cubit.nextTrack,
                  ),
                  const SizedBox(width: 12),
                  // Read-only progress (the remote skips +/-10 s, it never scrubs).
                  Expanded(
                    flex: 5,
                    child: Semantics(
                      label: 'Progreso',
                      value: '${_fmt(state.position)} de ${_fmt(total)}',
                      child: ExcludeSemantics(
                        child: RepaintBoundary(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                VyroTrackWaveform(
                                  track: track,
                                  progress: state.progress,
                                  height: 30,
                                  barWidth: 3,
                                  gap: 3,
                                  loading: state.isBuffering,
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      _fmt(state.position),
                                      style: timeStyle,
                                    ),
                                    Text(
                                      totalMs > 0
                                          ? '-${_fmt(remaining)}'
                                          : '--:--',
                                      style: timeStyle,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Queue.
                  VyroFocusable(
                    onTap: onOpenQueue,
                    borderRadius: 18,
                    semanticLabel: 'Cola',
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 56,
                        minHeight: 56,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.queue_music_rounded,
                            size: 26,
                            color: tokens.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${state.queue.length}',
                            style: VyroTypography.metricSmall.copyWith(
                              fontSize: 14,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _TransportButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _TransportButton({
    required this.icon,
    required this.label,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return VyroFocusable(
      onTap: onTap,
      borderRadius: 28,
      focusScale: 1.08,
      semanticLabel: label,
      child: SizedBox(
        width: 56,
        height: 56,
        child: Icon(icon, size: 34, color: tokens.textPrimary),
      ),
    );
  }
}

/// Circle when paused, squircle when playing.
class _PlayButton extends StatelessWidget {
  final bool playing;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _PlayButton({
    required this.playing,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = playing ? 20.0 : 30.0;
    return VyroFocusable(
      onTap: onTap,
      borderRadius: radius,
      focusScale: 1.08,
      semanticLabel: playing ? 'Pausar' : 'Reproducir',
      child: AnimatedContainer(
        duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.base,
        curve: VyroMotion.snap,
        width: 60,
        height: 60,
        decoration: BoxDecoration(
          color: tokens.primary,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: AnimatedSwitcher(
          duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.fast,
          child: Icon(
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            key: ValueKey(playing),
            color: tokens.onPrimary,
            size: 36,
          ),
        ),
      ),
    );
  }
}
