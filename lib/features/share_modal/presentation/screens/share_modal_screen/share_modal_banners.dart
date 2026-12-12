import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';

class ShareAutoDownloadingBanner extends StatelessWidget {
  final VyroThemeTokens tokens;
  final bool queuedSuccess;

  const ShareAutoDownloadingBanner({
    super.key,
    required this.tokens,
    required this.queuedSuccess,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: VyroDimensions.space3),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: tokens.primary,
            ),
          ),
          const SizedBox(width: VyroDimensions.space3),
          Expanded(
            child: Text(
              queuedSuccess
                  ? '¡Descarga iniciada en segundo plano!'
                  : 'Iniciando descarga automática...',
              style: VyroTypography.label.copyWith(
                fontSize: 14,
                color: tokens.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ShareLoadingPreview extends StatelessWidget {
  final VyroThemeTokens tokens;

  const ShareLoadingPreview({super.key, required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(VyroDimensions.space4),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: VyroDimensions.radiusLarge,
        border: Border.all(color: tokens.divider, width: 1),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: tokens.primary,
            ),
          ),
          const SizedBox(width: VyroDimensions.space3),
          Expanded(
            child: Text(
              'Obteniendo detalles del enlace...',
              style: VyroTypography.bodyMedium.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ShareErrorBanner extends StatelessWidget {
  final VyroThemeTokens tokens;
  final String message;
  final VoidCallback? onRetry;

  const ShareErrorBanner({
    super.key,
    required this.tokens,
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(VyroDimensions.space3),
      decoration: BoxDecoration(
        color: tokens.error.withValues(alpha: 0.1),
        borderRadius: VyroDimensions.radiusMedium,
        border: Border.all(color: tokens.error.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: tokens.error, size: 18),
          const SizedBox(width: VyroDimensions.space2),
          Expanded(
            child: Text(
              message,
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.error,
                height: 1.35,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: Text(
                'Reintentar',
                style: VyroTypography.label.copyWith(
                  fontSize: 12,
                  color: tokens.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
