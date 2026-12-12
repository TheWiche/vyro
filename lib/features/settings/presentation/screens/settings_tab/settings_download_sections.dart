import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../../core/services/background_service.dart';
import '../../../../../core/services/native_platform_service.dart';
import '../../../../../core/services/permission_service.dart';
import '../../../../../core/services/settings_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../downloader/data/models/download_task.dart';
import '../../../../downloader/presentation/bloc/download_bloc.dart';
import '../../../../downloader/presentation/bloc/download_event.dart';
import 'settings_common_widgets.dart';
import 'settings_search_index.dart';

/// Carpetas de descarga (not shown on TV).
class SettingsFoldersSection extends SettingsSectionWidget {
  final AudioFileFormat audioFormat;
  final String audioDownloadPath;
  final String videoDownloadPath;
  final bool hasCustomAudioPath;
  final bool hasCustomVideoPath;
  final ValueChanged<MediaType> onPick;
  final ValueChanged<MediaType> onReset;

  const SettingsFoldersSection({
    super.key,
    required this.audioFormat,
    required this.audioDownloadPath,
    required this.videoDownloadPath,
    required this.hasCustomAudioPath,
    required this.hasCustomVideoPath,
    required this.onPick,
    required this.onReset,
  });

  @override
  bool get hiddenOnTv => true;

  @override
  SettingsSectionData describe(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return SettingsSectionData(
      id: 'folders',
      label: 'Carpetas de descarga',
      entries: [
        SettingsEntry.row(
          id: 'folders.audio',
          keywords:
              'carpeta directorio ruta destino guardar audio musica descargas storage',
          row: SettingsFolderTile(
            icon: Icons.music_note_rounded,
            iconColor: tokens.audio,
            title: 'Carpeta de Audio (${audioFormat.shortLabel})',
            path: audioDownloadPath,
            hasCustomPath: hasCustomAudioPath,
            onPick: () => onPick(MediaType.audio),
            onReset: hasCustomAudioPath ? () => onReset(MediaType.audio) : null,
            onOpen: () =>
                NativePlatformService.instance.openFolder(audioDownloadPath),
          ),
        ),
        SettingsEntry.row(
          id: 'folders.video',
          keywords:
              'carpeta directorio ruta destino guardar video descargas storage',
          row: SettingsFolderTile(
            icon: Icons.videocam_rounded,
            iconColor: tokens.video,
            title: 'Carpeta de Video (MP4 / WEBM)',
            path: videoDownloadPath,
            hasCustomPath: hasCustomVideoPath,
            onPick: () => onPick(MediaType.video),
            onReset: hasCustomVideoPath ? () => onReset(MediaType.video) : null,
            onOpen: () =>
                NativePlatformService.instance.openFolder(videoDownloadPath),
          ),
        ),
      ],
    );
  }
}

/// Descargas y archivos: quality, formats, concurrency, naming (not on TV).
class SettingsDownloadsSection extends SettingsSectionWidget {
  final VideoQuality defaultQuality;
  final VideoFormatPreference defaultVideoFormat;
  final AudioFileFormat audioFormat;
  final int maxConcurrency;
  final DuplicateFilePolicy duplicatePolicy;
  final bool includeAuthor;
  final bool scanMediaLibrary;

  const SettingsDownloadsSection({
    super.key,
    required this.defaultQuality,
    required this.defaultVideoFormat,
    required this.audioFormat,
    required this.maxConcurrency,
    required this.duplicatePolicy,
    required this.includeAuthor,
    required this.scanMediaLibrary,
  });

  @override
  bool get hiddenOnTv => true;

  @override
  SettingsSectionData describe(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return SettingsSectionData(
      id: 'downloads',
      label: 'Descargas y archivos',
      entries: [
        SettingsEntry.row(
          id: 'downloads.video_quality',
          keywords:
              'calidad resolucion 4k 2k 1080p 720p 480p hd video descargar tamano',
          row: SettingsDropdownRow<VideoQuality>(
            icon: Icons.high_quality_rounded,
            iconColor: tokens.video,
            title: 'Calidad de video',
            subtitle: 'Resolución predeterminada al descargar',
            value: defaultQuality,
            items: const [
              DropdownMenuItem(value: VideoQuality.best, child: Text('Mejor')),
              DropdownMenuItem(
                value: VideoQuality.p2160,
                child: Text('4K · 2160p'),
              ),
              DropdownMenuItem(
                value: VideoQuality.p1440,
                child: Text('2K · 1440p'),
              ),
              DropdownMenuItem(value: VideoQuality.p1080, child: Text('1080p')),
              DropdownMenuItem(value: VideoQuality.p720, child: Text('720p')),
              DropdownMenuItem(value: VideoQuality.p480, child: Text('480p')),
              DropdownMenuItem(value: VideoQuality.p360, child: Text('360p')),
              DropdownMenuItem(value: VideoQuality.p240, child: Text('240p')),
              DropdownMenuItem(value: VideoQuality.p144, child: Text('144p')),
            ],
            onChanged: (val) async {
              if (val == null) return;
              await SettingsService.instance.setDefaultQuality(val);
            },
          ),
        ),
        SettingsEntry.row(
          id: 'downloads.video_format',
          keywords: 'formato video mp4 webm vp9 opus codec contenedor',
          row: SettingsDropdownRow<VideoFormatPreference>(
            icon: Icons.video_settings_rounded,
            iconColor: tokens.video,
            title: 'Formato de video',
            subtitle: 'MP4 más compatible o WEBM (VP9 + Opus)',
            value: defaultVideoFormat,
            items: const [
              DropdownMenuItem(
                value: VideoFormatPreference.auto,
                child: Text('Auto'),
              ),
              DropdownMenuItem(
                value: VideoFormatPreference.mp4,
                child: Text('MP4'),
              ),
              DropdownMenuItem(
                value: VideoFormatPreference.webm,
                child: Text('WEBM'),
              ),
            ],
            onChanged: (val) async {
              if (val == null) return;
              await SettingsService.instance.setDefaultVideoFormat(val);
            },
          ),
        ),
        SettingsEntry.row(
          id: 'downloads.audio_format',
          keywords:
              'formato audio mp3 m4a aac opus webm codec calidad bitrate sonido',
          row: SettingsDropdownRow<AudioFileFormat>(
            icon: Icons.library_music_rounded,
            iconColor: tokens.audio,
            title: 'Formato de audio',
            subtitle: 'MP3 universal, M4A nativo u OPUS WebM',
            value: audioFormat,
            items: const [
              DropdownMenuItem(value: AudioFileFormat.mp3, child: Text('MP3')),
              DropdownMenuItem(
                value: AudioFileFormat.m4a,
                child: Text('M4A (AAC)'),
              ),
              DropdownMenuItem(
                value: AudioFileFormat.webm,
                child: Text('OPUS (WebM)'),
              ),
            ],
            onChanged: (val) async {
              if (val == null) return;
              await SettingsService.instance.setAudioFormat(val);
              await BackgroundService.instance.notifySettingsUpdated();
            },
          ),
        ),
        SettingsEntry.row(
          id: 'downloads.concurrency',
          keywords:
              'simultaneas paralelo cola limite maximo a la vez velocidad descargas concurrentes',
          row: SettingsDropdownRow<int>(
            icon: Icons.sync_alt_rounded,
            iconColor: tokens.primary,
            title: 'Descargas simultáneas',
            subtitle: 'Límite máximo activo al mismo tiempo',
            value: maxConcurrency,
            items: const [
              DropdownMenuItem(value: 1, child: Text('1 a la vez')),
              DropdownMenuItem(value: 2, child: Text('2 a la vez')),
              DropdownMenuItem(value: 3, child: Text('3 a la vez')),
              DropdownMenuItem(value: 4, child: Text('4 a la vez')),
            ],
            onChanged: (val) async {
              if (val == null) return;
              DownloadBloc? bloc;
              try {
                bloc = context.read<DownloadBloc>();
              } catch (_) {}
              await SettingsService.instance.setMaxConcurrentDownloads(val);
              bloc?.add(UpdateConcurrencyLimitEvent(val));
            },
          ),
        ),
        SettingsEntry.row(
          id: 'downloads.duplicates',
          keywords:
              'duplicado existe renombrar sobrescribir reemplazar archivo repetido nombre',
          row: SettingsDropdownRow<DuplicateFilePolicy>(
            icon: Icons.file_copy_outlined,
            iconColor: tokens.warning,
            title: 'Si el archivo existe',
            subtitle: 'Acción cuando el nombre ya está en la carpeta',
            value: duplicatePolicy,
            items: const [
              DropdownMenuItem(
                value: DuplicateFilePolicy.rename,
                child: Text('Renombrar (1)'),
              ),
              DropdownMenuItem(
                value: DuplicateFilePolicy.overwrite,
                child: Text('Sobrescribir'),
              ),
            ],
            onChanged: (val) async {
              if (val == null) return;
              await SettingsService.instance.setDuplicatePolicy(val);
              await BackgroundService.instance.notifySettingsUpdated();
            },
          ),
        ),
        SettingsEntry.row(
          id: 'downloads.include_author',
          keywords: 'autor artista canal nombre archivo titulo nomenclatura',
          row: SettingsSwitchTile(
            icon: Icons.person_outline_rounded,
            iconColor: tokens.primary,
            title: 'Incluir autor en nombre',
            subtitle: 'Guardar como "Canal - Título"',
            value: includeAuthor,
            onChanged: (val) async {
              await SettingsService.instance.setIncludeAuthorInFilename(val);
              await BackgroundService.instance.notifySettingsUpdated();
            },
          ),
        ),
        if (Platform.isAndroid) ...[
          SettingsEntry.row(
            id: 'downloads.media_index',
            keywords:
                'galeria musica indexar escanear media store biblioteca sistema fotos',
            row: SettingsSwitchTile(
              icon: Icons.perm_media_outlined,
              iconColor: tokens.audio,
              title: 'Indexar en Galería y Música',
              subtitle: 'Mostrar al instante en reproductores del sistema',
              value: scanMediaLibrary,
              onChanged: (val) async {
                await SettingsService.instance.setScanMediaLibrary(val);
                await BackgroundService.instance.notifySettingsUpdated();
              },
            ),
          ),
        ],
      ],
    );
  }
}

/// Red y sistema: Wi-Fi only, history, storage + battery permissions (not on TV).
class SettingsNetworkSection extends SettingsSectionWidget {
  final bool wifiOnly;
  final bool saveHistory;
  final bool storagePermissionGranted;
  final bool batteryOptimizationIgnored;
  final Future<void> Function() onRefreshSystemStatus;

  const SettingsNetworkSection({
    super.key,
    required this.wifiOnly,
    required this.saveHistory,
    required this.storagePermissionGranted,
    required this.batteryOptimizationIgnored,
    required this.onRefreshSystemStatus,
  });

  SettingsEntry _permissionEntry(
    VyroThemeTokens tokens, {
    required String id,
    required String keywords,
    required IconData icon,
    required bool granted,
    required String title,
    required String grantedLabel,
    required String pendingLabel,
    required Future<void> Function() onTap,
  }) {
    return SettingsEntry(
      id: id,
      title: title,
      subtitle: granted ? grantedLabel : pendingLabel,
      keywords: keywords,
      child: _permissionTile(
        tokens,
        icon: icon,
        granted: granted,
        title: title,
        grantedLabel: grantedLabel,
        pendingLabel: pendingLabel,
        onTap: onTap,
      ),
    );
  }

  Widget _permissionTile(
    VyroThemeTokens tokens, {
    required IconData icon,
    required bool granted,
    required String title,
    required String grantedLabel,
    required String pendingLabel,
    required Future<void> Function() onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: VyroDimensions.space4,
        vertical: 4,
      ),
      leading: SettingsIconBadge(
        icon: icon,
        color: granted ? tokens.audio : tokens.warning,
      ),
      title: Text(
        title,
        style: VyroTypography.label.copyWith(
          fontSize: 15,
          color: tokens.textPrimary,
        ),
      ),
      subtitle: Text(
        granted ? grantedLabel : pendingLabel,
        style: VyroTypography.bodySmall.copyWith(
          color: granted ? tokens.audio : tokens.warning,
        ),
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: VyroDimensions.smallIconSize,
        color: tokens.textSecondary,
      ),
      onTap: onTap,
    );
  }

  @override
  bool get hiddenOnTv => true;

  @override
  SettingsSectionData describe(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return SettingsSectionData(
      id: 'network',
      label: 'Red y sistema',
      entries: [
        SettingsEntry.row(
          id: 'network.wifi_only',
          keywords: 'wifi wi-fi datos moviles red internet conexion 4g 5g plan',
          row: SettingsSwitchTile(
            icon: Icons.wifi_rounded,
            iconColor: tokens.video,
            title: 'Solo descargar con Wi-Fi',
            subtitle: 'Pausa descargas si estás usando datos móviles',
            value: wifiOnly,
            onChanged: (val) async {
              await SettingsService.instance.setWifiOnly(val);
              await BackgroundService.instance.notifySettingsUpdated();
            },
          ),
        ),
        SettingsEntry.row(
          id: 'network.history',
          keywords:
              'historial descargas completadas conservar guardar reiniciar registro',
          row: SettingsSwitchTile(
            icon: Icons.history_rounded,
            iconColor: tokens.primary,
            title: 'Conservar historial',
            subtitle: 'Mantener descargas completadas al reiniciar',
            value: saveHistory,
            onChanged: (val) async {
              await SettingsService.instance.setSaveDownloadHistory(val);
              await BackgroundService.instance.notifySettingsUpdated();
            },
          ),
        ),
        if (Platform.isAndroid) ...[
          _permissionEntry(
            tokens,
            id: 'network.storage_permission',
            keywords:
                'permiso almacenamiento archivos acceso carpetas '
                'storage escritura lectura todos los archivos',
            icon: storagePermissionGranted
                ? Icons.verified_user_rounded
                : Icons.folder_off_rounded,
            granted: storagePermissionGranted,
            title: 'Permiso de almacenamiento',
            grantedLabel: 'Concedido · Lectura y escritura lista',
            pendingLabel: 'Toca para conceder acceso a carpetas',
            onTap: () async {
              await PermissionService.instance.requestManageExternalStorage();
              await PermissionService.instance.requestStoragePermission();
              await onRefreshSystemStatus();
            },
          ),
          _permissionEntry(
            tokens,
            id: 'network.battery',
            keywords:
                'bateria segundo plano background optimizacion ahorro '
                'restricciones cierre descargas largas energia',
            icon: Icons.battery_saver_rounded,
            granted: batteryOptimizationIgnored,
            title: 'Segundo plano (Batería)',
            grantedLabel: 'Sin restricciones · Descargas largas protegidas',
            pendingLabel: 'Toca para evitar cierres en segundo plano',
            onTap: () async {
              await PermissionService.instance
                  .requestIgnoreBatteryOptimization();
              await onRefreshSystemStatus();
            },
          ),
        ],
      ],
    );
  }
}
