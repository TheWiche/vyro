import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_focusable.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';
import '../../data/models/vyro_audio_track.dart';

/// Compact VYRO mini-player displayed right above bottom navigation when an audio
/// track is loaded and the user is browsing another tab.
class VyroMiniPlayer extends StatelessWidget {
  final VoidCallback onOpenFullPlayer;

  const VyroMiniPlayer({super.key, required this.onOpenFullPlayer});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final tv = VyroDevice.isTv;

    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      builder: (context, state) {
        final track = state.currentTrack;
        if (track == null) return const SizedBox.shrink();

        final artwork = _MiniArtwork(
          track: track,
          tokens: tokens,
          size: tv ? 56 : 40,
        );
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      color: tokens.textPrimary,
                      fontSize: tv ? 18 : null,
                    ),
                  ),
                ),
                if (track.isCachedOffline) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.offline_pin_rounded,
                    size: tv ? 18 : 13,
                    color: tokens.primary,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 1),
            Text(
              state.isBuffering
                  ? '${track.displayArtist} · Cargando...'
                  : track.displayArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
                fontSize: tv ? 14 : null,
              ),
            ),
          ],
        );
        final cubit = context.read<MusicPlayerCubit>();

        return GestureDetector(
          onTap: onOpenFullPlayer,
          child: Container(
            margin: EdgeInsets.fromLTRB(12, 0, 12, tv ? 12 : 8),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: VyroDimensions.radiusMedium,
              border: Border.all(color: tokens.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state.isBuffering)
                  LinearProgressIndicator(
                    minHeight: 2.5,
                    backgroundColor: tokens.progressTrack,
                    valueColor: AlwaysStoppedAnimation<Color>(tokens.primary),
                  )
                else
                  LinearProgressIndicator(
                    value: state.progress,
                    minHeight: 2.5,
                    backgroundColor: tokens.progressTrack,
                    valueColor: AlwaysStoppedAnimation<Color>(tokens.primary),
                  ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: tv ? 16 : 12,
                    vertical: tv ? 12 : 9,
                  ),
                  child: tv
                      ? Row(
                          children: [
                            Expanded(
                              child: VyroFocusable(
                                onTap: onOpenFullPlayer,
                                borderRadius: 18,
                                focusScale: 1.01,
                                semanticLabel: 'Abrir reproductor',
                                child: Row(
                                  children: [
                                    artwork,
                                    const SizedBox(width: 16),
                                    Expanded(child: info),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            _MiniTvControl(
                              icon: Icons.skip_previous_rounded,
                              label: 'Anterior',
                              color: tokens.textPrimary,
                              size: 30,
                              onTap: cubit.previousTrack,
                            ),
                            const SizedBox(width: 4),
                            _MiniTvControl(
                              icon: state.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              label: state.isPlaying ? 'Pausar' : 'Reproducir',
                              color: tokens.primary,
                              size: 36,
                              onTap: cubit.togglePlayPause,
                            ),
                            const SizedBox(width: 4),
                            _MiniTvControl(
                              icon: Icons.skip_next_rounded,
                              label: 'Siguiente',
                              color: tokens.textPrimary,
                              size: 30,
                              onTap: cubit.nextTrack,
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            artwork,
                            const SizedBox(width: 12),
                            Expanded(child: info),
                            IconButton(
                              onPressed: () => context
                                  .read<MusicPlayerCubit>()
                                  .togglePlayPause(),
                              tooltip: state.isPlaying
                                  ? 'Pausar'
                                  : 'Reproducir',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                state.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: tokens.primary,
                                size: 26,
                              ),
                            ),
                            IconButton(
                              onPressed: () =>
                                  context.read<MusicPlayerCubit>().nextTrack(),
                              tooltip: 'Siguiente',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.skip_next_rounded,
                                color: tokens.textPrimary,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MiniArtwork extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final double size;

  const _MiniArtwork({
    required this.track,
    required this.tokens,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    Widget? image;
    if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
      image = Image.file(
        File(track.artworkPath!),
        width: size,
        height: size,
        cacheWidth: 96,
        cacheHeight: 96,
        gaplessPlayback: true,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(),
      );
    } else if (track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty) {
      image = Image.network(
        track.thumbnailUrl!,
        width: size,
        height: size,
        cacheWidth: 96,
        cacheHeight: 96,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(),
      );
    }

    return ClipRRect(
      borderRadius: VyroDimensions.radiusSmall,
      child: SizedBox(width: size, height: size, child: image ?? _fallback()),
    );
  }

  Widget _fallback() {
    return Container(
      color: tokens.elevated,
      child: Icon(
        Icons.music_note_rounded,
        color: tokens.primary,
        size: size / 2,
      ),
    );
  }
}

/// D-pad focusable round control used by the mini-player on TV.
class _MiniTvControl extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final double size;
  final VoidCallback onTap;

  const _MiniTvControl({
    required this.icon,
    required this.label,
    required this.color,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return VyroFocusable(
      onTap: onTap,
      borderRadius: 28,
      focusScale: 1.1,
      semanticLabel: label,
      child: SizedBox(
        width: 56,
        height: 56,
        child: Icon(icon, size: size, color: color),
      ),
    );
  }
}
