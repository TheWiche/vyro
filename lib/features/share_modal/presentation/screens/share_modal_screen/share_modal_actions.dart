// ignore_for_file: invalid_use_of_protected_member
part of '../share_modal_screen.dart';

/// Metadata resolution and task enqueueing of [_ShareModalScreenState].
extension _ShareModalActions on _ShareModalScreenState {
  Future<MediaMetadata> _resolveSpotifyTrackMetadata(
    String spotifyUrl, {
    void Function(MediaMetadata partial)? onProgress,
  }) async {
    final track = await _spotifyExtractor.fetchTrackInfo(spotifyUrl);
    final displayTitle = track.artist.isNotEmpty
        ? '${track.artist} - ${track.title}'
        : track.title;
    onProgress?.call(
      MediaMetadata(
        url: spotifyUrl,
        title: displayTitle,
        author: track.artist.isNotEmpty ? track.artist : 'Spotify',
        duration: track.duration,
        thumbnailUrl: track.thumbnailUrl,
        platform: 'Spotify → YouTube',
        analysisStage: AnalysisStage.basicInfo,
      ),
    );

    final match = await _youtubeExtractor.searchTrackOnYoutube(
      track.artist,
      track.title,
    );
    if (match == null) {
      throw Exception('No se encontró "$displayTitle" en YouTube.');
    }

    final meta = await _youtubeExtractor.fetchMetadataProgressive(
      match.url,
      onProgress: (partial) {
        onProgress?.call(
          partial.copyWith(
            title: displayTitle,
            author: track.artist.isNotEmpty ? track.artist : partial.author,
            thumbnailUrl: track.thumbnailUrl ?? partial.thumbnailUrl,
            platform: 'Spotify → YouTube',
          ),
        );
      },
    );
    return meta.copyWith(
      title: displayTitle,
      author: track.artist.isNotEmpty ? track.artist : meta.author,
      thumbnailUrl: track.thumbnailUrl ?? meta.thumbnailUrl,
      platform: 'Spotify → YouTube',
    );
  }

  Future<MediaMetadata?> _loadMetadataDirect(String url) async {
    if (SpotifyExtractor.isSpotifyUrl(url)) {
      return _resolveSpotifyTrackMetadata(url);
    }
    if (YoutubeExtractor.isYoutubeUrl(url)) {
      return _youtubeExtractor.fetchMetadata(YoutubeExtractor.cleanUrl(url));
    }
    return _genericExtractor.fetchMetadata(url);
  }

  Future<void> _enqueueAndHandleClose({
    required String url,
    required MediaMetadata? metadata,
    bool? forceAutoClose,
  }) async {
    if (widget.onEnqueueTask == null) {
      await PermissionService.instance.requestStoragePermission();
      await PermissionService.instance.requestNotificationPermission();
    }

    final taskId = _uuid.v4();
    final notifId = taskId.hashCode.abs() % 100000;

    final videoOpt = _activeVideoOption(metadata);
    final audioOpt = _activeAudioOption(metadata);

    final effectiveExt = _selectedMediaType == MediaType.audio
        ? (audioOpt?.extension ?? _audioFormat.extensionName)
        : (videoOpt?.container ?? 'mp4');

    final effectiveQuality = _selectedMediaType == MediaType.video
        ? (videoOpt?.quality ?? _selectedQuality)
        : _selectedQuality;

    final specSummary = _selectedMediaType == MediaType.audio
        ? audioOpt?.specSummary
        : videoOpt?.specSummary;

    final title =
        metadata?.title ?? 'Descarga_${DateTime.now().millisecondsSinceEpoch}';
    final initialTotalBytes = _selectedMediaType == MediaType.audio
        ? (audioOpt?.sizeBytes ?? metadata?.audioSizeBytes ?? 0)
        : (videoOpt?.totalSizeBytes ?? metadata?.videoSizeBytes ?? 0);

    final effectiveUrl = (metadata != null && metadata.url.isNotEmpty)
        ? metadata.url
        : url;

    final task = DownloadTask(
      id: taskId,
      notificationId: notifId,
      url: effectiveUrl,
      title: title,
      author: metadata?.author,
      thumbnailUrl: metadata?.thumbnailUrl,
      mediaType: _selectedMediaType,
      quality: effectiveQuality,
      fileExtension: effectiveExt,
      videoItag: _selectedMediaType == MediaType.video
          ? videoOpt?.videoItag
          : null,
      audioItag: _selectedMediaType == MediaType.audio
          ? audioOpt?.itag
          : videoOpt?.audioItag,
      audioLanguage: audioOpt?.trackLanguage,
      specSummary: specSummary,
      totalBytes: initialTotalBytes,
      createdAt: DateTime.now(),
      status: DownloadStatus.queued,
    );

    if (widget.onEnqueueTask != null) {
      await widget.onEnqueueTask!(task);
    } else {
      await BackgroundService.instance.enqueueTask(task);
    }

    if (!mounted) return;

    final shouldClose =
        forceAutoClose ?? SettingsService.instance.getAutoCloseShareModal();

    if (shouldClose) {
      setState(() {
        _isSubmitting = false;
        _queuedSuccess = true;
      });
      await Future.delayed(const Duration(milliseconds: 220));
      await _closeModal();
    } else {
      setState(() {
        _isSubmitting = false;
        _queuedSuccess = true;
      });
    }
  }
}
