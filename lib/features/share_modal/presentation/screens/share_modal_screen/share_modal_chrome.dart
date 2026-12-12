import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_logo.dart';

/// Drag handle shown at the top of the modal.
class ShareModalHandle extends StatelessWidget {
  final VyroThemeTokens tokens;

  const ShareModalHandle({super.key, required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(bottom: VyroDimensions.space3),
        decoration: BoxDecoration(
          color: tokens.divider,
          borderRadius: VyroDimensions.radiusFull,
        ),
      ),
    );
  }
}

/// Logo row with "Abrir app" and close actions.
class ShareModalHeader extends StatelessWidget {
  final VyroThemeTokens tokens;
  final VoidCallback onOpenApp;
  final VoidCallback onClose;

  const ShareModalHeader({
    super.key,
    required this.tokens,
    required this.onOpenApp,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: VyroLogo(size: 24, showWordmark: true),
          ),
        ),
        TextButton(
          onPressed: onOpenApp,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            'Abrir app',
            style: VyroTypography.label.copyWith(
              fontSize: 12,
              color: tokens.primary,
            ),
          ),
        ),
        const SizedBox(width: VyroDimensions.space1),
        IconButton(
          onPressed: onClose,
          icon: Icon(
            Icons.close_rounded,
            size: VyroDimensions.smallIconSize,
            color: tokens.textSecondary,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
      ],
    );
  }
}

/// Confirmation shown once the task was queued.
class ShareQueuedSuccessBanner extends StatelessWidget {
  final VyroThemeTokens tokens;

  const ShareQueuedSuccessBanner({super.key, required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: VyroDimensions.buttonHeight,
      decoration: BoxDecoration(
        color: tokens.audio.withValues(alpha: 0.16),
        borderRadius: VyroDimensions.radiusMedium,
        border: Border.all(color: tokens.audio.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.check_circle_rounded, color: tokens.audio, size: 20),
          const SizedBox(width: VyroDimensions.space2),
          Text(
            '¡Descarga iniciada en segundo plano!',
            style: VyroTypography.button.copyWith(
              color: tokens.audio,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Guardado local · carpeta" hint under the download button.
class ShareFolderHint extends StatelessWidget {
  final VyroThemeTokens tokens;
  final String folder;

  const ShareFolderHint({
    super.key,
    required this.tokens,
    required this.folder,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.info_outline_rounded, size: 14, color: tokens.textSecondary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'Guardado local · $folder',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: VyroTypography.bodySmall.copyWith(
              color: tokens.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
