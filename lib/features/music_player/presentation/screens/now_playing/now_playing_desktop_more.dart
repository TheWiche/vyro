import 'package:flutter/material.dart';

import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../data/models/vyro_audio_track.dart';
import '../../bloc/music_player_state.dart';
import '../../widgets/vyro_playlist_picker_sheet.dart';
import 'now_playing_sheets.dart';

/// Desktop "…" menu: everything that is not play/seek/queue lives here, so the
/// big player stays as calm as the TV one.
class NowPlayingDesktopMore extends StatelessWidget {
  final VyroAudioTrack track;
  final MusicPlayerState state;
  final VyroThemeTokens tokens;

  const NowPlayingDesktopMore({
    super.key,
    required this.track,
    required this.state,
    required this.tokens,
  });

  bool get _canSaveOffline => track.isStreamTrack && track.shareableUrl != null;

  PopupMenuItem<_MoreAction> _item(
    _MoreAction action,
    IconData icon,
    String label, {
    bool active = false,
    String? trailing,
  }) {
    final color = active ? tokens.primary : tokens.textPrimary;
    return PopupMenuItem<_MoreAction>(
      value: action,
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(
            icon,
            size: 20,
            color: active ? tokens.primary : tokens.textSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: VyroTypography.label.copyWith(color: color),
            ),
          ),
          if (trailing != null)
            Text(
              trailing,
              style: VyroTypography.label.copyWith(
                fontSize: 12,
                color: tokens.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  void _run(BuildContext context, _MoreAction action) {
    switch (action) {
      case _MoreAction.equalizer:
        showNowPlayingEqualizerSheet(context);
      case _MoreAction.speed:
        showNowPlayingSpeedSheet(context, tokens, state);
      case _MoreAction.sleep:
        showNowPlayingSleepTimerSheet(context, tokens, state);
      case _MoreAction.playlist:
        VyroPlaylistPickerSheet.show(context, track);
      case _MoreAction.share:
        shareNowPlayingTrack(track);
      case _MoreAction.download:
        downloadNowPlayingTrack(context, track, tokens);
      case _MoreAction.details:
        showNowPlayingTrackInfo(context, tokens, track);
    }
  }

  @override
  Widget build(BuildContext context) {
    final speedActive = (state.playbackSpeed - 1.0).abs() > 0.01;
    return PopupMenuButton<_MoreAction>(
      tooltip: 'Más opciones',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      elevation: 12,
      color: tokens.elevated,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.black.withValues(alpha: 0.5),
      constraints: const BoxConstraints(minWidth: 250),
      menuPadding: const EdgeInsets.all(8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: tokens.border),
      ),
      onSelected: (a) => _run(context, a),
      itemBuilder: (_) => [
        _item(
          _MoreAction.equalizer,
          Icons.equalizer_rounded,
          'Ecualizador',
          active: state.equalizerEnabled,
        ),
        _item(
          _MoreAction.speed,
          Icons.speed_rounded,
          'Velocidad',
          active: speedActive,
          trailing: nowPlayingSpeedLabel(state),
        ),
        _item(
          _MoreAction.sleep,
          Icons.bedtime_outlined,
          'Temporizador',
          active: state.hasSleepTimerActive,
          trailing: state.hasSleepTimerActive
              ? nowPlayingSleepLabel(state)
              : null,
        ),
        _item(
          _MoreAction.playlist,
          Icons.library_add_outlined,
          'Guardar en playlist',
        ),
        _item(_MoreAction.share, Icons.share_outlined, 'Compartir'),
        if (_canSaveOffline)
          _item(
            _MoreAction.download,
            Icons.download_rounded,
            'Guardar en el dispositivo',
          ),
        _item(_MoreAction.details, Icons.info_outline_rounded, 'Detalles'),
      ],
      child: Container(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tokens.elevated.withValues(alpha: 0.6),
        ),
        child: Icon(
          Icons.more_horiz_rounded,
          size: 22,
          color: tokens.textPrimary,
        ),
      ),
    );
  }
}

enum _MoreAction { equalizer, speed, sleep, playlist, share, download, details }
