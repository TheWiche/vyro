import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/services/background_service.dart';
import '../../../../core/services/native_platform_service.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/vyro_card.dart';
import '../../../../shared/widgets/vyro_logo.dart';
import '../../../../shared/widgets/vyro_update_dialog.dart';
import '../../../downloader/data/models/download_task.dart';
import '../../../downloader/presentation/bloc/download_bloc.dart';
import '../../../downloader/presentation/bloc/download_event.dart';
import '../../../music_player/presentation/bloc/music_player_cubit.dart';

/// Full-page settings screen opened from the top gear icon in VYRO.
class SettingsScreen extends StatelessWidget {
  final ThemeMode currentThemeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  const SettingsScreen({
    super.key,
    required this.currentThemeMode,
    required this.onThemeModeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final isTv = VyroDevice.isTv;
    final body = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: SettingsTab(
          currentThemeMode: currentThemeMode,
          onThemeModeChanged: onThemeModeChanged,
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Ajustes',
          style: VyroTypography.headingMedium.copyWith(
            color: tokens.textPrimary,
          ),
        ),
      ),
      body: SafeArea(
        // TV: overscan-safe margins and ten-foot text (+15%). No-op elsewhere.
        child: isTv
            ? Builder(
                builder: (context) => Padding(
                  padding: VyroDevice.tvSafeInsets(context),
                  child: MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: const TextScaler.linear(1.15),
                    ),
                    child: body,
                  ),
                ),
              )
            : body,
      ),
    );
  }
}

/// VYRO Settings view — appearance (Dark / AMOLED / Light), installed media players,
/// share behavior, download folders, quality defaults, and queue controls.
class SettingsTab extends StatefulWidget {
  final ThemeMode currentThemeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  const SettingsTab({
    super.key,
    required this.currentThemeMode,
    required this.onThemeModeChanged,
  });

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  late bool _amoledDark;
  late bool _reduceAnimations;

  late VideoQuality _defaultQuality;
  late VideoFormatPreference _defaultVideoFormat;
  late MediaType _defaultMediaType;
  late ShareBehavior _shareBehavior;
  late bool _autoCloseShareModal;
  late AudioFileFormat _audioFormat;
  late DuplicateFilePolicy _duplicatePolicy;
  late bool _includeAuthor;
  late bool _scanMediaLibrary;
  late bool _wifiOnly;
  late int _maxConcurrency;
  late bool _saveHistory;

  late ShazamApiProvider _shazamProvider;
  String? _shazamApiKey;
  String? _shazamProxyUrl;

  late StreamingAudioQuality _streamingQuality;
  late int _musicCacheLimitMb;

  String? _audioPlayerName;
  String? _videoPlayerName;

  String _audioDownloadPath = '';
  String _videoDownloadPath = '';
  bool _hasCustomAudioPath = false;
  bool _hasCustomVideoPath = false;

  bool _storagePermissionGranted = false;
  bool _batteryOptimizationIgnored = false;
  String _appVersion = '3.6.0+38';
  String _deviceAbi = 'universal';
  bool _autoCheckUpdates = true;
  bool _isCheckingUpdates = false;
  VyroUpdateCheckResult? _updateResult;

  @override
  void initState() {
    super.initState();
    _loadSettingsValues();
    _updateResult = AppUpdateService.instance.latestCheckNotifier.value;
    SettingsService.instance.changesNotifier.addListener(_onSettingsChanged);
    AppUpdateService.instance.latestCheckNotifier.addListener(_onUpdateStateChanged);
    _loadPathsAndSystemStatus();
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    setState(() {
      _loadSettingsValues();
    });
  }

  void _onUpdateStateChanged() {
    if (!mounted) return;
    setState(() {
      _updateResult = AppUpdateService.instance.latestCheckNotifier.value;
    });
  }

  @override
  void dispose() {
    SettingsService.instance.changesNotifier.removeListener(_onSettingsChanged);
    AppUpdateService.instance.latestCheckNotifier.removeListener(_onUpdateStateChanged);
    super.dispose();
  }

  void _loadSettingsValues() {
    final s = SettingsService.instance;
    _amoledDark = s.getAmoledDark();
    _reduceAnimations = s.getReduceAnimations();
    _audioPlayerName = s.getAudioPlayerName();
    _videoPlayerName = s.getVideoPlayerName();

    _defaultQuality = s.getDefaultQuality();
    _defaultVideoFormat = s.getDefaultVideoFormat();
    _defaultMediaType = s.getDefaultMediaType();
    _shareBehavior = s.getShareBehavior();
    _autoCloseShareModal = s.getAutoCloseShareModal();
    _audioFormat = s.getAudioFormat();
    _duplicatePolicy = s.getDuplicatePolicy();
    _includeAuthor = s.getIncludeAuthorInFilename();
    _scanMediaLibrary = s.getScanMediaLibrary();
    _wifiOnly = s.getWifiOnly();
    _maxConcurrency = s.getMaxConcurrentDownloads();
    _saveHistory = s.getSaveDownloadHistory();

    _shazamProvider = s.getShazamProvider();
    _shazamApiKey = s.getEffectiveShazamApiKey();
    _shazamProxyUrl = s.getShazamProxyUrl();
    _streamingQuality = s.getStreamingQuality();
    _musicCacheLimitMb = s.getMusicCacheLimitMb();
    _autoCheckUpdates = s.getAutoCheckUpdates();
  }

  MusicPlayerCubit? _tryReadPlayerCubit() {
    try {
      return context.read<MusicPlayerCubit>();
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickStreamingQuality() async {
    final tokens = VyroThemeTokens.of(context);
    final selected = await showDialog<StreamingAudioQuality>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'Calidad de streaming YT Music',
          style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
        ),
        children: StreamingAudioQuality.values.map((q) {
          final isSelected = q == _streamingQuality;
          return ListTile(
            autofocus: VyroDevice.isTv && isSelected,
            minTileHeight: VyroDevice.isTv ? 56 : null,
            leading: Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: isSelected ? tokens.primary : tokens.textSecondary,
            ),
            title: Text(
              q.label,
              style: VyroTypography.bodyMedium.copyWith(
                color: isSelected ? tokens.primary : tokens.textPrimary,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
            onTap: () => Navigator.of(ctx).pop(q),
          );
        }).toList(),
      ),
    );
    if (selected != null) {
      await SettingsService.instance.setStreamingQuality(selected);
    }
  }

  Future<void> _pickMusicCacheLimit() async {
    final tokens = VyroThemeTokens.of(context);
    const options = [250, 500, 1024, 2048];
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'Límite de caché offline',
          style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
        ),
        children: options.map((mb) {
          final isSelected = mb == _musicCacheLimitMb;
          final label = mb >= 1024 ? '${mb ~/ 1024} GB' : '$mb MB';
          return ListTile(
            autofocus: VyroDevice.isTv && isSelected,
            minTileHeight: VyroDevice.isTv ? 56 : null,
            leading: Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: isSelected ? tokens.primary : tokens.textSecondary,
            ),
            title: Text(
              label,
              style: VyroTypography.bodyMedium.copyWith(
                color: isSelected ? tokens.primary : tokens.textPrimary,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
            onTap: () => Navigator.of(ctx).pop(mb),
          );
        }).toList(),
      ),
    );
    if (selected != null) {
      final cubit = _tryReadPlayerCubit();
      if (cubit != null) {
        await cubit.setCacheLimitMb(selected);
      } else {
        await SettingsService.instance.setMusicCacheLimitMb(selected);
      }
    }
  }

  Future<void> _confirmClearMusicCache() async {
    final tokens = VyroThemeTokens.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'Vaciar caché offline',
          style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
        ),
        content: Text(
          'Se eliminará la música guardada automáticamente al reproducir en streaming. Tus descargas permanentes no se tocarán.',
          style: VyroTypography.bodyMedium.copyWith(color: tokens.textSecondary),
        ),
        actions: [
          TextButton(
            autofocus: VyroDevice.isTv,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Vaciar', style: TextStyle(color: tokens.error)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final cubit = _tryReadPlayerCubit();
      if (cubit != null) {
        await cubit.clearMusicCache();
      } else {
        await SettingsService.instance.clearCachedYtMusicTracks();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Caché de música offline limpiada'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _loadPathsAndSystemStatus() async {
    try {
      final results = await Future.wait<dynamic>([
        StorageService.instance.getDownloadDirectory(MediaType.audio),
        StorageService.instance.getDownloadDirectory(MediaType.video),
        PermissionService.instance.hasStoragePermission(),
        PermissionService.instance.isBatteryOptimizationIgnored(),
        NativePlatformService.instance.getAppVersion(),
        NativePlatformService.instance.getSupportedAbis(),
      ]);

      if (!mounted) return;
      final abis = (results[5] as List<String>);
      setState(() {
        _audioDownloadPath = (results[0] as Directory).path;
        _videoDownloadPath = (results[1] as Directory).path;
        _hasCustomAudioPath =
            SettingsService.instance.getAudioDownloadPath() != null;
        _hasCustomVideoPath =
            SettingsService.instance.getVideoDownloadPath() != null;
        _storagePermissionGranted = results[2] as bool;
        _batteryOptimizationIgnored = results[3] as bool;
        _appVersion = results[4] as String;
        _deviceAbi = AppUpdateService.primaryAbiLabel(abis);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (_audioDownloadPath.isEmpty) _audioDownloadPath = 'No disponible';
        if (_videoDownloadPath.isEmpty) _videoDownloadPath = 'No disponible';
      });
    }
  }

  Future<void> _handleCheckUpdatesManually() async {
    if (_isCheckingUpdates) return;
    setState(() => _isCheckingUpdates = true);
    final result = await AppUpdateService.instance.checkForUpdates(
      ignoreSkipped: true,
    );
    if (!mounted) return;
    setState(() {
      _isCheckingUpdates = false;
      _updateResult = result;
    });

    final release = result.release;
    if (result.hasUpdate && release != null) {
      await showVyroUpdateDialog(
        context,
        release: release,
        currentVersion: result.currentVersion,
        deviceAbi: result.deviceAbi,
        allowSkipVersion: true,
        changelog: result.changelog,
        channel: result.channel,
      );
      return;
    }

    final msg = result.status == VyroUpdateCheckStatus.upToDate
        ? 'Ya tienes la última versión (v${AppUpdateService.normalizeVersion(result.currentVersion)}).'
        : (result.errorMessage ?? 'No se pudo comprobar en GitHub Releases.');
    final notesReleases = result.changelog.isNotEmpty
        ? result.changelog
        : [?release];
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        action: result.status == VyroUpdateCheckStatus.upToDate &&
                notesReleases.isNotEmpty
            ? SnackBarAction(
                label: 'Novedades',
                onPressed: () => showVyroChangelogDialog(
                  context,
                  releases: notesReleases.take(1).toList(),
                  channel: result.channel,
                ),
              )
            : null,
      ),
    );
  }

  Future<void> _openAvailableUpdateDialog() async {
    final release = _updateResult?.release;
    if (release == null) {
      await _handleCheckUpdatesManually();
      return;
    }
    await showVyroUpdateDialog(
      context,
      release: release,
      currentVersion: _appVersion,
      deviceAbi: _deviceAbi,
      allowSkipVersion: true,
      changelog: _updateResult?.changelog ?? const [],
      channel: _updateResult?.channel,
    );
  }

  Widget _buildUpdateStatusBadge(VyroThemeTokens tokens) {
    final result = _updateResult;
    late final String label;
    late final Color color;
    if (_isCheckingUpdates) {
      label = 'Buscando...';
      color = tokens.primary;
    } else if (result?.isNewerReleasePresent == true) {
      label = 'Nueva v${result!.release!.version}';
      color = tokens.primary;
    } else if (result?.status == VyroUpdateCheckStatus.upToDate) {
      label = 'Al día';
      color = tokens.audio;
    } else if (result?.status == VyroUpdateCheckStatus.error) {
      label = 'Sin comprobar';
      color = tokens.warning;
    } else {
      label = 'v${AppUpdateService.normalizeVersion(_appVersion)}';
      color = tokens.textSecondary;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: VyroTypography.metricSmall.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  String _buildUpdateActionSubtitle() {
    final result = _updateResult;
    if (_isCheckingUpdates) {
      return 'Consultando GitHub Releases...';
    }
    if (result?.isNewerReleasePresent == true) {
      final release = result!.release!;
      final asset = release.recommendedAsset;
      final sizeLabel = (asset != null && asset.sizeBytes > 0)
          ? ' · ${Formatters.formatBytes(asset.sizeBytes)}'
          : '';
      final skippedNote = result.status == VyroUpdateCheckStatus.skippedByUser
          ? ' (omitida antes)'
          : '';
      return 'Disponible v${release.version}$sizeLabel$skippedNote · Toca para descargar o decidir';
    }
    if (result?.status == VyroUpdateCheckStatus.upToDate) {
      return 'Estás en la última versión oficial de GitHub.';
    }
    if (result?.status == VyroUpdateCheckStatus.error) {
      return result!.errorMessage ?? 'Error al consultar GitHub. Toca para reintentar.';
    }
    return 'Comprueba si hay una nueva compilación en GitHub Releases.';
  }

  Future<void> _onThemeModeChanged(ThemeMode? mode) async {
    if (mode == null) return;
    await SettingsService.instance.setThemeMode(mode);
    widget.onThemeModeChanged(mode);
  }

  Future<void> _editShazamApiKey() async {
    final tokens = VyroThemeTokens.of(context);
    final controller = TextEditingController(
      text: SettingsService.instance.getStoredShazamApiKey() ?? '',
    );
    bool obscure = true;

    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: tokens.surface,
              title: Text(
                'API Key de RapidAPI',
                style: VyroTypography.headingSmall
                    .copyWith(color: tokens.textPrimary),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ingresa tu X-RapidAPI-Key gratuita de ShazamAPI en RapidAPI. Nunca se expone en el código fuente.',
                    style: VyroTypography.bodySmall
                        .copyWith(color: tokens.textSecondary, height: 1.4),
                  ),
                  const SizedBox(height: VyroDimensions.space3),
                  TextField(
                    controller: controller,
                    obscureText: obscure,
                    style: VyroTypography.bodyMedium
                        .copyWith(color: tokens.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'X-RapidAPI-Key',
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
                          color: tokens.textSecondary,
                        ),
                        onPressed: () =>
                            setDialogState(() => obscure = !obscure),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                if (SettingsService.instance.getStoredShazamApiKey() != null)
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(''),
                    child: Text('Eliminar',
                        style: TextStyle(color: tokens.error)),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text('Cancelar',
                      style: TextStyle(color: tokens.textSecondary)),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(ctx).pop(controller.text.trim()),
                  child: const Text('Guardar'),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();
    if (saved != null) {
      await SettingsService.instance.setShazamApiKey(saved);
    }
  }

  Future<void> _editShazamProxyUrl() async {
    final tokens = VyroThemeTokens.of(context);
    final controller = TextEditingController(
      text: SettingsService.instance.getShazamProxyUrl() ?? '',
    );

    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: tokens.surface,
          title: Text(
            'URL de Proxy / Backend',
            style:
                VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Si alojaste tu propio servidor para ocultar la RapidAPI Key, ingresa la URL del endpoint POST (multipart field "audio").',
                style: VyroTypography.bodySmall
                    .copyWith(color: tokens.textSecondary, height: 1.4),
              ),
              const SizedBox(height: VyroDimensions.space3),
              TextField(
                controller: controller,
                keyboardType: TextInputType.url,
                style:
                    VyroTypography.bodyMedium.copyWith(color: tokens.textPrimary),
                decoration: const InputDecoration(
                  hintText: 'https://tu-servidor.com/recognize',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Cancelar',
                  style: TextStyle(color: tokens.textSecondary)),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    );

    controller.dispose();
    if (saved != null) {
      await SettingsService.instance.setShazamProxyUrl(saved);
    }
  }

  Future<void> _pickMediaPlayer(MediaType mediaType) async {
    final tokens = VyroThemeTokens.of(context);
    final isAudio = mediaType == MediaType.audio;
    final currentPkg = isAudio
        ? SettingsService.instance.getAudioPlayerPackage()
        : SettingsService.instance.getVideoPlayerPackage();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return _PlayerPickerSheet(
          mediaType: mediaType,
          selectedPackage: currentPkg,
          onSelect: (pkg, name) async {
            if (isAudio) {
              await SettingsService.instance.setAudioPlayer(
                packageName: pkg,
                appName: name,
              );
            } else {
              await SettingsService.instance.setVideoPlayer(
                packageName: pkg,
                appName: name,
              );
            }
            if (ctx.mounted) Navigator.pop(ctx);
            if (mounted) {
              _showSnack(
                name == null
                    ? 'Reproductor restablecido a sistema'
                    : 'Reproductor elegido: $name',
              );
            }
          },
        );
      },
    );
  }

  Future<void> _pickFolderFor(MediaType mediaType) async {
    if (Platform.isAndroid &&
        !await PermissionService.instance.hasManageExternalStorage()) {
      if (!mounted) return;
      final shouldRequest = await _showStoragePermissionPrompt();
      if (shouldRequest == true) {
        await PermissionService.instance.requestManageExternalStorage();
      }
    }

    final picked = await NativePlatformService.instance.pickDirectory();
    if (picked == null || picked.isEmpty) return;

    final writable =
        await StorageService.instance.isDirectoryWritable(picked);
    if (!writable) {
      if (!mounted) return;
      _showSnack(
        'No se pudo escribir en esa carpeta. Concede "Acceso a todos los archivos" o elige otra carpeta.',
        isError: true,
      );
      return;
    }

    if (mediaType == MediaType.audio) {
      await SettingsService.instance.setAudioDownloadPath(picked);
    } else {
      await SettingsService.instance.setVideoDownloadPath(picked);
    }

    await BackgroundService.instance.notifySettingsUpdated();
    await _loadPathsAndSystemStatus();

    if (mounted) {
      _showSnack(
        mediaType == MediaType.audio
            ? 'Carpeta de audio actualizada'
            : 'Carpeta de video actualizada',
      );
    }
  }

  Future<void> _resetFolderFor(MediaType mediaType) async {
    if (mediaType == MediaType.audio) {
      await SettingsService.instance.setAudioDownloadPath(null);
    } else {
      await SettingsService.instance.setVideoDownloadPath(null);
    }
    await BackgroundService.instance.notifySettingsUpdated();
    await _loadPathsAndSystemStatus();
    if (mounted) {
      _showSnack('Carpeta predeterminada restaurada');
    }
  }

  Future<bool?> _showStoragePermissionPrompt() {
    final tokens = VyroThemeTokens.of(context);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Permiso de almacenamiento',
          style: VyroTypography.headingSmall
              .copyWith(color: tokens.textPrimary),
        ),
        content: Text(
          'Para guardar archivos MP3 y MP4 en carpetas personalizadas (como Music o Movies) en Android 11+, conviene activar "Acceso a todos los archivos".',
          style: VyroTypography.bodyMedium.copyWith(
            color: tokens.textSecondary,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Omitir'),
          ),
          ElevatedButton(
            autofocus: VyroDevice.isTv,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(140, 44),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Conceder acceso'),
          ),
        ],
      ),
    );
  }

  void _showSnack(String message, {bool isError = false}) {
    final tokens = VyroThemeTokens.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: VyroTypography.bodyMedium.copyWith(
            color: isError ? tokens.error : tokens.textPrimary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: VyroDimensions.space5,
        vertical: VyroDimensions.space5,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ajustes',
            style: VyroTypography.headingLarge
                .copyWith(color: tokens.textPrimary),
          ),
          const SizedBox(height: VyroDimensions.space1),
          Text(
            'Personaliza ${AppConstants.appName}, colores, reproductor y descargas.',
            style:
                VyroTypography.bodyMedium.copyWith(color: tokens.textSecondary),
          ),
          const SizedBox(height: 28),

          // ── Apariencia (estilo Musicolet: Tema + AMOLED + Color + Logo) ──
          const _SectionHeader(label: 'Apariencia'),
          const SizedBox(height: VyroDimensions.space2),
          VyroCard(
            backgroundColor: tokens.surface,
            borderColor: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            child: Column(
              children: [
                _DropdownRow<ThemeMode>(
                  icon: tokens.isDark
                      ? Icons.dark_mode_rounded
                      : Icons.light_mode_rounded,
                  iconColor: tokens.primary,
                  title: 'Tema de la app',
                  subtitle: 'Claro, oscuro o automático del sistema',
                  value: widget.currentThemeMode,
                  items: const [
                    DropdownMenuItem(
                        value: ThemeMode.system, child: Text('Sistema')),
                    DropdownMenuItem(
                        value: ThemeMode.dark, child: Text('Oscuro')),
                    DropdownMenuItem(
                        value: ThemeMode.light, child: Text('Claro')),
                  ],
                  onChanged: _onThemeModeChanged,
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  secondary: _IconBadge(
                    icon: Icons.contrast_rounded,
                    color: tokens.primary,
                  ),
                  title: Text(
                    'Negro puro (AMOLED)',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    'Fondo #000000 en modo oscuro para ahorrar batería',
                    style: VyroTypography.bodySmall
                        .copyWith(color: tokens.textSecondary),
                  ),
                  value: _amoledDark,
                  onChanged: (val) async {
                    await SettingsService.instance.setAmoledDark(val);
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  secondary: _IconBadge(
                    icon: Icons.speed_rounded,
                    color: tokens.primary,
                  ),
                  title: Text(
                    'Reducir animaciones',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    'Transiciones instantáneas y más ligeras',
                    style: VyroTypography.bodySmall
                        .copyWith(color: tokens.textSecondary),
                  ),
                  value: _reduceAnimations,
                  onChanged: (val) async {
                    await SettingsService.instance.setReduceAnimations(val);
                  },
                ),
              ],
            ),
          ),

          if (Platform.isAndroid) ...[
            const SizedBox(height: 28),

            // ── Reproductor predeterminado (apps instaladas) ──────────────────
            const _SectionHeader(label: 'Reproductor predeterminado'),
          const SizedBox(height: VyroDimensions.space2),
          VyroCard(
            backgroundColor: tokens.surface,
            borderColor: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  leading: _IconBadge(
                    icon: Icons.headphones_rounded,
                    color: tokens.audio,
                  ),
                  title: Text(
                    'Reproductor de Audio',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    _audioPlayerName ?? 'Predeterminado del sistema',
                    style: VyroTypography.bodySmall.copyWith(
                      color: _audioPlayerName != null
                          ? tokens.primary
                          : tokens.textSecondary,
                      fontWeight: _audioPlayerName != null
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    size: VyroDimensions.smallIconSize,
                    color: tokens.textSecondary,
                  ),
                  onTap: () => _pickMediaPlayer(MediaType.audio),
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  leading: _IconBadge(
                    icon: Icons.smart_display_rounded,
                    color: tokens.video,
                  ),
                  title: Text(
                    'Reproductor de Video',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    _videoPlayerName ?? 'Predeterminado del sistema',
                    style: VyroTypography.bodySmall.copyWith(
                      color: _videoPlayerName != null
                          ? tokens.primary
                          : tokens.textSecondary,
                      fontWeight: _videoPlayerName != null
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    size: VyroDimensions.smallIconSize,
                    color: tokens.textSecondary,
                  ),
                  onTap: () => _pickMediaPlayer(MediaType.video),
                ),
              ],
            ),
          ),
          ],

          if (Platform.isAndroid) ...[
            const SizedBox(height: 28),

            // ── Al compartir enlace ────────────────────────────────────────────
            const _SectionHeader(label: 'Al compartir enlace'),
          const SizedBox(height: VyroDimensions.space2),
          VyroCard(
            backgroundColor: tokens.surface,
            borderColor: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            child: Column(
              children: [
                _DropdownRow<ShareBehavior>(
                  icon: Icons.bolt_rounded,
                  iconColor: tokens.primary,
                  title: 'Acción al compartir',
                  subtitle: 'Cómo responde VYRO desde YouTube u otra app',
                  value: _shareBehavior,
                  items: const [
                    DropdownMenuItem(
                        value: ShareBehavior.modal,
                        child: Text('Modal rápido')),
                    DropdownMenuItem(
                        value: ShareBehavior.autoDownload,
                        child: Text('Auto-descarga')),
                    DropdownMenuItem(
                        value: ShareBehavior.openApp, child: Text('Abrir app')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    await SettingsService.instance.setShareBehavior(val);
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                _DropdownRow<MediaType>(
                  icon: Icons.audiotrack_rounded,
                  iconColor: tokens.audio,
                  title: 'Formato predeterminado',
                  subtitle: 'Preseleccionado al abrir o compartir',
                  value: _defaultMediaType,
                  items: const [
                    DropdownMenuItem(
                        value: MediaType.audio, child: Text('Solo Audio')),
                    DropdownMenuItem(
                        value: MediaType.video, child: Text('Video')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    await SettingsService.instance.setDefaultMediaType(val);
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  secondary: _IconBadge(
                    icon: Icons.exit_to_app_rounded,
                    color: tokens.audio,
                  ),
                  title: Text(
                    'Cerrar modal al descargar',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    'Volver automáticamente a YouTube al iniciar',
                    style: VyroTypography.bodySmall
                        .copyWith(color: tokens.textSecondary),
                  ),
                  value: _autoCloseShareModal,
                  onChanged: (val) async {
                    await SettingsService.instance.setAutoCloseShareModal(val);
                  },
                ),
              ],
            ),
          ),
          ],

          const SizedBox(height: 28),

          // ── Carpetas de descarga ───────────────────────────────────────────
          const _SectionHeader(label: 'Carpetas de descarga'),
          const SizedBox(height: VyroDimensions.space2),
          VyroCard(
            backgroundColor: tokens.surface,
            borderColor: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            child: Column(
              children: [
                _FolderTile(
                  icon: Icons.music_note_rounded,
                  iconColor: tokens.audio,
                  title: 'Carpeta de Audio (${_audioFormat.shortLabel})',
                  path: _audioDownloadPath,
                  hasCustomPath: _hasCustomAudioPath,
                  onPick: () => _pickFolderFor(MediaType.audio),
                  onReset: _hasCustomAudioPath
                      ? () => _resetFolderFor(MediaType.audio)
                      : null,
                  onOpen: () => NativePlatformService.instance
                      .openFolder(_audioDownloadPath),
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                _FolderTile(
                  icon: Icons.videocam_rounded,
                  iconColor: tokens.video,
                  title: 'Carpeta de Video (MP4 / WEBM)',
                  path: _videoDownloadPath,
                  hasCustomPath: _hasCustomVideoPath,
                  onPick: () => _pickFolderFor(MediaType.video),
                  onReset: _hasCustomVideoPath
                      ? () => _resetFolderFor(MediaType.video)
                      : null,
                  onOpen: () => NativePlatformService.instance
                      .openFolder(_videoDownloadPath),
                ),
              ],
            ),
          ),

          const SizedBox(height: 28),

          // ── Descargas y archivos ───────────────────────────────────────────
          const _SectionHeader(label: 'Descargas y archivos'),
          const SizedBox(height: VyroDimensions.space2),
          VyroCard(
            backgroundColor: tokens.surface,
            borderColor: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            child: Column(
              children: [
                _DropdownRow<VideoQuality>(
                  icon: Icons.high_quality_rounded,
                  iconColor: tokens.video,
                  title: 'Calidad de video',
                  subtitle: 'Resolución predeterminada al descargar',
                  value: _defaultQuality,
                  items: const [
                    DropdownMenuItem(
                        value: VideoQuality.best, child: Text('Mejor')),
                    DropdownMenuItem(
                        value: VideoQuality.p2160, child: Text('4K · 2160p')),
                    DropdownMenuItem(
                        value: VideoQuality.p1440, child: Text('2K · 1440p')),
                    DropdownMenuItem(
                        value: VideoQuality.p1080, child: Text('1080p')),
                    DropdownMenuItem(
                        value: VideoQuality.p720, child: Text('720p')),
                    DropdownMenuItem(
                        value: VideoQuality.p480, child: Text('480p')),
                    DropdownMenuItem(
                        value: VideoQuality.p360, child: Text('360p')),
                    DropdownMenuItem(
                        value: VideoQuality.p240, child: Text('240p')),
                    DropdownMenuItem(
                        value: VideoQuality.p144, child: Text('144p')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    await SettingsService.instance.setDefaultQuality(val);
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                _DropdownRow<VideoFormatPreference>(
                  icon: Icons.video_settings_rounded,
                  iconColor: tokens.video,
                  title: 'Formato de video',
                  subtitle: 'MP4 más compatible o WEBM (VP9 + Opus)',
                  value: _defaultVideoFormat,
                  items: const [
                    DropdownMenuItem(
                        value: VideoFormatPreference.auto, child: Text('Auto')),
                    DropdownMenuItem(
                        value: VideoFormatPreference.mp4, child: Text('MP4')),
                    DropdownMenuItem(
                        value: VideoFormatPreference.webm, child: Text('WEBM')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    await SettingsService.instance.setDefaultVideoFormat(val);
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                _DropdownRow<AudioFileFormat>(
                  icon: Icons.library_music_rounded,
                  iconColor: tokens.audio,
                  title: 'Formato de audio',
                  subtitle: 'MP3 universal, M4A nativo u OPUS WebM',
                  value: _audioFormat,
                  items: const [
                    DropdownMenuItem(
                        value: AudioFileFormat.mp3, child: Text('MP3')),
                    DropdownMenuItem(
                        value: AudioFileFormat.m4a, child: Text('M4A (AAC)')),
                    DropdownMenuItem(
                        value: AudioFileFormat.webm, child: Text('OPUS (WebM)')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    await SettingsService.instance.setAudioFormat(val);
                    await BackgroundService.instance.notifySettingsUpdated();
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                _DropdownRow<int>(
                  icon: Icons.sync_alt_rounded,
                  iconColor: tokens.primary,
                  title: 'Descargas simultáneas',
                  subtitle: 'Límite máximo activo al mismo tiempo',
                  value: _maxConcurrency,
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
                    await SettingsService.instance
                        .setMaxConcurrentDownloads(val);
                    bloc?.add(UpdateConcurrencyLimitEvent(val));
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                _DropdownRow<DuplicateFilePolicy>(
                  icon: Icons.file_copy_outlined,
                  iconColor: tokens.warning,
                  title: 'Si el archivo existe',
                  subtitle: 'Acción cuando el nombre ya está en la carpeta',
                  value: _duplicatePolicy,
                  items: const [
                    DropdownMenuItem(
                        value: DuplicateFilePolicy.rename,
                        child: Text('Renombrar (1)')),
                    DropdownMenuItem(
                        value: DuplicateFilePolicy.overwrite,
                        child: Text('Sobrescribir')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    await SettingsService.instance.setDuplicatePolicy(val);
                    await BackgroundService.instance.notifySettingsUpdated();
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  secondary: _IconBadge(
                    icon: Icons.person_outline_rounded,
                    color: tokens.primary,
                  ),
                  title: Text(
                    'Incluir autor en nombre',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    'Guardar como "Canal - Título"',
                    style: VyroTypography.bodySmall
                        .copyWith(color: tokens.textSecondary),
                  ),
                  value: _includeAuthor,
                  onChanged: (val) async {
                    await SettingsService.instance
                        .setIncludeAuthorInFilename(val);
                    await BackgroundService.instance.notifySettingsUpdated();
                  },
                ),
                if (Platform.isAndroid) ...[
                  Divider(
                      height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                  SwitchListTile.adaptive(
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: VyroDimensions.space4, vertical: 4),
                    secondary: _IconBadge(
                      icon: Icons.perm_media_outlined,
                      color: tokens.audio,
                    ),
                    title: Text(
                      'Indexar en Galería y Música',
                      style: VyroTypography.label
                          .copyWith(fontSize: 15, color: tokens.textPrimary),
                    ),
                    subtitle: Text(
                      'Mostrar al instante en reproductores del sistema',
                      style: VyroTypography.bodySmall
                          .copyWith(color: tokens.textSecondary),
                    ),
                    value: _scanMediaLibrary,
                    onChanged: (val) async {
                      await SettingsService.instance.setScanMediaLibrary(val);
                      await BackgroundService.instance.notifySettingsUpdated();
                    },
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 28),

          // ── Red y sistema ──────────────────────────────────────────────────
          const _SectionHeader(label: 'Red y sistema'),
          const SizedBox(height: VyroDimensions.space2),
          VyroCard(
            backgroundColor: tokens.surface,
            borderColor: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  secondary: _IconBadge(
                    icon: Icons.wifi_rounded,
                    color: tokens.video,
                  ),
                  title: Text(
                    'Solo descargar con Wi-Fi',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    'Pausa descargas si estás usando datos móviles',
                    style: VyroTypography.bodySmall
                        .copyWith(color: tokens.textSecondary),
                  ),
                  value: _wifiOnly,
                  onChanged: (val) async {
                    await SettingsService.instance.setWifiOnly(val);
                    await BackgroundService.instance.notifySettingsUpdated();
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  secondary: _IconBadge(
                    icon: Icons.history_rounded,
                    color: tokens.primary,
                  ),
                  title: Text(
                    'Conservar historial',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    'Mantener descargas completadas al reiniciar',
                    style: VyroTypography.bodySmall
                        .copyWith(color: tokens.textSecondary),
                  ),
                  value: _saveHistory,
                  onChanged: (val) async {
                    await SettingsService.instance.setSaveDownloadHistory(val);
                    await BackgroundService.instance.notifySettingsUpdated();
                  },
                ),
                if (Platform.isAndroid) ...[
                  Divider(
                      height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: VyroDimensions.space4, vertical: 4),
                    leading: _IconBadge(
                      icon: _storagePermissionGranted
                          ? Icons.verified_user_rounded
                          : Icons.folder_off_rounded,
                      color: _storagePermissionGranted
                          ? tokens.audio
                          : tokens.warning,
                    ),
                    title: Text(
                      'Permiso de almacenamiento',
                      style: VyroTypography.label
                          .copyWith(fontSize: 15, color: tokens.textPrimary),
                    ),
                    subtitle: Text(
                      _storagePermissionGranted
                          ? 'Concedido · Lectura y escritura lista'
                          : 'Toca para conceder acceso a carpetas',
                      style: VyroTypography.bodySmall.copyWith(
                        color: _storagePermissionGranted
                            ? tokens.audio
                            : tokens.warning,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: VyroDimensions.smallIconSize,
                      color: tokens.textSecondary,
                    ),
                    onTap: () async {
                      await PermissionService.instance
                          .requestManageExternalStorage();
                      await PermissionService.instance
                          .requestStoragePermission();
                      await _loadPathsAndSystemStatus();
                    },
                  ),
                  Divider(
                      height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: VyroDimensions.space4, vertical: 4),
                    leading: _IconBadge(
                      icon: Icons.battery_saver_rounded,
                      color: _batteryOptimizationIgnored
                          ? tokens.audio
                          : tokens.warning,
                    ),
                    title: Text(
                      'Segundo plano (Batería)',
                      style: VyroTypography.label
                          .copyWith(fontSize: 15, color: tokens.textPrimary),
                    ),
                    subtitle: Text(
                      _batteryOptimizationIgnored
                          ? 'Sin restricciones · Descargas largas protegidas'
                          : 'Toca para evitar cierres en segundo plano',
                      style: VyroTypography.bodySmall.copyWith(
                        color: _batteryOptimizationIgnored
                            ? tokens.audio
                            : tokens.warning,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: VyroDimensions.smallIconSize,
                      color: tokens.textSecondary,
                    ),
                    onTap: () async {
                      await PermissionService.instance
                          .requestIgnoreBatteryOptimization();
                      await _loadPathsAndSystemStatus();
                    },
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 28),

          // ── Reconocimiento Musical (Shazam) ─────────────────────────────────
          const _SectionHeader(label: 'Reconocimiento Musical (Shazam)'),
          const SizedBox(height: VyroDimensions.space2),
          VyroCard(
            backgroundColor: tokens.surface,
            borderColor: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            child: Column(
              children: [
                if (SettingsService.instance.hasCompileTimeShazamProxy) ...[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: VyroDimensions.space4, vertical: 4),
                    leading: _IconBadge(
                      icon: Icons.graphic_eq_rounded,
                      color: tokens.audio,
                    ),
                    title: Text(
                      'Reconocimiento musical',
                      style: VyroTypography.label
                          .copyWith(fontSize: 15, color: tokens.textPrimary),
                    ),
                    subtitle: Text(
                      'Integrado y listo para identificar canciones',
                      style: VyroTypography.bodySmall
                          .copyWith(color: tokens.audio),
                    ),
                  ),
                ] else ...[
                  _DropdownRow<ShazamApiProvider>(
                    icon: Icons.graphic_eq_rounded,
                    iconColor: tokens.primary,
                    title: 'Motor ShazamAPI',
                    subtitle: _shazamProvider.subtitle,
                    value: _shazamProvider,
                    items: ShazamApiProvider.values
                        .map(
                          (p) => DropdownMenuItem(
                            value: p,
                            child: Text(p.label),
                          ),
                        )
                        .toList(),
                    onChanged: (val) async {
                      if (val == null) return;
                      await SettingsService.instance.setShazamProvider(val);
                    },
                  ),
                  Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: tokens.divider),
                  if (_shazamProvider == ShazamApiProvider.customProxy)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: VyroDimensions.space4, vertical: 4),
                      leading: _IconBadge(
                        icon: Icons.dns_rounded,
                        color: (_shazamProxyUrl != null &&
                                _shazamProxyUrl!.isNotEmpty)
                            ? tokens.audio
                            : tokens.warning,
                      ),
                      title: Text(
                        'URL del Proxy / Backend',
                        style: VyroTypography.label
                            .copyWith(fontSize: 15, color: tokens.textPrimary),
                      ),
                      subtitle: Text(
                        (_shazamProxyUrl != null && _shazamProxyUrl!.isNotEmpty)
                            ? _shazamProxyUrl!
                            : 'Toca para configurar tu endpoint seguro',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.bodySmall.copyWith(
                          color: (_shazamProxyUrl != null &&
                                  _shazamProxyUrl!.isNotEmpty)
                              ? tokens.audio
                              : tokens.warning,
                        ),
                      ),
                      trailing: Icon(
                        Icons.edit_outlined,
                        size: VyroDimensions.smallIconSize,
                        color: tokens.primary,
                      ),
                      onTap: _editShazamProxyUrl,
                    )
                  else
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: VyroDimensions.space4, vertical: 4),
                      leading: _IconBadge(
                        icon: Icons.vpn_key_rounded,
                        color: (_shazamApiKey != null &&
                                _shazamApiKey!.isNotEmpty)
                            ? tokens.audio
                            : tokens.warning,
                      ),
                      title: Text(
                        'RapidAPI Key (ShazamAPI)',
                        style: VyroTypography.label
                            .copyWith(fontSize: 15, color: tokens.textPrimary),
                      ),
                      subtitle: Text(
                        SettingsService.instance.hasCompileTimeShazamKey
                            ? 'Configurada en compilación (--dart-define)'
                            : (_shazamApiKey != null &&
                                    _shazamApiKey!.isNotEmpty)
                                ? 'Configurada · ••••${_shazamApiKey!.length > 4 ? _shazamApiKey!.substring(_shazamApiKey!.length - 4) : ''}'
                                : 'Sin configurar · Toca para pegar tu clave gratuita',
                        style: VyroTypography.bodySmall.copyWith(
                          color: (_shazamApiKey != null &&
                                  _shazamApiKey!.isNotEmpty)
                              ? tokens.audio
                              : tokens.warning,
                        ),
                      ),
                      trailing: Icon(
                        Icons.edit_outlined,
                        size: VyroDimensions.smallIconSize,
                        color: tokens.primary,
                      ),
                      onTap: SettingsService.instance.hasCompileTimeShazamKey
                          ? null
                          : _editShazamApiKey,
                    ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 28),

          // ── Offline Music Cache & Streaming ─────────────────────────────────
          const _SectionHeader(label: 'Música Offline y Caché'),
          const SizedBox(height: VyroDimensions.space2),
          VyroCard(
            backgroundColor: tokens.surface,
            borderColor: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            child: Builder(
              builder: (ctx) {
                final playerCubit = _tryReadPlayerCubit();
                final cacheBytes = playerCubit?.state.cacheSizeBytes ?? 0;
                final cacheCount = playerCubit?.state.cachedTrackCount ?? 0;
                final limitLabel = _musicCacheLimitMb >= 1024
                    ? '${_musicCacheLimitMb ~/ 1024} GB'
                    : '$_musicCacheLimitMb MB';
                return Column(
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: VyroDimensions.space4, vertical: 4),
                      leading: _IconBadge(
                        icon: Icons.wifi_tethering_rounded,
                        color: tokens.primary,
                      ),
                      title: Text(
                        'Calidad de streaming',
                        style: VyroTypography.label
                            .copyWith(color: tokens.textPrimary),
                      ),
                      subtitle: Text(
                        _streamingQuality.label,
                        style: VyroTypography.bodySmall
                            .copyWith(color: tokens.textSecondary),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        size: VyroDimensions.smallIconSize,
                        color: tokens.textSecondary,
                      ),
                      onTap: _pickStreamingQuality,
                    ),
                    Divider(height: 1, indent: 58, color: tokens.border),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: VyroDimensions.space4, vertical: 4),
                      leading: _IconBadge(
                        icon: Icons.offline_pin_outlined,
                        color: tokens.primary,
                      ),
                      title: Text(
                        'Límite de caché automática',
                        style: VyroTypography.label
                            .copyWith(color: tokens.textPrimary),
                      ),
                      subtitle: Text(
                        playerCubit != null
                            ? '$cacheCount canciones · ${Formatters.formatBytes(cacheBytes)} de $limitLabel'
                            : 'Máximo $limitLabel',
                        style: VyroTypography.bodySmall
                            .copyWith(color: tokens.textSecondary),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        size: VyroDimensions.smallIconSize,
                        color: tokens.textSecondary,
                      ),
                      onTap: _pickMusicCacheLimit,
                    ),
                    Divider(height: 1, indent: 58, color: tokens.border),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: VyroDimensions.space4, vertical: 4),
                      leading: _IconBadge(
                        icon: Icons.delete_sweep_outlined,
                        color: tokens.error,
                      ),
                      title: Text(
                        'Vaciar caché offline',
                        style: VyroTypography.label
                            .copyWith(color: tokens.textPrimary),
                      ),
                      subtitle: Text(
                        'No borra tus canciones descargadas permanentemente',
                        style: VyroTypography.bodySmall
                            .copyWith(color: tokens.textSecondary),
                      ),
                      onTap: _confirmClearMusicCache,
                    ),
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 28),

          // ── About & Updates ─────────────────────────────────────────────────
          const _SectionHeader(label: 'Acerca de y actualizaciones'),
          const SizedBox(height: VyroDimensions.space2),
          VyroCard(
            backgroundColor: tokens.surface,
            borderColor: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 6),
                  leading: const VyroLogo(size: 32),
                  title: Text(
                    AppConstants.appFullName,
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    'v$_appVersion · $_deviceAbi',
                    style: VyroTypography.metricSmall.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  trailing: _buildUpdateStatusBadge(tokens),
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  secondary: _IconBadge(
                    icon: Icons.autorenew_rounded,
                    color: tokens.primary,
                  ),
                  title: Text(
                    'Buscar al iniciar',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    'Avisar cuando salga una nueva release en GitHub',
                    style: VyroTypography.bodySmall
                        .copyWith(color: tokens.textSecondary),
                  ),
                  value: _autoCheckUpdates,
                  onChanged: (val) async {
                    await SettingsService.instance.setAutoCheckUpdates(val);
                  },
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: VyroDimensions.space4, vertical: 4),
                  leading: _IconBadge(
                    icon: _updateResult?.isNewerReleasePresent == true
                        ? Icons.system_update_rounded
                        : Icons.cloud_sync_outlined,
                    color: _updateResult?.isNewerReleasePresent == true
                        ? tokens.primary
                        : tokens.audio,
                  ),
                  title: Text(
                    _updateResult?.isNewerReleasePresent == true
                        ? 'Actualización v${_updateResult!.release!.version}'
                        : 'Buscar actualizaciones',
                    style: VyroTypography.label
                        .copyWith(fontSize: 15, color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    _buildUpdateActionSubtitle(),
                    style: VyroTypography.bodySmall.copyWith(
                      color: _updateResult?.isNewerReleasePresent == true
                          ? tokens.primary
                          : tokens.textSecondary,
                    ),
                  ),
                  trailing: _isCheckingUpdates
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: tokens.primary,
                          ),
                        )
                      : (_updateResult?.isNewerReleasePresent == true
                          ? IconButton(
                              tooltip: 'Volver a comprobar en GitHub',
                              onPressed: _handleCheckUpdatesManually,
                              icon: Icon(
                                Icons.refresh_rounded,
                                size: VyroDimensions.smallIconSize,
                                color: tokens.textSecondary,
                              ),
                            )
                          : Icon(
                              Icons.chevron_right_rounded,
                              size: VyroDimensions.smallIconSize,
                              color: tokens.textSecondary,
                            )),
                  onTap: _updateResult?.isNewerReleasePresent == true
                      ? _openAvailableUpdateDialog
                      : _handleCheckUpdatesManually,
                ),
              ],
            ),
          ),
          const SizedBox(height: VyroDimensions.space8),
        ],
      ),
    );
  }
}

class _PlayerPickerSheet extends StatefulWidget {
  final MediaType mediaType;
  final String? selectedPackage;
  final Future<void> Function(String? packageName, String? appName) onSelect;

  const _PlayerPickerSheet({
    required this.mediaType,
    required this.selectedPackage,
    required this.onSelect,
  });

  @override
  State<_PlayerPickerSheet> createState() => _PlayerPickerSheetState();
}

class _PlayerPickerSheetState extends State<_PlayerPickerSheet> {
  late final Future<List<InstalledMediaPlayer>> _playersFuture;

  @override
  void initState() {
    super.initState();
    _playersFuture =
        NativePlatformService.instance.getInstalledMediaPlayers(widget.mediaType);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final isAudio = widget.mediaType == MediaType.audio;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.65,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: tokens.divider,
                    borderRadius: VyroDimensions.radiusFull,
                  ),
                ),
              ),
              Text(
                isAudio ? 'Reproductor de Audio' : 'Reproductor de Video',
                style: VyroTypography.headingSmall
                    .copyWith(color: tokens.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Elige la app instalada con la que deseas abrir tus descargas.',
                style: VyroTypography.bodySmall
                    .copyWith(color: tokens.textSecondary),
              ),
              const SizedBox(height: VyroDimensions.space4),
              Flexible(
                child: FutureBuilder<List<InstalledMediaPlayer>>(
                  future: _playersFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: tokens.primary,
                          ),
                        ),
                      );
                    }

                    final players = snapshot.data ?? const [];

                    return ListView(
                      shrinkWrap: true,
                      children: [
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: tokens.primary.withValues(alpha: 0.14),
                              borderRadius: VyroDimensions.radiusSmall,
                            ),
                            child: Icon(
                              Icons.phone_android_rounded,
                              color: tokens.primary,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            'Predeterminado del sistema',
                            style: VyroTypography.label
                                .copyWith(color: tokens.textPrimary),
                          ),
                          subtitle: Text(
                            'Usar selector o app por defecto de Android',
                            style: VyroTypography.bodySmall
                                .copyWith(color: tokens.textSecondary),
                          ),
                          trailing: widget.selectedPackage == null
                              ? Icon(Icons.check_circle_rounded,
                                  color: tokens.primary)
                              : null,
                          onTap: () => widget.onSelect(null, null),
                        ),
                        if (players.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'No se detectaron otros reproductores instalados.',
                              style: VyroTypography.bodySmall
                                  .copyWith(color: tokens.textSecondary),
                            ),
                          ),
                        for (final player in players)
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            leading: ClipRRect(
                              borderRadius: VyroDimensions.radiusSmall,
                              child: player.iconBytes != null
                                  ? Image.memory(
                                      player.iconBytes!,
                                      width: 38,
                                      height: 38,
                                      fit: BoxFit.cover,
                                    )
                                  : Container(
                                      width: 38,
                                      height: 38,
                                      color: tokens.card,
                                      child: Icon(
                                        isAudio
                                            ? Icons.music_note_rounded
                                            : Icons.videocam_rounded,
                                        color: tokens.primary,
                                      ),
                                    ),
                            ),
                            title: Text(
                              player.appName,
                              style: VyroTypography.label
                                  .copyWith(color: tokens.textPrimary),
                            ),
                            subtitle: Text(
                              player.packageName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: VyroTypography.metricSmall.copyWith(
                                fontSize: 11,
                                color: tokens.textSecondary,
                              ),
                            ),
                            trailing: widget.selectedPackage ==
                                    player.packageName
                                ? Icon(Icons.check_circle_rounded,
                                    color: tokens.primary)
                                : null,
                            onTap: () => widget.onSelect(
                              player.packageName,
                              player.appName,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String label;
  const _SectionHeader({required this.label});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Text(
      label,
      style: VyroTypography.headingMedium.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        color: tokens.textPrimary,
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _IconBadge({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: VyroDimensions.smallIconSize),
    );
  }
}

class _DropdownRow<T> extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  const _DropdownRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: VyroDimensions.space4, vertical: 10),
      child: Row(
        children: [
          _IconBadge(icon: icon, color: iconColor),
          const SizedBox(width: VyroDimensions.space4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: VyroTypography.label
                      .copyWith(fontSize: 15, color: tokens.textPrimary),
                ),
                Text(
                  subtitle,
                  style: VyroTypography.bodySmall
                      .copyWith(color: tokens.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: VyroDimensions.space2),
          DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              dropdownColor: tokens.surface,
              icon: Icon(
                Icons.keyboard_arrow_down_rounded,
                color: tokens.primary,
                size: VyroDimensions.smallIconSize,
              ),
              style: VyroTypography.label.copyWith(
                fontSize: 13,
                color: tokens.primary,
              ),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _FolderTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String path;
  final bool hasCustomPath;
  final VoidCallback onPick;
  final VoidCallback? onReset;
  final VoidCallback onOpen;

  const _FolderTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.path,
    required this.hasCustomPath,
    required this.onPick,
    required this.onReset,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
          horizontal: VyroDimensions.space4, vertical: 6),
      leading: _IconBadge(icon: icon, color: iconColor),
      title: Text(
        title,
        style: VyroTypography.label
            .copyWith(fontSize: 15, color: tokens.textPrimary),
      ),
      subtitle: Text(
        path.isEmpty ? 'Cargando...' : path,
        style: VyroTypography.metricSmall.copyWith(
          fontSize: 11,
          color: tokens.textSecondary,
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onReset != null)
            IconButton(
              icon: Icon(Icons.restore_rounded,
                  size: 19, color: tokens.textSecondary),
              tooltip: 'Restaurar predeterminada',
              onPressed: onReset,
              visualDensity: VisualDensity.compact,
            ),
          IconButton(
            icon: Icon(Icons.launch_rounded,
                size: 18, color: tokens.textSecondary),
            tooltip: 'Abrir carpeta',
            onPressed: onOpen,
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            icon: Icon(Icons.edit_outlined, size: 19, color: tokens.primary),
            tooltip: 'Cambiar carpeta',
            onPressed: onPick,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
      onTap: onPick,
    );
  }
}
