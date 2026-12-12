import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';
import '../../core/theme/vyro_typography.dart';
import '../../features/music_player/data/models/vyro_audio_track.dart';
import '../../features/music_player/presentation/bloc/music_player_cubit.dart';
import '../../features/music_player/presentation/bloc/music_player_state.dart';
import '../widgets/vyro_art.dart';
import '../widgets/vyro_logo.dart';
import '../widgets/vyro_pulse.dart';
import '../widgets/vyro_track_waveform.dart';
import 'vyro_dock.dart';

/// Shared responsive breakpoint where VYRO transitions from mobile bottom-nav
/// layout to desktop sidebar + docked transport bar layout.
const double kVyroDesktopBreakpoint = 840.0;

class VyroDesktopSidebar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenCapture;
  final int activeDownloadsCount;

  /// 0..1 aggregate progress of active downloads, null when none.
  final double? downloadProgress;

  /// Icon-only rail (84px) instead of the full 240px sidebar.
  final bool compact;

  const VyroDesktopSidebar({
    super.key,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.onOpenSettings,
    required this.onOpenCapture,
    required this.activeDownloadsCount,
    this.downloadProgress,
    this.compact = false,
  });

  static const double _rowPitch = 52;

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final count = kVyroDockDestinations.length;
    final selectedIndex = currentIndex.clamp(0, count - 1);
    final barDuration = tokens.reduceAnimations ? Duration.zero : VyroMotion.base;

    return AnimatedContainer(
      duration: barDuration,
      curve: VyroMotion.settle,
      width: compact ? 84 : 240,
      color: tokens.isDark
          ? Color.lerp(tokens.background, tokens.surface, 0.6)
          : tokens.surface,
      child: Column(
        crossAxisAlignment:
            compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(0, 26, 0, 26)
                : const EdgeInsets.fromLTRB(24, 26, 16, 26),
            child: VyroLogo(size: 28, showWordmark: !compact),
          ),
          SizedBox(
            height: count * _rowPitch,
            child: Stack(
              children: [
                AnimatedPositioned(
                  duration: barDuration,
                  curve: VyroMotion.snap,
                  top: selectedIndex * _rowPitch + 12,
                  left: 0,
                  width: 3,
                  height: 24,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.primary,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(3),
                      ),
                    ),
                  ),
                ),
                Column(
                  children: [
                    for (var i = 0; i < count; i++)
                      SizedBox(
                        height: _rowPitch,
                        child: _SidebarRow(
                          tokens: tokens,
                          compact: compact,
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
                                      size: 20,
                                    ),
                                  ),
                                )
                              : Icon(
                                  kVyroDockDestinations[i].icon,
                                  size: 22,
                                  color: tokens.textSecondary,
                                ),
                          onTap: () => onDestinationSelected(i),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Spacer(),
          _SidebarRow(
            tokens: tokens,
            compact: compact,
            label: 'Guardar por enlace',
            selected: false,
            leading: Icon(
              Icons.add_link_rounded,
              size: 22,
              color: activeDownloadsCount > 0
                  ? tokens.primary
                  : tokens.textSecondary,
            ),
            trailing: activeDownloadsCount > 0 && !compact
                ? Text(
                    '$activeDownloadsCount',
                    style: VyroTypography.metricSmall.copyWith(
                      color: tokens.primary,
                    ),
                  )
                : null,
            onTap: onOpenCapture,
            footer: downloadProgress == null
                ? null
                : _DownloadThread(
                    progress: downloadProgress!,
                    tokens: tokens,
                  ),
          ),
          const SizedBox(height: 4),
          _SidebarRow(
            tokens: tokens,
            compact: compact,
            label: 'Ajustes',
            selected: false,
            leading: Icon(
              Icons.settings_outlined,
              size: 22,
              color: tokens.textSecondary,
            ),
            onTap: onOpenSettings,
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _SidebarRow extends StatelessWidget {
  final VyroThemeTokens tokens;
  final Widget leading;
  final String label;
  final bool selected;
  final bool compact;
  final Widget? trailing;
  final Widget? footer;
  final VoidCallback onTap;

  const _SidebarRow({
    required this.tokens,
    required this.leading,
    required this.label,
    required this.selected,
    required this.compact,
    required this.onTap,
    this.trailing,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    final duration = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;

    final Widget content = compact
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 24, height: 24, child: leading),
              if (footer != null) ...[
                const SizedBox(height: 6),
                SizedBox(width: 24, child: footer),
              ],
            ],
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(width: 24, height: 24, child: leading),
                  const SizedBox(width: 14),
                  Expanded(
                    child: AnimatedDefaultTextStyle(
                      duration: duration,
                      style: VyroTypography.label.copyWith(
                        fontSize: 14,
                        color: selected ? tokens.primary : tokens.textSecondary,
                        fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                      ),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              if (footer != null) ...[
                const SizedBox(height: 8),
                footer!,
              ],
            ],
          );

    final Widget row = Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          hoverColor: tokens.textPrimary.withValues(alpha: 0.06),
          splashColor: tokens.primary.withValues(alpha: 0.10),
          highlightColor: Colors.transparent,
          child: AnimatedContainer(
            duration: duration,
            curve: VyroMotion.settle,
            constraints: const BoxConstraints(minHeight: 48),
            padding: compact
                ? const EdgeInsets.symmetric(horizontal: 18, vertical: 12)
                : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: radius,
              color: selected
                  ? tokens.primary.withValues(alpha: 0.08)
                  : Colors.transparent,
            ),
            child: content,
          ),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 16 : 14,
        vertical: 2,
      ),
      child: compact
          ? Tooltip(
              message: label,
              waitDuration: const Duration(milliseconds: 400),
              preferBelow: false,
              child: row,
            )
          : row,
    );
  }
}

/// Thin mint thread showing aggregate download progress under the capture row.
class _DownloadThread extends StatelessWidget {
  final double progress;
  final VyroThemeTokens tokens;

  const _DownloadThread({required this.progress, required this.tokens});

  @override
  Widget build(BuildContext context) {
    final fraction = progress.clamp(0.04, 1.0);
    return SizedBox(
      height: 2,
      child: LayoutBuilder(
        builder: (_, c) => Stack(
          children: [
            Container(
              height: 2,
              width: c.maxWidth,
              color: tokens.primary.withValues(alpha: 0.14),
            ),
            AnimatedContainer(
              duration: tokens.reduceAnimations
                  ? Duration.zero
                  : VyroMotion.slow,
              curve: VyroMotion.settle,
              height: 2,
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

/// Wide desktop transport bar docked at the bottom with track info, waveform
/// scrubbing, transport toggles, queue & equalizer access.
class VyroDesktopPlayerBar extends StatelessWidget {
  final VoidCallback onOpenFullPlayer;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenEqualizer;

  const VyroDesktopPlayerBar({
    super.key,
    required this.onOpenFullPlayer,
    required this.onOpenQueue,
    required this.onOpenEqualizer,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (prev, curr) =>
          prev.currentTrack?.path != curr.currentTrack?.path ||
          prev.isPlaying != curr.isPlaying ||
          prev.isBuffering != curr.isBuffering ||
          prev.shuffleEnabled != curr.shuffleEnabled ||
          prev.repeatMode != curr.repeatMode ||
          prev.favoritePaths != curr.favoritePaths ||
          prev.equalizerEnabled != curr.equalizerEnabled ||
          prev.queue.length != curr.queue.length ||
          (prev.progress * 400).round() != (curr.progress * 400).round(),
      builder: (context, state) {
        final track = state.currentTrack;
        if (track == null) return const SizedBox.shrink();

        final cubit = context.read<MusicPlayerCubit>();
        final isFav = state.favoritePaths.contains(track.path);

        return Container(
          height: 100,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          color: tokens.isDark
              ? Color.lerp(tokens.surface, tokens.elevated, 0.35)
              : tokens.surface,
          child: Row(
            children: [
              // Track artwork + title + artist + favorite
              Expanded(
                flex: 3,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: onOpenFullPlayer,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: VyroArt(
                          artworkPath: track.artworkPath,
                          thumbnailUrl: track.thumbnailUrl,
                          size: 56,
                          radius: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: onOpenFullPlayer,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: VyroTypography.label.copyWith(
                                        fontSize: 14,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (track.isCachedOffline) ...[
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.offline_pin_rounded,
                                      size: 13,
                                      color: tokens.primary,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                state.isBuffering
                                    ? '${track.displayArtist} · Cargando...'
                                    : track.displayArtist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: VyroTypography.bodySmall.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => cubit.toggleFavorite(track.path),
                      tooltip:
                          isFav ? 'Quitar de favoritos' : 'Añadir a favoritos',
                      icon: Icon(
                        isFav
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: isFav ? tokens.primary : tokens.textSecondary,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),

              // Center transport buttons + waveform scrubber
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            onPressed: cubit.toggleShuffle,
                            tooltip: 'Aleatorio',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.shuffle_rounded,
                              size: 18,
                              color: state.shuffleEnabled
                                  ? tokens.primary
                                  : tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: cubit.previousTrack,
                            tooltip: 'Anterior',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.skip_previous_rounded,
                              size: 24,
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _PlayMorph(
                            playing: state.isPlaying,
                            tokens: tokens,
                            onTap: cubit.togglePlayPause,
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: cubit.nextTrack,
                            tooltip: 'Siguiente',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.skip_next_rounded,
                              size: 24,
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: cubit.cycleRepeatMode,
                            tooltip: 'Repetir',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              state.repeatMode == VyroRepeatMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              size: 18,
                              color: state.repeatMode != VyroRepeatMode.off
                                  ? tokens.primary
                                  : tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      VyroTrackWaveform(
                        track: track,
                        progress: state.progress,
                        height: 28,
                        barWidth: 2.5,
                        gap: 3,
                        loading: state.isBuffering,
                        onChangeEnd: (fraction) {
                          final totalMs = [
                            state.duration.inMilliseconds,
                            track.durationMs,
                          ].reduce((a, b) => a > b ? a : b);
                          if (totalMs <= 0) return;
                          cubit.seekTo(
                            Duration(
                              milliseconds: (fraction * totalMs).round(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),

              // Right utilities: EQ, Queue, Expand
              Expanded(
                flex: 3,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      onPressed: onOpenEqualizer,
                      tooltip: 'Ecualizador DSP',
                      icon: Icon(
                        Icons.equalizer_rounded,
                        size: 20,
                        color: state.equalizerEnabled
                            ? tokens.primary
                            : tokens.textSecondary,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onOpenQueue,
                      icon: Icon(
                        Icons.queue_music_rounded,
                        size: 19,
                        color: tokens.textSecondary,
                      ),
                      label: Text(
                        '${state.queue.length}',
                        style: VyroTypography.metricSmall.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: onOpenFullPlayer,
                      tooltip: 'Expandir reproductor',
                      icon: Icon(
                        Icons.open_in_full_rounded,
                        size: 19,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Circle when paused, squircle when playing. Morphs with overshoot.
class _PlayMorph extends StatelessWidget {
  final bool playing;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _PlayMorph({
    required this.playing,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: playing ? 'Pausar' : 'Reproducir',
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.base,
          curve: VyroMotion.snap,
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: tokens.primary,
            borderRadius: BorderRadius.circular(playing ? 15 : 22),
          ),
          child: AnimatedSwitcher(
            duration: VyroMotion.fast,
            child: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              key: ValueKey(playing),
              color: tokens.onPrimary,
              size: 24,
            ),
          ),
        ),
      ),
    );
  }
}
