import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/services/background_service.dart';
import '../../../../core/services/native_platform_service.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/services/share_intent_service.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_theme.dart';
import '../../../../shared/widgets/vyro_button.dart';
import '../../../../shared/widgets/vyro_format_selector.dart';
import '../../../downloader/data/datasources/generic_extractor.dart';
import '../../../downloader/data/datasources/spotify_extractor.dart';
import '../../../downloader/data/datasources/youtube_extractor.dart';
import '../../../downloader/data/models/download_task.dart';
import '../../../downloader/data/models/media_metadata.dart';
import 'share_modal_screen/share_compact_preview.dart';
import 'share_modal_screen/share_modal_banners.dart';
import 'share_modal_screen/share_modal_chrome.dart';

part 'share_modal_screen/share_modal_actions.dart';

class ShareModalApp extends StatelessWidget {
  final ThemeMode initialThemeMode;

  const ShareModalApp({super.key, required this.initialThemeMode});

  @override
  Widget build(BuildContext context) {
    final amoled = SettingsService.instance.getAmoledDark();
    final reduceAnimations = SettingsService.instance.getReduceAnimations();

    return MaterialApp(
      title: 'VYRO Descarga Rápida',
      debugShowCheckedModeBanner: false,
      theme: VyroTheme.buildLight(
        reduceAnimations: reduceAnimations,
      ).copyWith(scaffoldBackgroundColor: Colors.transparent),
      darkTheme: VyroTheme.buildDark(
        amoled: amoled,
        reduceAnimations: reduceAnimations,
      ).copyWith(scaffoldBackgroundColor: Colors.transparent),
      themeMode: initialThemeMode,
      color: Colors.transparent,
      home: const ShareModalScreen(),
    );
  }
}

class ShareModalScreen extends StatefulWidget {
  final String? initialSharedText;
  final YoutubeExtractor? youtubeExtractor;
  final SpotifyExtractor? spotifyExtractor;
  final GenericExtractor? genericExtractor;
  final Future<void> Function(DownloadTask task)? onEnqueueTask;
  final VoidCallback? onClose;
  final Future<void> Function(String? url)? onOpenMainApp;

  const ShareModalScreen({
    super.key,
    this.initialSharedText,
    this.youtubeExtractor,
    this.spotifyExtractor,
    this.genericExtractor,
    this.onEnqueueTask,
    this.onClose,
    this.onOpenMainApp,
  });

  @override
  State<ShareModalScreen> createState() => _ShareModalScreenState();
}

class _ShareModalScreenState extends State<ShareModalScreen>
    with SingleTickerProviderStateMixin {
  late final YoutubeExtractor _youtubeExtractor;
  late final SpotifyExtractor _spotifyExtractor;
  late final GenericExtractor _genericExtractor;
  final Uuid _uuid = const Uuid();

  late AnimationController _animController;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _fadeAnimation;

  String? _resolvedUrl;
  MediaMetadata? _metadata;
  bool _isLoadingMetadata = false;
  bool _isSubmitting = false;
  bool _queuedSuccess = false;
  bool _isAutoDownloading = false;
  String? _error;

  late MediaType _selectedMediaType;
  late VideoQuality _selectedQuality;
  late AudioFileFormat _audioFormat;
  late VideoFormatPreference _videoFormatPref;
  VideoStreamOption? _selectedVideoOption;
  AudioStreamOption? _selectedAudioOption;

  String _audioFolderLabel = 'Download/VYRO/Audio';
  String _videoFolderLabel = 'Download/VYRO/Video';

  Completer<MediaMetadata?>? _metadataCompleter;
  int _analysisGeneration = 0;

  @override
  void initState() {
    super.initState();
    _youtubeExtractor = widget.youtubeExtractor ?? YoutubeExtractor();
    _spotifyExtractor = widget.spotifyExtractor ?? SpotifyExtractor();
    _genericExtractor = widget.genericExtractor ?? GenericExtractor();

    _selectedMediaType = SettingsService.instance.getDefaultMediaType();
    _selectedQuality = SettingsService.instance.getDefaultQuality();
    _audioFormat = SettingsService.instance.getAudioFormat();
    _videoFormatPref = SettingsService.instance.getDefaultVideoFormat();
    final reduceAnimations = SettingsService.instance.getReduceAnimations();

    _animController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: reduceAnimations ? 0 : 120),
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(
          CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
        );
    _fadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOut,
    );

    _animController.forward();
    _loadFolderLabels();

    NativePlatformService.instance.setNewShareHandler((text) {
      if (mounted) {
        _processIncomingSharedText(text);
      }
    });

    _bootstrapInitialShare();
  }

  Future<void> _loadFolderLabels() async {
    try {
      final results = await Future.wait([
        StorageService.instance.getDownloadDirectory(MediaType.audio),
        StorageService.instance.getDownloadDirectory(MediaType.video),
      ]);
      if (mounted) {
        setState(() {
          _audioFolderLabel = _compactPath(results[0].path);
          _videoFolderLabel = _compactPath(results[1].path);
        });
      }
    } catch (_) {}
  }

  String _compactPath(String fullPath) {
    final normalized = fullPath.replaceAll('\\', '/');
    const emulatedPrefix = '/storage/emulated/0/';
    if (normalized.startsWith(emulatedPrefix)) {
      return normalized.substring(emulatedPrefix.length);
    }
    final segments = normalized.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.length <= 3) return normalized;
    return '.../${segments.sublist(segments.length - 2).join('/')}';
  }

  Future<void> _bootstrapInitialShare() async {
    final raw =
        widget.initialSharedText ??
        await NativePlatformService.instance.getSharePayload();
    if (!mounted) return;
    await _processIncomingSharedText(raw);
  }

  Future<void> _processIncomingSharedText(String? rawText) async {
    final url = rawText == null
        ? null
        : ShareIntentService.extractUrlFromText(rawText);

    if (url == null || url.isEmpty) {
      setState(() {
        _resolvedUrl = null;
        _isLoadingMetadata = false;
        _error = 'No se encontró un enlace válido en el texto compartido.';
      });
      return;
    }

    final behavior = SettingsService.instance.getShareBehavior();
    if (behavior == ShareBehavior.openApp) {
      await _openInFullApp(url);
      return;
    }

    // Pure YouTube playlists or Spotify playlists/albums open directly in full VYRO selector
    final isPureYtPlaylist =
        YoutubeExtractor.isPlaylistUrl(url) &&
        !YoutubeExtractor.hasBothVideoAndPlaylist(url);
    final spotifyParsed = SpotifyExtractor.isSpotifyUrl(url)
        ? await _spotifyExtractor.resolveLink(url)
        : null;
    if (!mounted) return;

    if (isPureYtPlaylist ||
        (spotifyParsed != null &&
            spotifyParsed.kind != SpotifyEntityKind.track)) {
      await _openInFullApp(spotifyParsed?.canonicalUrl ?? url);
      return;
    }

    final targetUrl = spotifyParsed?.canonicalUrl ?? url;

    setState(() {
      _resolvedUrl = targetUrl;
      _error = null;
      _queuedSuccess = false;
      _selectedVideoOption = null;
      _selectedAudioOption = null;
    });

    if (behavior == ShareBehavior.autoDownload) {
      await _runInstantAutoDownload(targetUrl);
      return;
    }

    await _fetchMetadata(targetUrl);
  }

  Future<void> _runInstantAutoDownload(String url) async {
    setState(() {
      _isAutoDownloading = true;
      _isLoadingMetadata = true;
    });

    MediaMetadata? meta;
    try {
      meta = await _loadMetadataDirect(url).timeout(const Duration(seconds: 5));
    } catch (_) {}

    if (!mounted) return;

    await _enqueueAndHandleClose(
      url: meta?.url.isNotEmpty == true ? meta!.url : url,
      metadata: meta,
      forceAutoClose: true,
    );
  }

  Future<void> _fetchMetadata(String url) async {
    final completer = Completer<MediaMetadata?>();
    _metadataCompleter = completer;
    final generation = ++_analysisGeneration;

    setState(() {
      _isLoadingMetadata = true;
      _metadata = null;
      _error = null;
    });

    try {
      MediaMetadata meta;
      if (SpotifyExtractor.isSpotifyUrl(url)) {
        meta = await _resolveSpotifyTrackMetadata(
          url,
          onProgress: (partial) {
            if (!mounted || generation != _analysisGeneration) return;
            setState(() {
              _metadata = partial;
              _isLoadingMetadata = !partial.analysisStage.hasStreams;
            });
            if (partial.analysisStage.hasStreams && !completer.isCompleted) {
              completer.complete(partial);
            }
          },
        );
      } else if (YoutubeExtractor.isYoutubeUrl(url)) {
        meta = await _youtubeExtractor.fetchMetadataProgressive(
          YoutubeExtractor.cleanUrl(url),
          onProgress: (partial) {
            if (!mounted || generation != _analysisGeneration) return;
            setState(() {
              _metadata = partial;
              _isLoadingMetadata = !partial.analysisStage.hasStreams;
            });
            if (partial.analysisStage.hasStreams && !completer.isCompleted) {
              completer.complete(partial);
            }
          },
        );
      } else {
        meta = await _genericExtractor.fetchMetadata(url);
      }

      if (!completer.isCompleted) completer.complete(meta);
      if (!mounted || generation != _analysisGeneration) return;
      setState(() {
        _isLoadingMetadata = false;
        _metadata = meta;
      });
    } catch (e) {
      if (!completer.isCompleted) completer.complete(null);
      if (!mounted || generation != _analysisGeneration) return;
      final cleanMsg = e.toString().replaceFirst('Exception: ', '').trim();
      setState(() {
        _isLoadingMetadata = false;
        _metadata = null;
        _error = cleanMsg;
      });
    }
  }

  VideoStreamOption? _activeVideoOption(MediaMetadata? meta) {
    if (meta == null || meta.videoOptions.isEmpty) return null;
    if (_selectedVideoOption != null &&
        meta.videoOptions.any((o) => o.id == _selectedVideoOption!.id)) {
      return _selectedVideoOption;
    }
    return meta.bestVideoOptionFor(_selectedQuality, _videoFormatPref);
  }

  AudioStreamOption? _activeAudioOption(MediaMetadata? meta) {
    if (meta == null || meta.audioOptions.isEmpty) return null;
    if (_selectedAudioOption != null &&
        _selectedAudioOption!.format == _audioFormat &&
        meta.audioOptions.any((o) => o.id == _selectedAudioOption!.id)) {
      return _selectedAudioOption;
    }
    return meta.bestAudioOptionFor(_audioFormat);
  }

  Future<void> _handleDownloadPressed() async {
    final url = _resolvedUrl;
    if (url == null || _isSubmitting) return;

    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    MediaMetadata? meta = _metadata;
    if ((meta == null || !meta.analysisStage.hasBasicInfo) &&
        _isLoadingMetadata &&
        _metadataCompleter != null) {
      try {
        final completed = await _metadataCompleter!.future.timeout(
          const Duration(seconds: 6),
          onTimeout: () => _metadata,
        );
        if (completed != null) meta = completed;
      } catch (_) {}
    }

    if (!mounted) return;
    await _enqueueAndHandleClose(url: url, metadata: meta);
  }

  Future<void> _closeModal() async {
    if (widget.onClose != null) {
      widget.onClose!();
      return;
    }
    if (!SettingsService.instance.getReduceAnimations()) {
      await _animController.reverse();
    }
    await NativePlatformService.instance.closeShareModal();
  }

  Future<void> _openInFullApp(String? url) async {
    if (widget.onOpenMainApp != null) {
      await widget.onOpenMainApp!(url);
      return;
    }
    await NativePlatformService.instance.openMainApp(url: url);
  }

  @override
  void dispose() {
    _animController.dispose();
    if (widget.youtubeExtractor == null) {
      _youtubeExtractor.close();
    }
    if (widget.genericExtractor == null) {
      _genericExtractor.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final modalSurface = tokens.surface.withValues(alpha: 0.97);
    final maxModalHeight = MediaQuery.sizeOf(context).height * 0.92;

    final qualities =
        _metadata?.availableQualities ??
        const [
          VideoQuality.best,
          VideoQuality.p1080,
          VideoQuality.p720,
          VideoQuality.p480,
          VideoQuality.p360,
        ];
    final effectiveQuality = qualities.contains(_selectedQuality)
        ? _selectedQuality
        : qualities.first;

    final activeVideoOpt = _activeVideoOption(_metadata);
    final activeAudioOpt = _activeAudioOption(_metadata);

    final audioExtUpper =
        activeAudioOpt?.extension.toUpperCase() ?? _audioFormat.shortLabel;
    final activeFolder = _selectedMediaType == MediaType.audio
        ? _audioFolderLabel
        : _videoFolderLabel;

    final buttonLabel = _selectedMediaType == MediaType.audio
        ? (activeAudioOpt != null
              ? 'Descargar Audio ($audioExtUpper · ${activeAudioOpt.bitrateKbps}k)'
              : 'Descargar Audio ($audioExtUpper)')
        : (activeVideoOpt != null
              ? 'Descargar Video (${activeVideoOpt.resolutionTag} ${activeVideoOpt.container.toUpperCase()})'
              : 'Descargar Video (${effectiveQuality.shortLabel})');

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _closeModal,
        child: SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: GestureDetector(
              onTap: () {},
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: SlideTransition(
                  position: _slideAnimation,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxModalHeight),
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      decoration: BoxDecoration(
                        color: modalSurface,
                        borderRadius: VyroDimensions.radiusExtraLarge,
                        border: Border.all(color: tokens.divider, width: 1),
                      ),
                      child: _isAutoDownloading
                          ? ShareAutoDownloadingBanner(
                              tokens: tokens,
                              queuedSuccess: _queuedSuccess,
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ShareModalHandle(tokens: tokens),

                                ShareModalHeader(
                                  tokens: tokens,
                                  onOpenApp: () => _openInFullApp(_resolvedUrl),
                                  onClose: _closeModal,
                                ),

                                const SizedBox(height: VyroDimensions.space3),

                                Flexible(
                                  child: SingleChildScrollView(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (_metadata != null)
                                          ShareCompactPreview(
                                            meta: _metadata!,
                                            tokens: tokens,
                                          )
                                        else if (_isLoadingMetadata)
                                          ShareLoadingPreview(tokens: tokens)
                                        else if (_error != null)
                                          ShareErrorBanner(
                                            tokens: tokens,
                                            message: _error!,
                                            onRetry: _resolvedUrl == null
                                                ? null
                                                : () => _fetchMetadata(
                                                    _resolvedUrl!,
                                                  ),
                                          ),

                                        const SizedBox(
                                          height: VyroDimensions.space4,
                                        ),

                                        VyroFormatSelector(
                                          selectedMediaType: _selectedMediaType,
                                          selectedQuality: effectiveQuality,
                                          availableQualities: qualities,
                                          audioSizeBytes:
                                              _metadata?.audioSizeBytes,
                                          videoSizeBytes:
                                              _metadata?.videoSizeBytes,
                                          audioExtensionLabel: audioExtUpper,
                                          compact: true,
                                          videoOptions:
                                              _metadata?.videoOptions ??
                                              const [],
                                          selectedVideoOption: activeVideoOpt,
                                          onVideoOptionChanged: (opt) =>
                                              setState(() {
                                                _selectedVideoOption = opt;
                                                _selectedQuality = opt.quality;
                                              }),
                                          audioOptions:
                                              _metadata?.audioOptions ??
                                              const [],
                                          selectedAudioOption: activeAudioOpt,
                                          onAudioOptionChanged: (opt) =>
                                              setState(() {
                                                _selectedAudioOption = opt;
                                                _audioFormat = opt.format;
                                              }),
                                          selectedAudioFormat: _audioFormat,
                                          onAudioFormatChanged: (fmt) =>
                                              setState(() {
                                                _audioFormat = fmt;
                                                _selectedAudioOption = _metadata
                                                    ?.bestAudioOptionFor(fmt);
                                              }),
                                          isResolvingFormats:
                                              _metadata != null &&
                                              !_metadata!
                                                  .analysisStage
                                                  .hasStreams,
                                          onMediaTypeChanged: (type) =>
                                              setState(
                                                () => _selectedMediaType = type,
                                              ),
                                          onQualityChanged: (q) => setState(() {
                                            _selectedQuality = q;
                                            _selectedVideoOption = _metadata
                                                ?.bestVideoOptionFor(
                                                  q,
                                                  _videoFormatPref,
                                                );
                                          }),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                                const SizedBox(height: VyroDimensions.space4),

                                if (_queuedSuccess)
                                  ShareQueuedSuccessBanner(tokens: tokens)
                                else
                                  VyroButton(
                                    label: _isSubmitting
                                        ? 'Preparando descarga...'
                                        : buttonLabel,
                                    icon: Icons.download_rounded,
                                    isLoading: _isSubmitting,
                                    onPressed: _resolvedUrl == null
                                        ? null
                                        : _handleDownloadPressed,
                                  ),

                                const SizedBox(height: VyroDimensions.space3),

                                ShareFolderHint(
                                  tokens: tokens,
                                  folder: activeFolder,
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
