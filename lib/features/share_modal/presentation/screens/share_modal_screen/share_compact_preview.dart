import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../downloader/data/models/media_metadata.dart';

class ShareCompactPreview extends StatelessWidget {
  final MediaMetadata meta;
  final VyroThemeTokens tokens;

  const ShareCompactPreview({
    super.key,
    required this.meta,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final stageHint = switch (meta.analysisStage) {
      AnalysisStage.instant => 'Conectando...',
      AnalysisStage.basicInfo => 'Cargando calidades...',
      AnalysisStage.streamsReady || AnalysisStage.enriching => 'Refinando...',
      AnalysisStage.complete => null,
    };

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: VyroDimensions.radiusLarge,
        border: Border.all(color: tokens.divider, width: 1),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: VyroDimensions.radiusMedium,
            child: Container(
              width: 72,
              height: 72,
              color: tokens.primary.withValues(alpha: 0.12),
              child: meta.thumbnailUrl != null
                  ? Image.network(
                      meta.thumbnailUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.play_circle_outline_rounded,
                        color: tokens.primary,
                        size: 30,
                      ),
                    )
                  : Icon(
                      Icons.play_circle_outline_rounded,
                      color: tokens.primary,
                      size: 30,
                    ),
            ),
          ),
          const SizedBox(width: VyroDimensions.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meta.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.headingSmall.copyWith(
                    fontSize: 15,
                    color: tokens.textPrimary,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: VyroDimensions.space1),
                Text(
                  meta.author,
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
                    if (meta.duration != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.play_arrow_rounded,
                            size: 14,
                            color: tokens.textSecondary,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            Formatters.formatDuration(meta.duration!),
                            style: VyroTypography.metricSmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        meta.platform,
                        style: VyroTypography.bodySmall.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: tokens.primary,
                        ),
                      ),
                    ),
                    if (stageHint != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 10,
                            height: 10,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.5,
                              color: tokens.primary,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            stageHint,
                            style: VyroTypography.bodySmall.copyWith(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.primary,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
