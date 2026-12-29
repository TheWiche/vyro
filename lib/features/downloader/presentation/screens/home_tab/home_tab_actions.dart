// ignore_for_file: invalid_use_of_protected_member
part of '../home_tab.dart';

/// Download-enqueue actions of [HomeTabState] (permissions, queue events,
/// confirmation toasts).
extension _HomeTabActions on HomeTabState {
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
        'Selecciona al menos una canción de la lista.',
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

    // A Spotify list also becomes a list of the app.
    final makesList =
        playlist.isSpotifySource &&
        _selectedMediaType == MediaType.audio &&
        _createList(playlist, announce: false);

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
      makesList
          ? 'Creando la lista y descargando $selectedCount canciones ($label)...'
          : playlist.isSpotifySource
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

  /// Saves the selected songs as a list of the app, found and added one by
  /// one in the background. False when there is no player to hold it.
  bool _createList(PlaylistPreview playlist, {bool announce = true}) {
    final items = playlist.items.where((i) => i.selected).toList();
    if (items.isEmpty) return false;
    final MusicPlayerCubit player;
    try {
      player = context.read<MusicPlayerCubit>();
    } catch (_) {
      return false;
    }
    final downloads = context.read<DownloadBloc>();
    final name = playlist.title;
    void open(String id) =>
        VyroCollectionDetailScreen.openLocalPlaylist(context, id);

    unawaited(
      player
          .importPlaylist(
            name: name,
            sourceUrl: playlist.sourceUrl,
            songs: [
              for (final item in items) () => downloads.findPlaylistSong(item),
            ],
            onCreated: (created) {
              if (!announce || !mounted) return;
              VyroToast.show(
                context,
                'Creando la lista "${created.name}"...',
                actionLabel: 'Ver',
                onAction: () => open(created.id),
              );
            },
          )
          .then((result) {
            if (!mounted || result.cancelled) return;
            if (result.found == 0) {
              VyroToast.show(
                context,
                'No se encontró ninguna canción de "$name". '
                'Revisa tu conexión.',
                isError: true,
              );
              return;
            }
            VyroToast.show(
              context,
              result.missing == 0
                  ? 'Lista "$name" completa: ${result.found} canciones'
                  : 'Lista "$name": ${result.found} canciones, '
                        '${result.missing} sin encontrar',
              actionLabel: 'Ver',
              onAction: () => open(result.playlistId),
            );
          }),
    );
    return true;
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
}
