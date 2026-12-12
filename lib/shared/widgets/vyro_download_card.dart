import 'package:flutter/material.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';
import '../../core/theme/vyro_typography.dart';
import '../../core/utils/formatters.dart';
import '../../features/downloader/data/models/download_task.dart';
import '../../features/downloader/presentation/widgets/vyro_tv_focus_ring.dart';
import 'vyro_progress.dart';

/// Borderless tonal queue row. State is carried by the squircle glyph at the
/// left (its radius morphs per state), a thin progress thread and quiet meta.
class VyroDownloadCard extends StatelessWidget {
  final DownloadTask task;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;
  final VoidCallback? onRemove;

  const VyroDownloadCard({
    super.key,
    required this.task,
    this.onPause,
    this.onResume,
    this.onCancel,
    this.onRetry,
    this.onRemove,
  });

  static const _tabular = [FontFeature.tabularFigures()];

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final isAudio = task.mediaType == MediaType.audio;
    final status = task.status;
    final failed =
        status == DownloadStatus.failed || status == DownloadStatus.canceled;

    final accent = switch (status) {
      DownloadStatus.paused => tokens.warning,
      DownloadStatus.failed => tokens.error,
      DownloadStatus.completed => tokens.success,
      DownloadStatus.queued || DownloadStatus.canceled => tokens.textSecondary,
      _ => tokens.primary,
    };

    final ext = task.fileExtension.toUpperCase();
    final formatLabel =
        task.specSummary ?? (isAudio ? '$ext audio' : '$ext ${task.quality.shortLabel}');

    final statusLabel = switch (status) {
      DownloadStatus.queued => 'En espera',
      DownloadStatus.downloading => 'Descargando',
      DownloadStatus.paused => 'En pausa',
      DownloadStatus.completed => 'Lista',
      DownloadStatus.failed => 'Fallida',
      DownloadStatus.canceled => 'Cancelada',
    };

    final rowColor = failed && status == DownloadStatus.failed
        ? tokens.error.withValues(alpha: 0.10)
        : tokens.surface;

    return Semantics(
      container: true,
      label: '${task.title}, $statusLabel',
      child: AnimatedContainer(
        duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.base,
        curve: VyroMotion.settle,
        padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
        decoration: BoxDecoration(
          color: rowColor,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _StateGlyph(
              status: status,
              isAudio: isAudio,
              color: accent,
              reduce: tokens.reduceAnimations,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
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
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: formatLabel),
                        const TextSpan(text: '   '),
                        TextSpan(
                          text: statusLabel,
                          style: TextStyle(
                            color: status == DownloadStatus.queued ||
                                    status == DownloadStatus.canceled
                                ? tokens.textSecondary
                                : accent,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.bodySmall.copyWith(
                      fontSize: 12,
                      color: tokens.textSecondary,
                    ),
                  ),
                  ..._buildBody(tokens, accent),
                ],
              ),
            ),
            _buildActions(tokens),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildBody(VyroThemeTokens tokens, Color accent) {
    final status = task.status;

    if (status == DownloadStatus.failed || status == DownloadStatus.canceled) {
      final reason = task.errorMessage ??
          (status == DownloadStatus.failed
              ? 'La descarga se interrumpió.'
              : 'Cancelaste esta descarga.');
      return [
        const SizedBox(height: 6),
        Text(
          reason,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: VyroTypography.bodySmall.copyWith(
            fontSize: 12,
            color: status == DownloadStatus.failed
                ? tokens.error
                : tokens.textSecondary,
          ),
        ),
        if (status == DownloadStatus.failed)
          Align(
            alignment: Alignment.centerLeft,
            child: VyroTvFocusRing(
              radius: 28,
              child: TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  foregroundColor: tokens.error,
                  minimumSize: Size(44, vyroTvMinTarget(44)),
                  padding: const EdgeInsets.only(right: 12),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  alignment: Alignment.centerLeft,
                ),
                child: Text(
                  'Reintentar',
                  style: VyroTypography.label.copyWith(
                    fontSize: 13,
                    color: tokens.error,
                  ),
                ),
              ),
            ),
          ),
      ];
    }

    if (status == DownloadStatus.completed) return const [];

    final queued = status == DownloadStatus.queued;
    final paused = status == DownloadStatus.paused;
    final remaining =
        (task.totalBytes - task.downloadedBytes).clamp(0, task.totalBytes);

    final metaStyle = VyroTypography.metricSmall.copyWith(
      fontSize: 11,
      color: tokens.textSecondary,
      fontFeatures: _tabular,
    );

    final String left;
    final String right;
    if (queued) {
      left = 'Esperando turno';
      right = '';
    } else if (paused) {
      left = '${task.progressPercent}%';
      right = Formatters.formatBytes(task.downloadedBytes);
    } else {
      left = '${task.progressPercent}%';
      right =
          '${Formatters.formatSpeed(task.speedBytesPerSec)}   ${Formatters.formatETA(remaining, task.speedBytesPerSec)}';
    }

    return [
      const SizedBox(height: 10),
      VyroProgress(
        value: queued ? null : task.progress,
        color: accent,
        height: 3,
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          Text(
            left,
            style: metaStyle.copyWith(
              color: queued ? tokens.textSecondary : tokens.textPrimary,
            ),
          ),
          const Spacer(),
          if (right.isNotEmpty)
            Flexible(
              child: Text(
                right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: metaStyle,
              ),
            ),
        ],
      ),
    ];
  }

  Widget _buildActions(VyroThemeTokens tokens) {
    switch (task.status) {
      case DownloadStatus.downloading:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _QuietIconButton(
              icon: Icons.pause_rounded,
              tooltip: 'Pausar',
              color: tokens.textPrimary,
              onPressed: onPause,
            ),
            _QuietIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Cancelar',
              color: tokens.textSecondary,
              onPressed: onCancel,
            ),
          ],
        );
      case DownloadStatus.paused:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _QuietIconButton(
              icon: Icons.play_arrow_rounded,
              tooltip: 'Reanudar',
              color: tokens.primary,
              onPressed: onResume,
            ),
            _QuietIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: 'Eliminar',
              color: tokens.textSecondary,
              onPressed: onRemove,
            ),
          ],
        );
      case DownloadStatus.queued:
        return _QuietIconButton(
          icon: Icons.close_rounded,
          tooltip: 'Quitar de la cola',
          color: tokens.textSecondary,
          onPressed: onCancel,
        );
      case DownloadStatus.failed:
        return _QuietIconButton(
          icon: Icons.delete_outline_rounded,
          tooltip: 'Eliminar',
          color: tokens.textSecondary,
          onPressed: onRemove,
        );
      case DownloadStatus.canceled:
        return _QuietIconButton(
          icon: Icons.delete_outline_rounded,
          tooltip: 'Eliminar',
          color: tokens.textSecondary,
          onPressed: onRemove,
        );
      case DownloadStatus.completed:
        return const SizedBox(width: 6);
    }
  }
}

/// Squircle that morphs its corner radius with the download state.
class _StateGlyph extends StatelessWidget {
  final DownloadStatus status;
  final bool isAudio;
  final Color color;
  final bool reduce;

  const _StateGlyph({
    required this.status,
    required this.isAudio,
    required this.color,
    required this.reduce,
  });

  @override
  Widget build(BuildContext context) {
    final radius = switch (status) {
      DownloadStatus.downloading => 22.0,
      DownloadStatus.paused => 12.0,
      DownloadStatus.failed => 8.0,
      DownloadStatus.canceled => 8.0,
      DownloadStatus.completed => 16.0,
      DownloadStatus.queued => 14.0,
    };
    final icon = switch (status) {
      DownloadStatus.downloading => Icons.arrow_downward_rounded,
      DownloadStatus.paused => Icons.pause_rounded,
      DownloadStatus.failed => Icons.priority_high_rounded,
      DownloadStatus.canceled => Icons.close_rounded,
      DownloadStatus.completed => Icons.check_rounded,
      DownloadStatus.queued =>
        isAudio ? Icons.music_note_rounded : Icons.videocam_outlined,
    };

    return AnimatedContainer(
      duration: reduce ? Duration.zero : VyroMotion.base,
      curve: VyroMotion.snap,
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, size: 20, color: color),
    );
  }
}

class _QuietIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onPressed;

  const _QuietIconButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return VyroTvFocusRing(
      radius: 28,
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, size: 22, color: color),
        constraints: BoxConstraints(
          minWidth: vyroTvMinTarget(44),
          minHeight: vyroTvMinTarget(44),
        ),
        padding: EdgeInsets.zero,
        splashRadius: 22,
      ),
    );
  }
}
