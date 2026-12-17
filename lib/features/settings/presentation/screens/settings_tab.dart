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
import '../../../../shared/navigation/vyro_tv_focus_shell.dart';
import '../../../../shared/widgets/vyro_update_dialog.dart';
import '../../../downloader/data/models/download_task.dart';
import '../../../music_player/presentation/bloc/music_player_cubit.dart';
import 'settings_tab/player_picker_sheet.dart';
import 'settings_tab/settings_cache_about_sections.dart';
import 'settings_tab/settings_common_widgets.dart';
import 'settings_tab/settings_dialogs.dart';
import 'settings_tab/settings_download_sections.dart';
import 'settings_tab/settings_general_sections.dart';
import 'settings_tab/settings_search_field.dart';
import 'settings_tab/settings_search_index.dart';
import 'settings_tab/settings_shazam_section.dart';
import 'settings_tab/settings_text_fold.dart';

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
      // TV: no AppBar (it hugged the screen corner, outside the safe margins);
      // the body carries its own title there.
      appBar: isTv
          ? null
          : AppBar(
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
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: const TextScaler.linear(1.15)),
                    child: VyroTvInitialFocus(child: body),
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
  int _crossfadeSeconds = kDefaultCrossfadeSeconds;
  late int _musicCacheLimitMb;
  late bool _cacheEnabled;

  String? _audioPlayerName;
  String? _videoPlayerName;

  String _audioDownloadPath = '';
  String _videoDownloadPath = '';
  bool _hasCustomAudioPath = false;
  bool _hasCustomVideoPath = false;

  bool _storagePermissionGranted = false;
  bool _batteryOptimizationIgnored = false;
  String _appVersion = '3.12.1+49';
  String _deviceAbi = 'universal';
  bool _autoCheckUpdates = true;
  bool _isCheckingUpdates = false;
  VyroUpdateCheckResult? _updateResult;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadSettingsValues();
    _updateResult = AppUpdateService.instance.latestCheckNotifier.value;
    SettingsService.instance.changesNotifier.addListener(_onSettingsChanged);
    AppUpdateService.instance.latestCheckNotifier.addListener(
      _onUpdateStateChanged,
    );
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
    AppUpdateService.instance.latestCheckNotifier.removeListener(
      _onUpdateStateChanged,
    );
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) => setState(() => _query = value);

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  void _loadSettingsValues() {
    final s = SettingsService.instance;
    _amoledDark = s.getAmoledDark();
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
    _crossfadeSeconds = s.getCrossfadeSeconds();
    _musicCacheLimitMb = s.getMusicCacheLimitMb();
    _cacheEnabled = s.isCacheEnabled();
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
    final selected = await showStreamingQualityDialog(
      context,
      _streamingQuality,
    );
    if (selected != null) {
      await SettingsService.instance.setStreamingQuality(selected);
    }
  }

  Future<void> _pickCrossfade() async {
    final selected = await showCrossfadeDialog(context, _crossfadeSeconds);
    if (selected == null) return;
    final cubit = _tryReadPlayerCubit();
    if (cubit != null) {
      await cubit.setCrossfadeSeconds(selected);
    } else {
      await SettingsService.instance.setCrossfadeSeconds(selected);
    }
  }

  Future<void> _pickMusicCacheLimit() async {
    final selected = await showMusicCacheLimitDialog(
      context,
      _musicCacheLimitMb,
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

  Future<void> _setCacheEnabled(bool enabled) async {
    final cubit = _tryReadPlayerCubit();
    final hadData =
        (cubit?.state.cachedTrackCount ?? 0) > 0 ||
        (cubit?.state.cacheSizeBytes ?? 0) > 0;
    if (cubit != null) {
      await cubit.setCacheEnabled(enabled);
    } else {
      await SettingsService.instance.setCacheEnabled(enabled);
    }
    if (!mounted || enabled || !hadData) return;
    // Offer to also free what is already cached.
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'Ya no se guardarán las canciones que escuches. ¿Borrar también las ya guardadas?',
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 12),
        action: SnackBarAction(
          label: 'Borrar guardadas',
          onPressed: () async {
            await cubit?.clearMusicCache();
            if (!mounted) return;
            messenger.showSnackBar(
              const SnackBar(
                content: Text('Canciones guardadas borradas'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _confirmClearMusicCache() async {
    final confirmed = await showClearMusicCacheDialog(context);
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
          content: Text('Canciones guardadas borradas'),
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
        action:
            result.status == VyroUpdateCheckStatus.upToDate &&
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
      final cta = VyroDevice.isTv
          ? 'Pulsa Aceptar para ver'
          : 'Toca para descargar o decidir';
      return 'Disponible v${release.version}$sizeLabel$skippedNote · $cta';
    }
    if (result?.status == VyroUpdateCheckStatus.upToDate) {
      return 'Estás en la última versión oficial de GitHub.';
    }
    if (result?.status == VyroUpdateCheckStatus.error) {
      return result!.errorMessage ??
          (VyroDevice.isTv
              ? 'Error al consultar GitHub. Pulsa Aceptar para reintentar.'
              : 'Error al consultar GitHub. Toca para reintentar.');
    }
    return 'Comprueba si hay una nueva compilación en GitHub Releases.';
  }

  Future<void> _onThemeModeChanged(ThemeMode? mode) async {
    if (mode == null) return;
    await SettingsService.instance.setThemeMode(mode);
    widget.onThemeModeChanged(mode);
  }

  Future<void> _editShazamApiKey() async {
    final saved = await showShazamApiKeyDialog(context);
    if (saved != null) {
      await SettingsService.instance.setShazamApiKey(saved);
    }
  }

  Future<void> _editShazamProxyUrl() async {
    final saved = await showShazamProxyUrlDialog(context);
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
        return PlayerPickerSheet(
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

    final writable = await StorageService.instance.isDirectoryWritable(picked);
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

  Future<bool?> _showStoragePermissionPrompt() =>
      showStoragePermissionDialog(context);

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

  /// Every section in display order, gated per platform. Each section
  /// declares its rows once; both the normal list and search use them.
  List<SettingsSectionWidget> _sections(VyroThemeTokens tokens) {
    return SettingsSectionWidget.gate(
      [
        SettingsAppearanceSection(
          currentThemeMode: widget.currentThemeMode,
          amoledDark: _amoledDark,
          onThemeModeChanged: _onThemeModeChanged,
        ),
        SettingsPlayersSection(
          audioPlayerName: _audioPlayerName,
          videoPlayerName: _videoPlayerName,
          onPick: _pickMediaPlayer,
        ),
        SettingsShareSection(
          shareBehavior: _shareBehavior,
          defaultMediaType: _defaultMediaType,
          autoCloseShareModal: _autoCloseShareModal,
        ),
        SettingsFoldersSection(
          audioFormat: _audioFormat,
          audioDownloadPath: _audioDownloadPath,
          videoDownloadPath: _videoDownloadPath,
          hasCustomAudioPath: _hasCustomAudioPath,
          hasCustomVideoPath: _hasCustomVideoPath,
          onPick: _pickFolderFor,
          onReset: _resetFolderFor,
        ),
        SettingsDownloadsSection(
          defaultQuality: _defaultQuality,
          defaultVideoFormat: _defaultVideoFormat,
          audioFormat: _audioFormat,
          maxConcurrency: _maxConcurrency,
          duplicatePolicy: _duplicatePolicy,
          includeAuthor: _includeAuthor,
          scanMediaLibrary: _scanMediaLibrary,
        ),
        SettingsNetworkSection(
          wifiOnly: _wifiOnly,
          saveHistory: _saveHistory,
          storagePermissionGranted: _storagePermissionGranted,
          batteryOptimizationIgnored: _batteryOptimizationIgnored,
          onRefreshSystemStatus: _loadPathsAndSystemStatus,
        ),
        SettingsShazamSection(
          provider: _shazamProvider,
          apiKey: _shazamApiKey,
          proxyUrl: _shazamProxyUrl,
          onEditApiKey: _editShazamApiKey,
          onEditProxyUrl: _editShazamProxyUrl,
        ),
        SettingsCacheSection(
          cacheEnabled: _cacheEnabled,
          onCacheEnabledChanged: _setCacheEnabled,
          streamingQuality: _streamingQuality,
          crossfadeSeconds: _crossfadeSeconds,
          onPickCrossfade: _pickCrossfade,
          musicCacheLimitMb: _musicCacheLimitMb,
          readPlayerCubit: _tryReadPlayerCubit,
          onPickStreamingQuality: _pickStreamingQuality,
          onPickCacheLimit: _pickMusicCacheLimit,
          onClearCache: _confirmClearMusicCache,
        ),
        SettingsAboutSection(
          appVersion: _appVersion,
          deviceAbi: _deviceAbi,
          autoCheckUpdates: _autoCheckUpdates,
          isCheckingUpdates: _isCheckingUpdates,
          updateResult: _updateResult,
          updateStatusBadge: _buildUpdateStatusBadge(tokens),
          updateActionSubtitle: _buildUpdateActionSubtitle(),
          onCheckUpdates: _handleCheckUpdatesManually,
          onOpenUpdateDialog: _openAvailableUpdateDialog,
        ),
      ],
      isTv: VyroDevice.isTv,
      isAndroid: Platform.isAndroid,
    );
  }

  Widget _buildContent(BuildContext context, VyroThemeTokens tokens) {
    const gap = SizedBox(height: kSettingsSectionGap);
    final sections = _sections(tokens);
    // TV is remote-driven and music-only: no search field, reduced sections.
    final searching = !VyroDevice.isTv && foldSettingsTokens(_query).isNotEmpty;

    if (!searching) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < sections.length; i++) ...[
            if (i > 0) gap,
            sections[i],
          ],
        ],
      );
    }

    final results = SettingsSearchIndex.filter([
      for (final s in sections) s.describe(context),
    ], _query);
    if (results.isEmpty) {
      return SettingsSearchEmpty(query: _query, onClear: _clearSearch);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < results.length; i++) ...[
          if (i > 0) const SizedBox(height: VyroDimensions.space5),
          SettingsSectionView(data: results[i], compact: true),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final isTv = VyroDevice.isTv;
    final searching = !isTv && foldSettingsTokens(_query).isNotEmpty;
    const hPad = VyroDimensions.space5;

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Phone/desktop: the screen's AppBar already says "Ajustes".
        if (isTv) ...[
          Text(
            'Ajustes',
            style: VyroTypography.headingLarge.copyWith(
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(height: VyroDimensions.space1),
        ],
        Text(
          isTv
              ? 'Personaliza ${AppConstants.appName}, colores y música guardada.'
              : 'Personaliza ${AppConstants.appName}, colores, reproductor y descargas.',
          style: VyroTypography.bodyMedium.copyWith(
            color: tokens.textSecondary,
          ),
        ),
        SizedBox(height: isTv ? 28 : VyroDimensions.space3),
      ],
    );

    final fieldHeight = settingsSearchFieldHeight(context);

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (!searching)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(hPad, hPad, hPad, 0),
            sliver: SliverToBoxAdapter(child: heading),
          ),
        if (!isTv)
          SliverPersistentHeader(
            pinned: true,
            delegate: SettingsSearchHeaderDelegate(
              extent: fieldHeight + kSettingsSearchVPad * 2,
              background: Theme.of(context).scaffoldBackgroundColor,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: hPad,
                  vertical: kSettingsSearchVPad,
                ),
                child: SettingsSearchField(
                  controller: _searchController,
                  focusNode: _searchFocus,
                  onChanged: _onQueryChanged,
                  onClear: _clearSearch,
                ),
              ),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            hPad,
            isTv ? 0 : VyroDimensions.space3,
            hPad,
            VyroDimensions.space8,
          ),
          sliver: SliverToBoxAdapter(child: _buildContent(context, tokens)),
        ),
      ],
    );
  }
}
