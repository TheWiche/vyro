import '../../../../core/utils/friendly_error.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/services/media_opener_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../data/models/download_task.dart';
import 'vyro_tv_focus_ring.dart';

class CompletedTaskCard extends StatelessWidget {
  final DownloadTask task;
  final void Function(bool deletePhysicalFile) onRemove;
  final VoidCallback? onPlay;

  const CompletedTaskCard({
    super.key,
    required this.task,
    required this.onRemove,
    this.onPlay,
  });

  Future<void> _openFile(BuildContext context) async {
    if (onPlay != null) {
      onPlay!();
      return;
    }
    if (task.savedPath == null) return;
    try {
      final result = await MediaOpenerService.openFile(
        task.savedPath!,
        mediaType: task.mediaType,
      );
      if (result.type != ResultType.done && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo abrir el archivo: ${result.message}'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyError(e, fallback: 'No se pudo abrir.'))));
      }
    }
  }

  Future<void> _shareFile() async {
    if (task.savedPath == null) return;
    await SharePlus.instance.share(
      ShareParams(files: [XFile(task.savedPath!)], title: task.title),
    );
  }

  void _showDeleteDialog(BuildContext context) {
    bool deleteFromDisk = true;
    final tokens = VyroThemeTokens.of(context);

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Text(
                'Eliminar elemento',
                style: VyroTypography.headingSmall.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '¿Deseas eliminar "${task.title}" del historial?',
                    style: VyroTypography.bodyMedium.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: VyroDimensions.space4),
                  InkWell(
                    onTap: () =>
                        setState(() => deleteFromDisk = !deleteFromDisk),
                    borderRadius: VyroDimensions.radiusSmall,
                    child: Row(
                      children: [
                        Checkbox(
                          value: deleteFromDisk,
                          activeColor: tokens.error,
                          onChanged: (val) =>
                              setState(() => deleteFromDisk = val ?? true),
                        ),
                        Expanded(
                          child: Text(
                            'Borrar archivo físico del disco',
                            style: VyroTypography.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                    'Cancelar',
                    style: VyroTypography.label.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: tokens.error,
                    foregroundColor: VyroColors.white,
                    minimumSize: const Size(110, 42),
                    shape: const RoundedRectangleBorder(
                      borderRadius: VyroDimensions.radiusSmall,
                    ),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    onRemove(deleteFromDisk);
                  },
                  child: Text(
                    'Eliminar',
                    style: VyroTypography.label.copyWith(
                      color: VyroColors.white,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final isAudio = task.mediaType == MediaType.audio;

    final dateFormat = DateFormat('dd/MM/yyyy HH:mm');
    final formattedDate = task.completedAt != null
        ? dateFormat.format(task.completedAt!)
        : 'Reciente';

    final icon = isAudio ? Icons.music_note_rounded : Icons.videocam_outlined;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 52,
              height: 52,
              color: tokens.elevated,
              child: task.thumbnailUrl != null
                  ? Image.network(
                      task.thumbnailUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          Icon(icon, color: tokens.primary, size: 22),
                    )
                  : Icon(icon, color: tokens.primary, size: 22),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.label.copyWith(
                    fontSize: 14,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${task.fileExtension.toUpperCase()}   ${Formatters.formatBytes(task.downloadedBytes)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.bodySmall.copyWith(
                    fontSize: 12,
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  formattedDate,
                  maxLines: 1,
                  style: VyroTypography.metricSmall.copyWith(
                    fontSize: 11,
                    color: tokens.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'Reproducir',
            child: VyroTvFocusRing(
              radius: 16,
              child: Material(
                color: tokens.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  onTap: () => _openFile(context),
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    width: vyroTvMinTarget(44),
                    height: vyroTvMinTarget(44),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 24,
                      color: tokens.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          VyroTvFocusRing(
            radius: 28,
            child: PopupMenuButton<String>(
              tooltip: 'Más opciones',
              color: tokens.elevated,
              icon: Icon(
                Icons.more_vert_rounded,
                size: 22,
                color: tokens.textSecondary,
              ),
              constraints: BoxConstraints(
                minWidth: vyroTvMinTarget(44),
                minHeight: vyroTvMinTarget(44),
              ),
              onSelected: (value) {
                if (value == 'share') {
                  _shareFile();
                } else if (value == 'delete') {
                  _showDeleteDialog(context);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem<String>(
                  value: 'share',
                  child: Row(
                    children: [
                      Icon(
                        Icons.share_outlined,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Compartir',
                        style: VyroTypography.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: tokens.error,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Eliminar',
                        style: VyroTypography.bodyMedium.copyWith(
                          color: tokens.error,
                        ),
                      ),
                    ],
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
