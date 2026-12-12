import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/services/share_intent_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_button.dart';
import '../../../../shared/widgets/vyro_format_selector.dart';
import '../../../../shared/widgets/vyro_toast.dart';
import '../../../music_recognition/data/models/recognized_track.dart';
import '../../../music_recognition/presentation/bloc/music_recognition_cubit.dart';
import '../../../music_recognition/presentation/widgets/music_recognition_sheet.dart';
import '../../data/datasources/spotify_extractor.dart';
import '../../data/datasources/youtube_extractor.dart';
import '../../data/models/download_task.dart';
import '../../data/models/media_metadata.dart';
import '../../data/models/playlist_preview.dart';
import '../bloc/download_bloc.dart';
import '../bloc/download_event.dart';
import '../bloc/download_state.dart';
import '../widgets/media_preview_card.dart';
import '../widgets/playlist_preview_card.dart';
import '../widgets/vyro_tv_focus_ring.dart';

class HomeTab extends StatefulWidget {
  final VoidCallback onNavigateToQueue;
  final VoidCallback? onOpenSettings;

  const HomeTab({
    super.key,
    required this.onNavigateToQueue,
    this.onOpenSettings,
  });

  @override
  State<HomeTab> createState() => HomeTabState();
}

class HomeTabState extends State<HomeTab> {
  final TextEditingController _urlController = TextEditingController();

  MediaType _selectedMediaType = MediaType.audio;
  VideoQuality _selectedQuality = VideoQuality.p1080;
  VideoFormatPreference _selectedVideoFormat = VideoFormatPreference.auto;
  AudioFileFormat _selectedAudioFormat = AudioFileFormat.mp3;
  VideoStreamOption? _selectedVideoOption;
  AudioStreamOption? _selectedAudioOption;

  final FocusNode _urlFocus = FocusNode();

  String? _localError;
  RecognizedTrack? _lastRecognizedTrack;

  @override
  void initState() {
    super.initState();
    _loadDefaultPreferences();
    if (VyroDevice.isTv) _urlFocus.addListener(_onUrlFocusChange);
  }

  void _onUrlFocusChange() {
    if (mounted) setState(() {});
  }

  void _loadDefaultPreferences() {
    final settings = SettingsService.instance;
    if (!settings.isInitialized) return;
    _selectedMediaType = settings.getDefaultMediaType();
    _selectedQuality = settings.getDefaultQuality();
    _selectedVideoFormat = settings.getDefaultVideoFormat();
    _selectedAudioFormat = settings.getAudioFormat();
  }

  @override
  void dispose() {
    _urlFocus.dispose();
    _urlController.dispose();
    super.dispose();
  }

  void handleIncomingUrl(String rawUrl) => handleExternalUrl(rawUrl);

  void handleExternalUrl(String rawUrl) {
    final normalized = _normalizeSupportedUrl(rawUrl);
    if (normalized == null) return;
    setState(() {
      _urlController.text = normalized;
      _localError = null;
      _lastRecognizedTrack = null;
      _selectedVideoOption = null;
      _selectedAudioOption = null;
    });
    context.read<DownloadBloc>().add(FetchMetadataEvent(normalized));
  }

  Future<void> pasteAndAnalyzeFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final clipText = data?.text;
    if (clipText == null || clipText.trim().isEmpty) {
      setState(() => _localError = 'El portapapeles está vacío.');
      return;
    }

    final normalized = _normalizeSupportedUrl(clipText);
    if (normalized == null) {
      setState(() {
        _urlController.text = clipText.trim();
        _localError = 'No se encontró un enlace válido en el portapapeles.';
      });
      return;
    }

    setState(() {
      _urlController.text = normalized;
      _localError = null;
      _lastRecognizedTrack = null;
      _selectedVideoOption = null;
      _selectedAudioOption = null;
    });
    if (mounted) {
      context.read<DownloadBloc>().add(FetchMetadataEvent(normalized));
    }
  }

  Future<void> openMusicRecognition() async {
    // Microphone recognition is not offered on TV remotes.
    if (VyroDevice.isTv) return;
    final cubit = context.read<MusicRecognitionCubit>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider.value(
        value: cubit,
        child: MusicRecognitionSheet(
          onUseTrackUrl: _applyRecognizedTrack,
          onQuickDownloadTrack: _quickDownloadRecognizedTrack,
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  void _applyRecognizedTrack(RecognizedTrack track) {
    final targetUrl = track.youtubeUrl?.trim();
    if (targetUrl == null || targetUrl.isEmpty) return;

    setState(() {
      _urlController.text = targetUrl;
      _selectedMediaType = MediaType.audio;
      _localError = null;
      _lastRecognizedTrack = track;
      _selectedVideoOption = null;
      _selectedAudioOption = null;
    });
    context.read<DownloadBloc>().add(FetchMetadataEvent(targetUrl));
  }

  Future<void> _quickDownloadRecognizedTrack(RecognizedTrack track) async {
    final targetUrl = track.youtubeUrl?.trim();
    if (targetUrl == null || targetUrl.isEmpty) return;

    final storageOk = await PermissionService.instance
        .requestStoragePermission();
    if (!storageOk && mounted) {
      VyroToast.show(
        context,
        'Concede permiso de almacenamiento para guardar archivos en tu dispositivo.',
        isError: true,
      );
      return;
    }
    if (!mounted) return;

    final settings = SettingsService.instance;
    final audioFmt = settings.getAudioFormat();
    final safeArtist = track.artist.trim();
    final fallbackTitle = safeArtist.isNotEmpty
        ? '$safeArtist - ${track.title}'
        : track.title;

    final quickMeta = MediaMetadata(
      url: targetUrl,
      title: fallbackTitle,
      author: safeArtist.isNotEmpty ? safeArtist : 'VYRO Music',
      thumbnailUrl: track.coverArtUrl,
      platform: 'YouTube',
      analysisStage: AnalysisStage.basicInfo,
    );

    setState(() {
      _urlController.text = targetUrl;
      _selectedMediaType = MediaType.audio;
      _localError = null;
      _lastRecognizedTrack = track;
    });

    context.read<DownloadBloc>().add(
      EnqueueDownloadEvent(
        url: targetUrl,
        mediaType: MediaType.audio,
        quality: _selectedQuality,
        metadata: quickMeta,
        fileExtension: audioFmt.extensionName,
        specSummary: '${audioFmt.shortLabel} · Alta calidad',
      ),
    );

    VyroToast.show(
      context,
      'Descargando "${track.title}" (${audioFmt.shortLabel})...',
      actionLabel: 'Ver',
      onAction: widget.onNavigateToQueue,
    );
  }

  String? _normalizeSupportedUrl(String input) {
    final fromShare = ShareIntentService.extractUrlFromText(input);
    if (fromShare != null && fromShare.isNotEmpty) return fromShare;
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    if (YoutubeExtractor.isYoutubeUrl(trimmed) ||
        SpotifyExtractor.isSpotifyUrl(trimmed)) {
      return trimmed;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        uri.hasScheme &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return trimmed;
    }
    return null;
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.trim().isNotEmpty) {
      final raw = data.text!.trim();
      final extracted = ShareIntentService.extractUrlFromText(raw) ?? raw;
      setState(() {
        _urlController.text = extracted;
        _localError = null;
      });
      _analyzeUrl();
    }
  }

  void _analyzeUrl() {
    final raw = _urlController.text.trim();
    if (raw.isEmpty) {
      setState(() => _localError = 'Pega un enlace válido para continuar.');
      return;
    }

    final url = _normalizeSupportedUrl(raw);
    if (url == null) {
      setState(
        () => _localError =
            'El enlace no parece válido. Acepta URLs http/https o de YouTube.',
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _urlController.text = url;
      _localError = null;
      _selectedVideoOption = null;
      _selectedAudioOption = null;
    });
    context.read<DownloadBloc>().add(FetchMetadataEvent(url));
  }

  VideoStreamOption? _resolveVideoOption(MediaMetadata? meta) {
    if (meta == null || meta.videoOptions.isEmpty) return null;
    if (_selectedVideoOption != null &&
        meta.videoOptions.any((o) => o.id == _selectedVideoOption!.id)) {
      return _selectedVideoOption;
    }
    return meta.bestVideoOptionFor(_selectedQuality, _selectedVideoFormat);
  }

  AudioStreamOption? _resolveAudioOption(MediaMetadata? meta) {
    if (meta == null || meta.audioOptions.isEmpty) return null;
    if (_selectedAudioOption != null &&
        _selectedAudioOption!.format == _selectedAudioFormat &&
        meta.audioOptions.any((o) => o.id == _selectedAudioOption!.id)) {
      return _selectedAudioOption;
    }
    return meta.bestAudioOptionFor(_selectedAudioFormat);
  }

  Future<void> _addToQueue(MediaMetadata? meta) async {
    final url = meta?.url ?? _urlController.text.trim();
    if (url.isEmpty) {
      _analyzeUrl();
      return;
    }

    final storageOk = await PermissionService.instance
        .requestStoragePermission();
    if (!storageOk && mounted) {
      VyroToast.show(
        context,
        'Concede permiso de almacenamiento para guardar archivos en tu dispositivo.',
        isError: true,
      );
      return;
    }
    if (!mounted) return;

    final chosenAudio = _resolveAudioOption(meta);
    final chosenVideo = _resolveVideoOption(meta);
    final isAudio = _selectedMediaType == MediaType.audio;

    final fileExt = isAudio
        ? (chosenAudio?.extension ?? _selectedAudioFormat.extensionName)
        : (chosenVideo?.container ?? 'mp4');
    final specSummary = isAudio
        ? (chosenAudio?.specSummary ??
              '${_selectedAudioFormat.shortLabel} · Alta')
        : (chosenVideo?.specSummary ?? '${_selectedQuality.label} · MP4');

    context.read<DownloadBloc>().add(
      EnqueueDownloadEvent(
        url: url,
        mediaType: _selectedMediaType,
        quality: chosenVideo?.quality ?? _selectedQuality,
        metadata: meta,
        fileExtension: fileExt,
        videoItag: isAudio ? null : chosenVideo?.videoItag,
        audioItag: isAudio ? chosenAudio?.itag : chosenVideo?.audioItag,
        audioLanguage: chosenAudio?.trackLanguage,
        specSummary: specSummary,
        estimatedTotalBytes: isAudio
            ? (chosenAudio?.sizeBytes ?? meta?.audioSizeBytes)
            : (chosenVideo?.totalSizeBytes ?? meta?.videoSizeBytes),
      ),
    );

    final label = isAudio
        ? _selectedAudioFormat.shortLabel
        : (chosenVideo?.resolutionTag ?? _selectedQuality.shortLabel);

    VyroToast.show(
      context,
      'Añadido a descargas ($label)',
      actionLabel: 'Ver',
      onAction: widget.onNavigateToQueue,
    );

    setState(() {
      _urlController.clear();
      _localError = null;
      _selectedVideoOption = null;
      _selectedAudioOption = null;
      _lastRecognizedTrack = null;
    });
  }

  Future<void> _enqueueSelectedPlaylist(PlaylistPreview playlist) async {
    final selectedCount = playlist.selectedCount;
    if (selectedCount <= 0) {
      VyroToast.show(
        context,
        'Selecciona al menos una canción de la playlist.',
        isError: true,
      );
      return;
    }

    final storageOk = await PermissionService.instance
        .requestStoragePermission();
    if (!storageOk && mounted) {
      VyroToast.show(
        context,
        'Concede permiso de almacenamiento para guardar archivos en tu dispositivo.',
        isError: true,
      );
      return;
    }
    if (!mounted) return;

    context.read<DownloadBloc>().add(
      EnqueuePlaylistDownloadsEvent(
        mediaType: _selectedMediaType,
        quality: _selectedQuality,
        audioFormat: _selectedAudioFormat,
      ),
    );

    final label = _selectedMediaType == MediaType.audio
        ? _selectedAudioFormat.shortLabel
        : _selectedQuality.shortLabel;

    VyroToast.show(
      context,
      playlist.isSpotifySource
          ? 'Convirtiendo y añadiendo $selectedCount canciones ($label)...'
          : '$selectedCount canciones añadidas a descargas ($label)',
      actionLabel: 'Ver',
      onAction: widget.onNavigateToQueue,
    );

    setState(() {
      _urlController.clear();
      _localError = null;
      _selectedVideoOption = null;
      _selectedAudioOption = null;
      _lastRecognizedTrack = null;
    });
  }

  Future<void> _enqueueSingleFromPlaylist(
    PlaylistPreview playlist,
    String itemId,
  ) async {
    final storageOk = await PermissionService.instance
        .requestStoragePermission();
    if (!storageOk && mounted) {
      VyroToast.show(
        context,
        'Concede permiso de almacenamiento para guardar archivos en tu dispositivo.',
        isError: true,
      );
      return;
    }
    if (!mounted) return;

    context.read<DownloadBloc>().add(
      EnqueueSinglePlaylistItemEvent(
        itemId: itemId,
        mediaType: _selectedMediaType,
        quality: _selectedQuality,
        audioFormat: _selectedAudioFormat,
      ),
    );

    VyroToast.show(
      context,
      playlist.isSpotifySource
          ? 'Buscando en YouTube y añadiendo a descargas...'
          : 'Canción añadida a descargas',
      actionLabel: 'Ver',
      onAction: widget.onNavigateToQueue,
    );
  }

  void _clearAll() {
    context.read<DownloadBloc>().add(const ClearMetadataEvent());
    setState(() {
      _urlController.clear();
      _localError = null;
      _selectedVideoOption = null;
      _selectedAudioOption = null;
      _lastRecognizedTrack = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return BlocBuilder<DownloadBloc, DownloadState>(
      builder: (context, state) {
        final meta = state.previewMetadata;
        final playlist = state.playlistPreview;
        final hasPreview = meta != null || playlist != null;
        final isAnalyzing = state.isLoadingMetadata;
        final errorText = _localError ?? state.metadataError;
        final activeAudioOpt = _resolveAudioOption(meta);
        final activeVideoOpt = _resolveVideoOption(meta);
        final qualities = (meta != null && meta.availableQualities.isNotEmpty)
            ? meta.availableQualities
            : const [
                VideoQuality.best,
                VideoQuality.p1080,
                VideoQuality.p720,
                VideoQuality.p480,
                VideoQuality.p360,
              ];
        final effectiveQuality = qualities.contains(_selectedQuality)
            ? _selectedQuality
            : qualities.first;

        final busy = isAnalyzing && playlist == null;
        final String actionLabel = busy
            ? 'Analizando...'
            : (meta != null
                  ? 'Guardar'
                  : (playlist != null
                        ? 'Guardar (${playlist.selectedCount})'
                        : 'Analizar'));
        final VoidCallback? action = busy
            ? null
            : (meta != null
                  ? () => _addToQueue(meta)
                  : (playlist != null
                        ? (playlist.selectedCount == 0
                              ? null
                              : () => _enqueueSelectedPlaylist(playlist))
                        : _analyzeUrl));

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Link field
              Container(
                height: 56,
                padding: const EdgeInsets.only(left: 18, right: 4),
                decoration: BoxDecoration(
                  color: tokens.elevated,
                  borderRadius: VyroDimensions.radiusFull,
                  border: VyroDevice.isTv && _urlFocus.hasFocus
                      ? Border.all(color: tokens.primary, width: 3)
                      : null,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _urlController,
                        focusNode: _urlFocus,
                        style: VyroTypography.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                        ),
                        cursorColor: tokens.primary,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _analyzeUrl(),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          filled: false,
                          isCollapsed: true,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                          hintText: 'Pega un enlace',
                          hintStyle: VyroTypography.bodyMedium.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    if (_urlController.text.isNotEmpty)
                      VyroTvFocusRing(
                        radius: 28,
                        child: IconButton(
                          onPressed: _clearAll,
                          tooltip: 'Borrar',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: tokens.textSecondary,
                          ),
                        ),
                      )
                    else
                      VyroTvFocusRing(
                        radius: 28,
                        child: IconButton(
                          autofocus: VyroDevice.isTv,
                          onPressed: _pasteFromClipboard,
                          tooltip: 'Pegar',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: Icon(
                            Icons.content_paste_rounded,
                            size: 20,
                            color: tokens.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Audio / Video quick switch
              Row(
                children: [
                  _ModeChip(
                    label: 'Audio',
                    icon: Icons.music_note_rounded,
                    selected: _selectedMediaType == MediaType.audio,
                    tokens: tokens,
                    onTap: () =>
                        setState(() => _selectedMediaType = MediaType.audio),
                  ),
                  const SizedBox(width: 8),
                  _ModeChip(
                    label: 'Video',
                    icon: Icons.videocam_rounded,
                    selected: _selectedMediaType == MediaType.video,
                    tokens: tokens,
                    onTap: () =>
                        setState(() => _selectedMediaType = MediaType.video),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Single action
              VyroButton(
                label: actionLabel,
                icon: hasPreview
                    ? Icons.download_rounded
                    : Icons.search_rounded,
                isLoading: busy,
                onPressed: action,
              ),

              if (errorText != null) ...[
                const SizedBox(height: 12),
                _ErrorStrip(message: errorText, tokens: tokens),
              ],

              if (_lastRecognizedTrack != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primary.withValues(alpha: 0.12),
                    borderRadius: const BorderRadius.all(Radius.circular(16)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.graphic_eq_rounded,
                        color: tokens.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Reconocida: ${_lastRecognizedTrack!.artist} - ${_lastRecognizedTrack!.title}',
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
                ),
              ],

              // Mixed video + playlist toggle (watch?v=...&list=...)
              if (state.hasMixedVideoAndPlaylist && hasPreview) ...[
                const SizedBox(height: 16),
                _MixedVideoPlaylistToggle(
                  viewingPlaylist: state.viewingPlaylist,
                  tokens: tokens,
                  onSelectPlaylist: (showPlaylist) => context
                      .read<DownloadBloc>()
                      .add(SwitchAnalysisModeEvent(showPlaylist: showPlaylist)),
                ),
              ],

              // Media preview + format selector
              if (meta != null && !state.viewingPlaylist) ...[
                const SizedBox(height: 16),
                MediaPreviewCard(
                  metadata: meta,
                  onClear: () {
                    context.read<DownloadBloc>().add(
                      const ClearMetadataEvent(),
                    );
                    setState(() {
                      _selectedVideoOption = null;
                      _selectedAudioOption = null;
                    });
                  },
                ),
                const SizedBox(height: 16),
                VyroFormatSelector(
                  selectedMediaType: _selectedMediaType,
                  selectedQuality: effectiveQuality,
                  availableQualities: qualities,
                  audioSizeBytes: meta.audioSizeBytes,
                  videoSizeBytes: meta.videoSizeBytes,
                  audioExtensionLabel: _selectedAudioFormat.shortLabel,
                  videoOptions: meta.videoOptions,
                  selectedVideoOption: activeVideoOpt,
                  onVideoOptionChanged: (opt) => setState(() {
                    _selectedVideoOption = opt;
                    _selectedQuality = opt.quality;
                  }),
                  audioOptions: meta.audioOptions,
                  selectedAudioOption: activeAudioOpt,
                  onAudioOptionChanged: (opt) => setState(() {
                    _selectedAudioOption = opt;
                    _selectedAudioFormat = opt.format;
                  }),
                  selectedAudioFormat: _selectedAudioFormat,
                  onAudioFormatChanged: (fmt) => setState(() {
                    _selectedAudioFormat = fmt;
                    _selectedAudioOption = meta.bestAudioOptionFor(fmt);
                  }),
                  isResolvingFormats: !meta.analysisStage.hasStreams,
                  onMediaTypeChanged: (type) =>
                      setState(() => _selectedMediaType = type),
                  onQualityChanged: (q) => setState(() {
                    _selectedQuality = q;
                    _selectedVideoOption = meta.bestVideoOptionFor(
                      q,
                      _selectedVideoFormat,
                    );
                  }),
                ),
              ],

              // Playlist selector
              if (playlist != null) ...[
                const SizedBox(height: 16),
                PlaylistPreviewCard(
                  playlist: playlist,
                  onClear: () {
                    context.read<DownloadBloc>().add(
                      const ClearMetadataEvent(),
                    );
                    setState(() {
                      _selectedVideoOption = null;
                      _selectedAudioOption = null;
                    });
                  },
                  onToggleItem: (id) => context.read<DownloadBloc>().add(
                    TogglePlaylistItemEvent(id),
                  ),
                  onToggleAll: (selected) => context.read<DownloadBloc>().add(
                    SetAllPlaylistItemsSelectedEvent(selected),
                  ),
                  onDownloadSingle: (id) =>
                      _enqueueSingleFromPlaylist(playlist, id),
                ),
                const SizedBox(height: 16),
                VyroFormatSelector(
                  selectedMediaType: _selectedMediaType,
                  selectedQuality: effectiveQuality,
                  availableQualities: qualities,
                  audioExtensionLabel: _selectedAudioFormat.shortLabel,
                  selectedAudioFormat: _selectedAudioFormat,
                  onAudioFormatChanged: (fmt) =>
                      setState(() => _selectedAudioFormat = fmt),
                  isResolvingFormats: false,
                  onMediaTypeChanged: (type) =>
                      setState(() => _selectedMediaType = type),
                  onQualityChanged: (q) => setState(() => _selectedQuality = q),
                ),
              ],

              if (state.isBatchEnqueuing) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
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
                          'Buscando en YouTube: ${state.batchResolvedCount} de ${state.batchTotalCount} canciones añadidas',
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Music recognition: compact secondary row
              if (!hasPreview && !VyroDevice.isTv) ...[
                const SizedBox(height: 20),
                Semantics(
                  button: true,
                  label: 'Reconocer una canción',
                  child: Material(
                    color: tokens.surface,
                    borderRadius: const BorderRadius.all(Radius.circular(18)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: openMusicRecognition,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 56),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.mic_none_rounded,
                                color: tokens.primary,
                                size: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Reconocer una canción',
                                      style: VyroTypography.label.copyWith(
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      'Deja que escuche lo que suena y te digo cuál es.',
                                      style: VyroTypography.bodySmall.copyWith(
                                        color: tokens.textSecondary,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: tokens.textSecondary,
                                size: 22,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ModeChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _ModeChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tokens.onPrimary : tokens.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: VyroTvFocusRing(
        radius: 28,
        child: Material(
          color: selected ? tokens.primary : tokens.elevated,
          borderRadius: VyroDimensions.radiusFull,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: vyroTvMinTarget(44),
                minWidth: 88,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 18, color: fg),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: VyroTypography.label.copyWith(
                        color: fg,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorStrip extends StatelessWidget {
  final String message;
  final VyroThemeTokens tokens;

  const _ErrorStrip({required this.message, required this.tokens});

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

class _MixedVideoPlaylistToggle extends StatelessWidget {
  final bool viewingPlaylist;
  final VyroThemeTokens tokens;
  final ValueChanged<bool> onSelectPlaylist;

  const _MixedVideoPlaylistToggle({
    required this.viewingPlaylist,
    required this.tokens,
    required this.onSelectPlaylist,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.elevated,
        borderRadius: VyroDimensions.radiusFull,
      ),
      child: Row(
        children: [
          _buildTab(
            label: 'Solo este video',
            icon: Icons.play_circle_outline_rounded,
            active: !viewingPlaylist,
            onTap: () => onSelectPlaylist(false),
          ),
          const SizedBox(width: 4),
          _buildTab(
            label: 'Toda la playlist',
            icon: Icons.playlist_play_rounded,
            active: viewingPlaylist,
            onTap: () => onSelectPlaylist(true),
          ),
        ],
      ),
    );
  }

  Widget _buildTab({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: VyroTvFocusRing(
        radius: 28,
        child: Material(
          color: active ? tokens.primary : Colors.transparent,
          borderRadius: VyroDimensions.radiusFull,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: BoxConstraints(minHeight: vyroTvMinTarget(44)),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 18,
                      color: active ? tokens.onPrimary : tokens.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: VyroTypography.label.copyWith(
                        fontSize: 12.5,
                        color: active ? tokens.onPrimary : tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
