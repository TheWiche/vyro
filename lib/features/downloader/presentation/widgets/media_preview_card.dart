import 'package:flutter/material.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/vyro_card.dart';
import '../../data/models/media_metadata.dart';
import 'vyro_tv_focus_ring.dart';

class MediaPreviewCard extends StatelessWidget {
  final MediaMetadata metadata;
  final VoidCallback onClear;

  const MediaPreviewCard({
    super.key,
    required this.metadata,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final stageLabel = switch (metadata.analysisStage) {
      AnalysisStage.instant => 'Conectando...',
      AnalysisStage.basicInfo => 'Calculando formatos...',
      AnalysisStage.streamsReady || AnalysisStage.enriching => 'Refinando...',
      AnalysisStage.complete => null,
    };

    return VyroCard(
      backgroundColor: tokens.surface,
      borderRadius: const BorderRadius.all(Radius.circular(20)),
      padding: const EdgeInsets.all(VyroDimensions.space3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: VyroDimensions.radiusLarge,
            child: Container(
              width: 84,
              height: 84,
              color: tokens.elevated,
              child: metadata.thumbnailUrl != null
                  ? Image.network(
                      metadata.thumbnailUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.movie_creation_outlined,
                        color: tokens.textSecondary,
                      ),
                    )
                  : Icon(
                      Icons.video_library_outlined,
                      color: tokens.textSecondary,
                    ),
            ),
          ),
          const SizedBox(width: VyroDimensions.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  metadata.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.headingSmall.copyWith(
                    fontSize: 15,
                    color: tokens.textPrimary,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: VyroDimensions.space1),
                Text(
                  metadata.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: VyroDimensions.space2),
                Wrap(
                  spacing: VyroDimensions.space2,
                  runSpacing: VyroDimensions.space1,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      metadata.platform,
                      style: VyroTypography.bodySmall.copyWith(
                        color: tokens.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                    if (metadata.duration != null)
                      Text(
                        Formatters.formatDuration(metadata.duration!),
                        style: VyroTypography.metricSmall.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    if (stageLabel != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 10,
                            height: 10,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: tokens.primary,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            stageLabel,
                            style: VyroTypography.bodySmall.copyWith(
                              color: tokens.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      )
                    else if (metadata.videoOptions.isNotEmpty)
                      Text(
                        '${metadata.videoOptions.length} formatos de video, ${metadata.audioOptions.length} de audio',
                        style: VyroTypography.bodySmall.copyWith(
                          color: tokens.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          VyroTvFocusRing(
            radius: 28,
            child: IconButton(
              onPressed: onClear,
              tooltip: 'Quitar',
              constraints: BoxConstraints(
                minWidth: vyroTvMinTarget(44),
                minHeight: vyroTvMinTarget(44),
              ),
              padding: EdgeInsets.zero,
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: tokens.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
