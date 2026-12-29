import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/services/share_intent_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../shared/widgets/vyro_button.dart';
import '../../../../shared/widgets/vyro_format_selector.dart';
import '../../../../shared/widgets/vyro_toast.dart';
import '../../../music_player/presentation/bloc/music_player_cubit.dart';
import '../../../music_player/presentation/screens/vyro_collection_detail_screen.dart';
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
import 'home_tab/home_banners.dart';
import 'home_tab/home_link_field.dart';
import 'home_tab/home_mixed_toggle.dart';
import 'home_tab/home_mode_chip.dart';
import 'home_tab/home_recognition_row.dart';

part 'home_tab/home_tab_actions.dart';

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
              // Link field
              HomeLinkField(
                controller: _urlController,
                focusNode: _urlFocus,
                tokens: tokens,
                onSubmit: _analyzeUrl,
                onChanged: () => setState(() {}),
                onClear: _clearAll,
                onPaste: _pasteFromClipboard,
              ),
              const SizedBox(height: 12),

              // Audio / Video quick switch
              Row(
                children: [
                  HomeModeChip(
                    label: 'Audio',
                    icon: Icons.music_note_rounded,
                    selected: _selectedMediaType == MediaType.audio,
                    tokens: tokens,
                    onTap: () =>
                        setState(() => _selectedMediaType = MediaType.audio),
                  ),
                  const SizedBox(width: 8),
                  HomeModeChip(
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
                HomeErrorStrip(message: errorText, tokens: tokens),
              ],

              if (_lastRecognizedTrack != null) ...[
                const SizedBox(height: 12),
                HomeRecognizedBanner(
                  track: _lastRecognizedTrack!,
                  tokens: tokens,
                ),
              ],

              // Mixed video + playlist toggle (watch?v=...&list=...)
              if (state.hasMixedVideoAndPlaylist && hasPreview) ...[
                const SizedBox(height: 16),
                HomeMixedVideoPlaylistToggle(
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
                  onCreateList: () => _createList(playlist),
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
                HomeBatchProgressBanner(
                  resolved: state.batchResolvedCount,
                  total: state.batchTotalCount,
                  tokens: tokens,
                ),
              ],

              // Music recognition: compact secondary row
              if (!hasPreview) ...[
                const SizedBox(height: 20),
                HomeRecognitionRow(tokens: tokens, onTap: openMusicRecognition),
              ],
            ],
          ),
        );
      },
    );
  }
}
