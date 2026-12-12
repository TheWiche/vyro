import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../../core/services/settings_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../downloader/data/models/download_task.dart';
import '../../../../downloader/data/models/media_metadata.dart';
import '../../../../downloader/presentation/bloc/download_bloc.dart';
import '../../../../downloader/presentation/bloc/download_event.dart';
import '../../../data/models/vyro_audio_track.dart';
import '../../bloc/music_player_cubit.dart';
import '../../bloc/music_player_state.dart';
import '../../widgets/vyro_equalizer_sheet.dart';
import 'now_playing_controls.dart';
import 'now_playing_info.dart';
import 'now_playing_styles.dart';

String nowPlayingSpeedLabel(MusicPlayerState state) =>
    state.playbackSpeed == state.playbackSpeed.roundToDouble()
    ? '${state.playbackSpeed.toStringAsFixed(0)}.0x'
    : '${state.playbackSpeed}x';

String nowPlayingSleepLabel(MusicPlayerState state) =>
    state.sleepAfterCurrentTrack
    ? 'Temporizador: al terminar la canción'
    : (state.sleepTimerRemainingSeconds != null
          ? 'Temporizador: ${Formatters.formatDuration(Duration(seconds: state.sleepTimerRemainingSeconds!))}'
          : 'Temporizador de apagado');

void showNowPlayingEqualizerSheet(BuildContext context) {
  final cubit = context.read<MusicPlayerCubit>();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => BlocProvider<MusicPlayerCubit>.value(
      value: cubit,
      child: const VyroEqualizerSheet(),
    ),
  );
}

void downloadNowPlayingTrack(
  BuildContext context,
  VyroAudioTrack track,
  VyroThemeTokens tokens,
) {
  final url = track.shareableUrl;
  if (url == null) return;
  try {
    final downloadBloc = context.read<DownloadBloc>();
    final format = SettingsService.instance.getAudioFormat();
    downloadBloc.add(
      EnqueueDownloadEvent(
        url: url,
        mediaType: MediaType.audio,
        quality: VideoQuality.best,
        fileExtension: format.extensionName,
        metadata: MediaMetadata(
          url: url,
          title: track.title,
          author: track.displayArtist,
          thumbnailUrl: track.thumbnailUrl ?? '',
          duration: track.duration,
          platform: 'YouTube Music',
        ),
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Descargando "${track.title}" (${format.shortLabel}) en Descargas',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  } catch (_) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Servicio de descargas no disponible en esta vista'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

void shareNowPlayingTrack(VyroAudioTrack track) {
  final shareUrl = track.shareableUrl;
  if (shareUrl != null) {
    SharePlus.instance.share(
      ShareParams(text: '${track.title} · ${track.displayArtist}\n$shareUrl'),
    );
    return;
  }
  final file = File(track.path);
  if (file.existsSync()) {
    SharePlus.instance.share(
      ShareParams(files: [XFile(track.path)], text: track.title),
    );
  }
}

void showNowPlayingSpeedSheet(
  BuildContext context,
  VyroThemeTokens tokens,
  MusicPlayerState state,
) {
  const speeds = [0.75, 0.9, 1.0, 1.15, 1.25, 1.5, 2.0];
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: tokens.surface,
    shape: nowPlayingSheetShape,
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const VyroSheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
              child: Text('Velocidad', style: nowPlayingSheetTitle(tokens)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: speeds.map((s) {
                  final active = (state.playbackSpeed - s).abs() < 0.02;
                  return VyroChoicePill(
                    tokens: tokens,
                    label: '${s}x',
                    selected: active,
                    autofocus: active,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      context.read<MusicPlayerCubit>().setPlaybackSpeed(s);
                    },
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      );
    },
  );
}

void showNowPlayingSleepTimerSheet(
  BuildContext context,
  VyroThemeTokens tokens,
  MusicPlayerState state,
) {
  final options = <(String, Duration?)>[
    ('15 min', const Duration(minutes: 15)),
    ('30 min', const Duration(minutes: 30)),
    ('45 min', const Duration(minutes: 45)),
    ('60 min', const Duration(minutes: 60)),
  ];
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: tokens.surface,
    shape: nowPlayingSheetShape,
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const VyroSheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 6),
              child: Text('Apagar en', style: nowPlayingSheetTitle(tokens)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
              child: Text(
                'La música se detiene sola cuando se cumple el tiempo.',
                style: VyroTypography.bodyMedium.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...options.map((entry) {
                    return VyroChoicePill(
                      tokens: tokens,
                      label: entry.$1,
                      selected: false,
                      autofocus: entry.$1 == '15 min',
                      onTap: () {
                        Navigator.of(ctx).pop();
                        context.read<MusicPlayerCubit>().setSleepTimer(
                          entry.$2,
                        );
                      },
                    );
                  }),
                  VyroChoicePill(
                    tokens: tokens,
                    label: 'Al terminar la canción',
                    selected: state.sleepAfterCurrentTrack,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      context
                          .read<MusicPlayerCubit>()
                          .setSleepAfterCurrentTrack(true);
                    },
                  ),
                  if (state.hasSleepTimerActive)
                    VyroChoicePill(
                      tokens: tokens,
                      label: 'Desactivar',
                      icon: Icons.close_rounded,
                      selected: false,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        context.read<MusicPlayerCubit>().setSleepTimer(null);
                      },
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

void showNowPlayingTrackInfo(
  BuildContext context,
  VyroThemeTokens tokens,
  VyroAudioTrack track,
) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Text('Detalles', style: nowPlayingSheetTitle(tokens)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: nowPlayingTrackInfoRows(track, tokens),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text('Cerrar', style: TextStyle(color: tokens.primary)),
        ),
      ],
    ),
  );
}
