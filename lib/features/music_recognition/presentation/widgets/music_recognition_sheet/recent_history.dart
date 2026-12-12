import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../data/models/recognized_track.dart';
import '../../bloc/music_recognition_cubit.dart';
import '../../bloc/music_recognition_state.dart';

class RecognitionRecentHistory extends StatelessWidget {
  final VyroThemeTokens tokens;
  final MusicRecognitionState state;
  final ValueChanged<RecognizedTrack> onUseTrackUrl;

  const RecognitionRecentHistory({
    super.key,
    required this.tokens,
    required this.state,
    required this.onUseTrackUrl,
  });

  @override
  Widget build(BuildContext context) {
    final items = state.history.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Recientes',
                style: VyroTypography.headingSmall.copyWith(
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                ),
              ),
            ),
            TextButton(
              onPressed: () =>
                  context.read<MusicRecognitionCubit>().clearHistory(),
              style: TextButton.styleFrom(
                foregroundColor: tokens.textSecondary,
                minimumSize: const Size(44, 44),
              ),
              child: Text(
                'Limpiar',
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        for (final track in items)
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: track.hasYoutubeUrl
                ? () {
                    onUseTrackUrl(track);
                    Navigator.of(context).pop();
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  VyroArt(
                    thumbnailUrl: track.coverArtUrl,
                    size: 48,
                    radius: 14,
                    fallbackIcon: Icons.music_note_rounded,
                  ),
                  const SizedBox(width: 14),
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
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (track.hasYoutubeUrl)
                    Icon(
                      Icons.download_for_offline_outlined,
                      size: 22,
                      color: tokens.primary,
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
