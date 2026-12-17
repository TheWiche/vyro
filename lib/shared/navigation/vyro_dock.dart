import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';
import '../../core/theme/vyro_typography.dart';
import '../../features/music_player/presentation/bloc/music_player_cubit.dart';
import '../../features/music_player/presentation/bloc/music_player_state.dart';
import '../widgets/vyro_art.dart';
import '../widgets/vyro_pulse.dart';
import '../widgets/vyro_track_waveform.dart';

class VyroDockDestination {
  final String label;
  final IconData icon;
  const VyroDockDestination(this.label, this.icon);
}

const kVyroDockDestinations = <VyroDockDestination>[
  VyroDockDestination('Descubrir', Icons.explore_outlined),
  VyroDockDestination('Colección', Icons.album_outlined),
  VyroDockDestination('Descargas', Icons.download_done_rounded),
];

/// One floating surface: now-playing strip (when there is a track) + tabs.
/// Download progress shows as a thread of light along the top edge.
class VyroDock extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onOpenPlayer;

  /// 0..1 aggregate progress of active downloads, null when none.
  final double? downloadProgress;
  final VoidCallback onOpenCapture;

  const VyroDock({
    super.key,
    required this.currentIndex,
    required this.onSelected,
    required this.onOpenPlayer,
    required this.onOpenCapture,
    this.downloadProgress,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 10 + bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: tokens.isDark
              ? Color.lerp(tokens.surface, tokens.elevated, 0.35)
              : tokens.surface,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: tokens.isDark ? 0.45 : 0.12,
              ),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DownloadThread(progress: downloadProgress, onTap: onOpenCapture),
            BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
              buildWhen: (a, b) =>
                  a.currentTrack?.path != b.currentTrack?.path ||
                  a.isPlaying != b.isPlaying ||
                  a.isBuffering != b.isBuffering ||
                  (a.progress * 200).round() != (b.progress * 200).round(),
              builder: (context, s) {
                final track = s.currentTrack;
                return AnimatedSize(
                  duration: VyroMotion.base,
                  curve: VyroMotion.settle,
                  alignment: Alignment.topCenter,
                  child: track == null
                      ? const SizedBox(width: double.infinity)
                      : _NowStrip(state: s, onOpen: onOpenPlayer),
                );
              },
            ),
            _TabRow(index: currentIndex, onSelected: onSelected),
          ],
        ),
      ),
    );
  }
}

class _DownloadThread extends StatelessWidget {
  final double? progress;
  final VoidCallback onTap;
  const _DownloadThread({required this.progress, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final active = progress != null;
    return AnimatedSize(
      duration: VyroMotion.base,
      curve: VyroMotion.settle,
      child: active
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: SizedBox(
                height: 14,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: LayoutBuilder(
                    builder: (_, c) => Stack(
                      children: [
                        Container(
                          height: 3,
                          width: c.maxWidth,
                          color: tokens.primary.withValues(alpha: 0.14),
                        ),
                        AnimatedContainer(
                          duration: VyroMotion.slow,
                          curve: VyroMotion.settle,
                          height: 3,
                          width: c.maxWidth * (progress!.clamp(0.04, 1.0)),
                          decoration: BoxDecoration(
                            color: tokens.primary,
                            borderRadius: const BorderRadius.only(
                              topRight: Radius.circular(3),
                              bottomRight: Radius.circular(3),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: tokens.primary.withValues(alpha: 0.6),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

class _NowStrip extends StatelessWidget {
  final MusicPlayerState state;
  final VoidCallback onOpen;
  const _NowStrip({required this.state, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final track = state.currentTrack!;
    final cubit = context.read<MusicPlayerCubit>();

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onOpen,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -300) cubit.nextTrack();
        if (v > 300) cubit.previousTrack();
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 2),
        child: Column(
          children: [
            Row(
              children: [
                VyroArt(
                  artworkPath: track.artworkPath,
                  thumbnailUrl: track.thumbnailUrl,
                  size: 46,
                  radius: 16,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.label.copyWith(
                          fontSize: 14,
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.isBuffering ? 'Cargando…' : track.displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.bodySmall.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _PlayMorph(
                  playing: state.isPlaying,
                  onTap: cubit.togglePlayPause,
                ),
              ],
            ),
            const SizedBox(height: 8),
            VyroTrackWaveform(
              track: track,
              progress: state.progress,
              height: 16,
              barWidth: 2,
              gap: 2.5,
              loading: state.isBuffering,
            ),
          ],
        ),
      ),
    );
  }
}

/// Circle when paused, squircle when playing.
class _PlayMorph extends StatelessWidget {
  final bool playing;
  final VoidCallback onTap;
  const _PlayMorph({required this.playing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Semantics(
      button: true,
      label: playing ? 'Pausar' : 'Reproducir',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // Hit area 48dp around the 46dp visual.
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: AnimatedContainer(
              duration: VyroMotion.base,
              curve: VyroMotion.snap,
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: tokens.primary,
                borderRadius: BorderRadius.circular(playing ? 16 : 23),
              ),
              child: AnimatedSwitcher(
                duration: VyroMotion.fast,
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  key: ValueKey(playing),
                  color: tokens.onPrimary,
                  size: 28,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabRow extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelected;
  const _TabRow({required this.index, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
      child: Row(
        children: [
          for (var i = 0; i < kVyroDockDestinations.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == index,
                label: kVyroDockDestinations[i].label,
                child: InkResponse(
                  onTap: () => onSelected(i),
                  radius: 36,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 22,
                          child: i == index
                              ? BlocSelector<
                                  MusicPlayerCubit,
                                  MusicPlayerState,
                                  bool
                                >(
                                  selector: (s) => s.isPlaying,
                                  builder: (_, playing) =>
                                      VyroPulseGlyph(active: playing, size: 20),
                                )
                              : Icon(
                                  kVyroDockDestinations[i].icon,
                                  size: 22,
                                  color: tokens.textSecondary,
                                ),
                        ),
                        const SizedBox(height: 3),
                        AnimatedDefaultTextStyle(
                          duration: VyroMotion.fast,
                          style: VyroTypography.bodySmall.copyWith(
                            fontSize: 11,
                            fontWeight: i == index
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: i == index
                                ? tokens.primary
                                : tokens.textSecondary,
                          ),
                          child: Text(kVyroDockDestinations[i].label),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
