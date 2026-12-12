import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../data/models/vyro_audio_track.dart';
import '../../bloc/music_player_cubit.dart';
import '../../bloc/music_player_state.dart';
import '../../widgets/vyro_playlist_picker_sheet.dart';
import '../../widgets/vyro_timeline_bar.dart';
import 'now_playing_controls.dart';
import 'now_playing_next_up.dart';
import 'now_playing_queue_sheet.dart';
import 'now_playing_sheets.dart';

/// Phone layout details: title + favorite, scrubber, transport and the quiet
/// tools row (queue, equalizer, speed, sleep timer, playlist, share, ...).
class NowPlayingPhoneDetails extends StatelessWidget {
  final MusicPlayerState state;
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;

  const NowPlayingPhoneDetails({
    super.key,
    required this.state,
    required this.track,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicPlayerCubit>();
    final isFav = state.favoritePaths.contains(track.path);
    final speedActive = (state.playbackSpeed - 1.0).abs() > 0.01;
    final speedLabel = nowPlayingSpeedLabel(state);
    final sleepLabel = nowPlayingSleepLabel(state);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Title + favorite
        Row(
          children: [
            Expanded(
              child: NowPlayingSwap(
                id: track.path,
                tokens: tokens,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyroTypography.headingLarge.copyWith(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      track.displayArtist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyroTypography.bodyLarge.copyWith(
                        fontSize: 15,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            VyroQuietIcon(
              tokens: tokens,
              icon: isFav
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              active: isFav,
              size: 26,
              tooltip: isFav ? 'Quitar de favoritos' : 'Añadir a favoritos',
              onTap: () => cubit.toggleFavorite(track.path),
            ),
          ],
        ),
        const SizedBox(height: 18),
        VyroTimelineBar(tokens: tokens),
        const SizedBox(height: 14),

        // Transport
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
              icon: Icons.skip_previous_rounded,
              active: false,
              size: 38,
              plain: true,
              tooltip: 'Anterior',
              onTap: cubit.previousTrack,
            ),
            VyroPlayMorphButton(
              tokens: tokens,
              isPlaying: state.isPlaying,
              onTap: cubit.togglePlayPause,
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.skip_next_rounded,
              active: false,
              size: 38,
              plain: true,
              tooltip: 'Siguiente',
              onTap: cubit.nextTrack,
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
          ],
        ),
        const SizedBox(height: 22),

        // Quiet tools row
        Row(
          children: [
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.queue_music_rounded,
              active: false,
              size: 22,
              expand: true,
              tooltip: 'Cola (${state.queue.length})',
              onTap: () => showNowPlayingQueueSheet(context, tokens, state),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.equalizer_rounded,
              active: state.equalizerEnabled,
              size: 22,
              expand: true,
              tooltip: 'Ecualizador',
              onTap: () => showNowPlayingEqualizerSheet(context),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.speed_rounded,
              active: speedActive,
              size: 22,
              expand: true,
              tooltip: 'Velocidad $speedLabel',
              onTap: () => showNowPlayingSpeedSheet(context, tokens, state),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.bedtime_outlined,
              active: state.hasSleepTimerActive,
              size: 22,
              expand: true,
              tooltip: sleepLabel,
              onTap: () =>
                  showNowPlayingSleepTimerSheet(context, tokens, state),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.library_add_outlined,
              active: false,
              size: 22,
              expand: true,
              tooltip: 'Guardar en playlist',
              onTap: () => VyroPlaylistPickerSheet.show(context, track),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.share_outlined,
              active: false,
              size: 22,
              expand: true,
              tooltip: 'Compartir',
              onTap: () => shareNowPlayingTrack(track),
            ),
            if (track.isStreamTrack && track.shareableUrl != null)
              VyroQuietIcon(
                tokens: tokens,
                icon: Icons.download_rounded,
                active: false,
                size: 22,
                expand: true,
                tooltip: 'Guardar en el dispositivo',
                onTap: () => downloadNowPlayingTrack(context, track, tokens),
              )
            else
              VyroQuietIcon(
                tokens: tokens,
                icon: Icons.info_outline_rounded,
                active: false,
                size: 22,
                expand: true,
                tooltip: 'Detalles de la canción',
                onTap: () => showNowPlayingTrackInfo(context, tokens, track),
              ),
          ],
        ),
      ],
    );
  }
}
