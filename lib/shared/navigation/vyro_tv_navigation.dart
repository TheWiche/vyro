import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';
import '../../core/theme/vyro_typography.dart';
import '../../features/music_player/presentation/bloc/music_player_cubit.dart';
import '../../features/music_player/presentation/bloc/music_player_state.dart';
import '../widgets/vyro_art.dart';
import '../widgets/vyro_focusable.dart';
import '../widgets/vyro_logo.dart';
import '../widgets/vyro_pulse.dart';
import 'vyro_dock.dart';

/// Seconds a Left/Right press moves the playhead on the TV scrubber.
const Duration kVyroTvSeekStep = Duration(seconds: 5);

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

/// Left rail of the TV shell: logo, destinations, "Guardar" and "Ajustes".
/// Labels are always visible; every row is a D-pad focus target.
class VyroTvRail extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenCapture;
  final int activeDownloadsCount;

  /// 0..1 aggregate progress of active downloads, null when none.
  final double? downloadProgress;

  const VyroTvRail({
    super.key,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.onOpenSettings,
    required this.onOpenCapture,
    required this.activeDownloadsCount,
    this.downloadProgress,
  });

  static const double width = 220;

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
                      tokens: tokens,
                      label: kVyroDockDestinations[i].label,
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
                              kVyroDockDestinations[i].icon,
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
            tokens: tokens,
            label: 'Guardar',
            selected: false,
            leading: Icon(
              Icons.add_link_rounded,
              size: 26,
              color: activeDownloadsCount > 0
                  ? tokens.primary
                  : tokens.textSecondary,
            ),
            trailing: activeDownloadsCount > 0
                ? _Badge(tokens: tokens, count: activeDownloadsCount)
                : null,
            footer: downloadProgress == null
                ? null
                : _DownloadThread(progress: downloadProgress!, tokens: tokens),
            onTap: onOpenCapture,
          ),
          _RailItem(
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
  final Widget? trailing;
  final Widget? footer;
  final VoidCallback onTap;

  const _RailItem({
    required this.tokens,
    required this.leading,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailing,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final duration = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: VyroFocusable(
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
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
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              if (footer != null) ...[const SizedBox(height: 8), footer!],
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final VyroThemeTokens tokens;
  final int count;

  const _Badge({required this.tokens, required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tokens.primary,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        '$count',
        style: VyroTypography.metricSmall.copyWith(
          fontSize: 13,
          color: tokens.onPrimary,
        ),
      ),
    );
  }
}

/// Thin mint thread showing aggregate download progress under "Guardar".
class _DownloadThread extends StatelessWidget {
  final double progress;
  final VyroThemeTokens tokens;

  const _DownloadThread({required this.progress, required this.tokens});

  @override
  Widget build(BuildContext context) {
    final fraction = progress.clamp(0.04, 1.0);
    return SizedBox(
      height: 3,
      child: LayoutBuilder(
        builder: (_, c) => Stack(
          children: [
            Container(
              height: 3,
              width: c.maxWidth,
              color: tokens.primary.withValues(alpha: 0.14),
            ),
            AnimatedContainer(
              duration: tokens.reduceAnimations
                  ? Duration.zero
                  : VyroMotion.slow,
              curve: VyroMotion.settle,
              height: 3,
              width: c.maxWidth * fraction,
              decoration: BoxDecoration(
                color: tokens.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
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

/// Bottom now-playing bar for TV. Everything is a focus target: artwork opens
/// the full player, prev/play/next, the waveform (Left/Right seek +/-5 s) and
/// the queue.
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

        KeyEventResult onScrubKey(FocusNode node, KeyEvent event) {
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          final key = event.logicalKey;
          final dir = key == LogicalKeyboardKey.arrowRight
              ? 1
              : key == LogicalKeyboardKey.arrowLeft
              ? -1
              : 0;
          if (dir == 0) return KeyEventResult.ignored;
          if (totalMs <= 0) return KeyEventResult.handled;
          final s = cubit.state;
          var target = s.position + kVyroTvSeekStep * dir;
          if (target < Duration.zero) target = Duration.zero;
          if (target > total) target = total;
          cubit.seekTo(target);
          return KeyEventResult.handled;
        }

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
              const SizedBox(width: 6),
              _PlayButton(
                playing: state.isPlaying,
                tokens: tokens,
                onTap: cubit.togglePlayPause,
              ),
              const SizedBox(width: 6),
              _TransportButton(
                icon: Icons.skip_next_rounded,
                label: 'Siguiente',
                tokens: tokens,
                onTap: cubit.nextTrack,
              ),
              const SizedBox(width: 12),
              // Waveform scrubber (keyboard seekable).
              Expanded(
                flex: 5,
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: onScrubKey,
                  child: VyroFocusable(
                    onTap: cubit.togglePlayPause,
                    borderRadius: 16,
                    focusScale: 1.0,
                    semanticLabel:
                        'Progreso. Izquierda y derecha para avanzar o retroceder',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          VyroWaveform(
                            seed: track.path,
                            progress: state.progress,
                            height: 30,
                            barWidth: 3,
                            gap: 3,
                            loading: state.isBuffering,
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(_fmt(state.position), style: timeStyle),
                              Text(
                                totalMs > 0 ? '-${_fmt(remaining)}' : '--:--',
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
