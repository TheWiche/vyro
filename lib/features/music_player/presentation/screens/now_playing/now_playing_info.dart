import 'package:flutter/material.dart';

import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../shared/widgets/vyro_pulse.dart';
import '../../../data/models/vyro_audio_track.dart';
import '../../bloc/music_player_state.dart';
import 'now_playing_styles.dart';

Widget _infoRow(String label, String value, VyroThemeTokens tokens) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: VyroTypography.bodySmall.copyWith(color: tokens.textSecondary),
        ),
        Text(
          value,
          style: VyroTypography.bodyLarge.copyWith(color: tokens.textPrimary),
        ),
      ],
    ),
  );
}

List<Widget> nowPlayingTrackInfoRows(
  VyroAudioTrack track,
  VyroThemeTokens tokens,
) {
  return [
    _infoRow('Título', track.title, tokens),
    _infoRow('Artista', track.displayArtist, tokens),
    if (track.album != null && track.album!.isNotEmpty)
      _infoRow('Álbum', track.album!, tokens),
    _infoRow(
      'Origen',
      track.isStreamTrack
          ? (track.isCachedOffline
                ? 'YouTube Music, en caché offline'
                : 'YouTube Music en streaming')
          : 'Archivo guardado en el dispositivo',
      tokens,
    ),
    if (track.durationMs > 0)
      _infoRow('Duración', Formatters.formatDuration(track.duration), tokens),
  ];
}

String nowPlayingStatusLabel(VyroAudioTrack track, MusicPlayerState state) {
  if (state.isBuffering) return 'Cargando audio...';
  if (track.isStreamTrack) {
    return track.isCachedOffline ? 'En caché offline' : 'YouTube Music';
  }
  return 'Guardada en el dispositivo';
}

/// Desktop header: close button + live status.
class NowPlayingDesktopTopRow extends StatelessWidget {
  final VyroAudioTrack track;
  final MusicPlayerState state;
  final VyroThemeTokens tokens;

  const NowPlayingDesktopTopRow({
    super.key,
    required this.track,
    required this.state,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          tooltip: 'Cerrar (Esc)',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          style:
              nowPlayingTvIconStyle(tokens) ??
              IconButton.styleFrom(
                backgroundColor: tokens.elevated.withValues(alpha: 0.6),
              ),
          icon: Icon(Icons.close_rounded, color: tokens.textPrimary, size: 22),
        ),
        const SizedBox(width: 14),
        VyroPulseGlyph(
          active: state.isPlaying && !state.isBuffering,
          size: 14,
          color: tokens.primary,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            nowPlayingStatusLabel(track, state),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: VyroTypography.label.copyWith(
              fontSize: 13,
              color: tokens.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class NowPlayingInfoPanel extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;

  const NowPlayingInfoPanel({
    super.key,
    required this.track,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: nowPlayingTrackInfoRows(track, tokens),
      ),
    );
  }
}

class NowPlayingTopBar extends StatelessWidget {
  final VyroAudioTrack track;
  final MusicPlayerState state;
  final VyroThemeTokens tokens;

  const NowPlayingTopBar({
    super.key,
    required this.track,
    required this.state,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final label = nowPlayingStatusLabel(track, state);

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            tooltip: 'Cerrar',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              color: tokens.textPrimary,
              size: 32,
            ),
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                VyroPulseGlyph(
                  active: state.isPlaying && !state.isBuffering,
                  size: 14,
                  color: tokens.primary,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      fontSize: 13,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

class NowPlayingEmpty extends StatelessWidget {
  final VyroThemeTokens tokens;
  const NowPlayingEmpty({super.key, required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_note_rounded,
              size: 48,
              color: tokens.textSecondary,
            ),
            const SizedBox(height: 14),
            Text(
              'Nada reproduciéndose',
              style: VyroTypography.headingMedium.copyWith(
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Volver', style: TextStyle(color: tokens.primary)),
            ),
          ],
        ),
      ),
    );
  }
}
