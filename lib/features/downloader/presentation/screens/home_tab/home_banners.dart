import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../music_recognition/data/models/recognized_track.dart';

class HomeErrorStrip extends StatelessWidget {
  final String message;
  final VyroThemeTokens tokens;

  const HomeErrorStrip({
    super.key,
    required this.message,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.error.withValues(alpha: 0.12),
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.error_outline_rounded,
              color: tokens.error,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Revisa el enlace o cópialo de nuevo y vuelve a intentarlo.',
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Reconocida: artista - título" strip shown after a recognition result.
class HomeRecognizedBanner extends StatelessWidget {
  final RecognizedTrack track;
  final VyroThemeTokens tokens;

  const HomeRecognizedBanner({
    super.key,
    required this.track,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.primary.withValues(alpha: 0.12),
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Row(
        children: [
          Icon(Icons.graphic_eq_rounded, color: tokens.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Reconocida: ${track.artist} - ${track.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Progress strip while a Spotify playlist is resolved against YouTube.
class HomeBatchProgressBanner extends StatelessWidget {
  final int resolved;
  final int total;
  final VyroThemeTokens tokens;

  const HomeBatchProgressBanner({
    super.key,
    required this.resolved,
    required this.total,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.elevated,
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: tokens.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Buscando en YouTube: $resolved de $total canciones añadidas',
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
