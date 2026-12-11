import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/services/app_update_service.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_dimensions.dart';
import '../../core/theme/vyro_typography.dart';
import '../../core/utils/formatters.dart';
import 'vyro_logo.dart';

/// Displays an interactive update dialog showing the available GitHub release,
/// live APK download progress, and Android package-install permission handling.
Future<void> showVyroUpdateDialog(
  BuildContext context, {
  required VyroUpdateRelease release,
  required String currentVersion,
  String deviceAbi = 'universal',
  bool allowSkipVersion = true,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => VyroUpdateDialog(
      release: release,
      currentVersion: currentVersion,
      deviceAbi: deviceAbi,
      allowSkipVersion: allowSkipVersion,
    ),
  );
}

enum _UpdateDialogStage {
  prompt,
  downloading,
  awaitingPermission,
  installing,
  error,
}

class VyroUpdateDialog extends StatefulWidget {
  final VyroUpdateRelease release;
  final String currentVersion;
  final String deviceAbi;
  final bool allowSkipVersion;

  const VyroUpdateDialog({
    super.key,
    required this.release,
    required this.currentVersion,
    this.deviceAbi = 'universal',
    this.allowSkipVersion = true,
  });

  @override
  State<VyroUpdateDialog> createState() => _VyroUpdateDialogState();
}

class _VyroUpdateDialogState extends State<VyroUpdateDialog> {
  _UpdateDialogStage _stage = _UpdateDialogStage.prompt;
  bool _cancelled = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _downloadedApkPath;
  String? _errorMessage;

  Future<void> _startDownloadAndInstall() async {
    if (_downloadedApkPath != null) {
      await _triggerInstall(_downloadedApkPath!);
      return;
    }

    setState(() {
      _stage = _UpdateDialogStage.downloading;
      _cancelled = false;
      _receivedBytes = 0;
      _totalBytes = widget.release.recommendedAsset?.sizeBytes ?? 0;
      _errorMessage = null;
    });

    try {
      final path = await AppUpdateService.instance.downloadUpdateApk(
        widget.release,
        onProgress: (received, total) {
          if (!mounted || _cancelled) return;
          setState(() {
            _receivedBytes = received;
            if (total > 0) _totalBytes = total;
          });
        },
        isCancelled: () => _cancelled,
      );

      if (!mounted || _cancelled) return;
      _downloadedApkPath = path;
      await _triggerInstall(path);
    } on AppUpdateCancelledException {
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _UpdateDialogStage.error;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _triggerInstall(String apkPath) async {
    setState(() {
      _stage = _UpdateDialogStage.installing;
      _errorMessage = null;
    });

    final status = await AppUpdateService.instance.installApk(apkPath);
    if (!mounted) return;

    if (status == 'launched') {
      Navigator.of(context).pop();
      return;
    }

    if (status == 'permission_required') {
      setState(() {
        _stage = _UpdateDialogStage.awaitingPermission;
      });
      return;
    }

    setState(() {
      _stage = _UpdateDialogStage.error;
      _errorMessage = status == 'file_not_found'
          ? 'No se encontró el paquete descargado. Intenta descargarlo de nuevo.'
          : 'No se pudo abrir el instalador de Android.';
    });
  }

  Future<void> _openUnknownSourcesSettings() async {
    await NativePlatformService.instance.openInstallUnknownAppsSettings();
  }

  Future<void> _retryInstallAfterPermission() async {
    final path = _downloadedApkPath;
    if (path == null) {
      await _startDownloadAndInstall();
      return;
    }
    final allowed =
        await NativePlatformService.instance.canRequestPackageInstalls();
    if (!mounted) return;
    if (!allowed) {
      setState(() {
        _errorMessage =
            'Activa "Instalar aplicaciones desconocidas" para VYRO antes de continuar.';
      });
      return;
    }
    await _triggerInstall(path);
  }

  Future<void> _skipThisVersion() async {
    await SettingsService.instance
        .setSkippedUpdateVersion(widget.release.version);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final asset = widget.release.recommendedAsset;
    final cleanCurrent =
        AppUpdateService.normalizeVersion(widget.currentVersion);
    final progress = (_totalBytes > 0)
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;

    return AlertDialog(
      backgroundColor: tokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      title: Row(
        children: [
          const VyroLogo(size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Actualización disponible',
                  style: VyroTypography.headingSmall.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'v$cleanCurrent  ->  v${widget.release.version}',
                  style: VyroTypography.label.copyWith(
                    color: tokens.primary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SizedBox(
          width: double.maxFinite,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (asset != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: tokens.elevated,
                  borderRadius: VyroDimensions.radiusMedium,
                ),
                child: Row(
                  children: [
                    Icon(
                      Platform.isWindows
                          ? Icons.desktop_windows_rounded
                          : Icons.android_rounded,
                      size: 18,
                      color: tokens.audio,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        asset.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.bodySmall.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (asset.sizeBytes > 0) ...[
                      const SizedBox(width: 8),
                      Text(
                        Formatters.formatBytes(asset.sizeBytes),
                        style: VyroTypography.metricSmall.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (widget.release.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Novedades',
                style: VyroTypography.label.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tokens.elevated,
                      borderRadius: VyroDimensions.radiusMedium,
                    ),
                    child: Text(
                      widget.release.notes,
                      style: VyroTypography.bodySmall.copyWith(
                        color: tokens.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (_stage == _UpdateDialogStage.downloading) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 7,
                  backgroundColor: tokens.progressTrack,
                  valueColor: AlwaysStoppedAnimation<Color>(tokens.primary),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _totalBytes > 0
                        ? '${Formatters.formatBytes(_receivedBytes)} / ${Formatters.formatBytes(_totalBytes)}'
                        : '${Formatters.formatBytes(_receivedBytes)} descargados',
                    style: VyroTypography.metricSmall.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  if (progress != null)
                    Text(
                      '${(progress * 100).round()}%',
                      style: VyroTypography.metricSmall.copyWith(
                        color: tokens.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ],
            if (_stage == _UpdateDialogStage.installing) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tokens.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    Platform.isWindows
                        ? 'Abriendo instalador de Windows...'
                        : 'Abriendo instalador de Android...',
                    style: VyroTypography.bodySmall.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                ],
              ),
            ],
            if (_stage == _UpdateDialogStage.awaitingPermission) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: tokens.warning.withValues(alpha: 0.12),
                  borderRadius: VyroDimensions.radiusMedium,
                ),
                child: Text(
                  _errorMessage ??
                      'El APK ya está descargado. Concede permiso para instalar aplicaciones desconocidas en Ajustes y vuelve aquí para completar la instalación.',
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ),
            ],
            if (_stage == _UpdateDialogStage.error && _errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: tokens.error.withValues(alpha: 0.12),
                  borderRadius: VyroDimensions.radiusMedium,
                ),
                child: Text(
                  _errorMessage!,
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.error,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      ),
      actions: _buildActions(tokens, asset != null),
    );
  }

  List<Widget> _buildActions(VyroThemeTokens tokens, bool hasApkAsset) {
    switch (_stage) {
      case _UpdateDialogStage.downloading:
        return [
          TextButton(
            onPressed: () {
              setState(() => _cancelled = true);
            },
            child: Text('Cancelar', style: TextStyle(color: tokens.textSecondary)),
          ),
        ];

      case _UpdateDialogStage.installing:
        return const [];

      case _UpdateDialogStage.awaitingPermission:
        return [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cerrar', style: TextStyle(color: tokens.textSecondary)),
          ),
          TextButton(
            onPressed: _openUnknownSourcesSettings,
            child: Text('Abrir permiso', style: TextStyle(color: tokens.primary)),
          ),
          FilledButton(
            onPressed: _retryInstallAfterPermission,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.primary,
              foregroundColor: tokens.background,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(14)),
              ),
            ),
            child: const Text('Instalar ahora'),
          ),
        ];

      case _UpdateDialogStage.error:
        return [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cerrar', style: TextStyle(color: tokens.textSecondary)),
          ),
          if (hasApkAsset)
            FilledButton(
              onPressed: _startDownloadAndInstall,
              style: FilledButton.styleFrom(
                backgroundColor: tokens.primary,
                foregroundColor: tokens.background,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                ),
              ),
              child: const Text('Reintentar'),
            ),
        ];

      case _UpdateDialogStage.prompt:
        return [
          if (widget.allowSkipVersion)
            TextButton(
              onPressed: _skipThisVersion,
              child: Text(
                'Omitir',
                style: TextStyle(color: tokens.textSecondary),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Más tarde',
              style: TextStyle(color: tokens.textSecondary),
            ),
          ),
          FilledButton(
            onPressed: hasApkAsset ? _startDownloadAndInstall : null,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.primary,
              foregroundColor: tokens.background,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(14)),
              ),
            ),
            child: const Text('Descargar e instalar'),
          ),
        ];
    }
  }
}
