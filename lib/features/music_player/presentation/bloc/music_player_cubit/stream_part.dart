part of '../music_player_cubit.dart';

/// Stream URL resolution, warm-up and prefetch.
mixin _StreamPrefetchMixin on _MusicPlayerCubitBase {
  @override
  Future<PlaybackStreamInfo> _resolveStreamInfo(String videoId) {
    final cached = _resolvedStreamCache[videoId];
    if (cached != null) return Future<PlaybackStreamInfo>.value(cached);

    final inflight = _inflightStreamResolutions[videoId];
    if (inflight != null) return inflight;

    final quality = SettingsService.instance.getStreamingQuality();
    final customResolver = streamResolver;
    final Future<PlaybackStreamInfo> rawFuture = customResolver != null
        ? customResolver(videoId, quality)
        : (_ownedExtractor ??= YoutubeExtractor())
              .resolveAudioStreamForPlayback(videoId, quality: quality);

    final tracked = rawFuture
        .then((info) {
          if (_resolvedStreamCache.length >= 100) {
            _resolvedStreamCache.remove(_resolvedStreamCache.keys.first);
          }
          _resolvedStreamCache[videoId] = info;
          return info;
        })
        .whenComplete(() {
          _inflightStreamResolutions.remove(videoId);
        });

    _inflightStreamResolutions[videoId] = tracked;
    return tracked;
  }

  @override
  void _warmTopExploreUrls(
    List<VyroAudioTrack> tracks, {
    int urlLimit = 3,
    int bytePrefetchLimit = 0,
  }) {
    if (isClosed || tracks.isEmpty || _pendingPostReadyGeneration != null) {
      return;
    }
    final candidates = tracks
        .where(
          (t) =>
              t.isStreamTrack &&
              !t.isCachedOffline &&
              t.effectiveVideoId != null &&
              !_resolvedStreamCache.containsKey(t.effectiveVideoId),
        )
        .take(urlLimit)
        .toList();
    if (candidates.isEmpty) return;

    final gen = ++_exploreWarmupGeneration;
    unawaited(_runExploreWarmup(candidates, bytePrefetchLimit, gen));
  }

  Future<void> _runExploreWarmup(
    List<VyroAudioTrack> candidates,
    int bytePrefetchLimit,
    int warmupGen,
  ) async {
    for (int i = 0; i < candidates.length; i++) {
      if (isClosed ||
          warmupGen != _exploreWarmupGeneration ||
          _pendingPostReadyGeneration != null) {
        return;
      }
      final vid = candidates[i].effectiveVideoId;
      if (vid == null || vid.isEmpty) continue;
      try {
        final info = await _resolveStreamInfo(vid);
        if (isClosed ||
            warmupGen != _exploreWarmupGeneration ||
            _pendingPostReadyGeneration != null) {
          return;
        }
        if (i < bytePrefetchLimit && _cacheEnabled) {
          unawaited(
            _playerService.prefetchStream(
              videoId: vid,
              streamUrl: info.streamUrl,
              userAgent: info.userAgent,
              maxBytes: 262144,
            ),
          );
        }
      } catch (_) {}
    }
  }

  void prewarmConnections() {
    unawaited(_ytMusicService.warmUp());
    if (streamResolver != null) return;
    YoutubeExtractor.warmUpConnections();
  }

  void warmVisibleExploreTracks(List<VyroAudioTrack> visibleTracks) {
    if (_pendingPostReadyGeneration != null) return;
    _warmTopExploreUrls(visibleTracks, urlLimit: 3, bytePrefetchLimit: 0);
  }

  List<VyroAudioTrack> _upcomingQueueTargets(
    int currentIndex, {
    int count = 2,
  }) {
    final len = state.queue.length;
    if (currentIndex < 0 || len <= 1) return const [];
    final targets = <VyroAudioTrack>[];
    final seenVids = <String>{};
    final currentVid = state.queue[currentIndex].effectiveVideoId;
    if (currentVid != null) seenVids.add(currentVid);

    for (int offset = 1; offset <= count; offset++) {
      int idx = currentIndex + offset;
      if (idx >= len) {
        if (state.repeatMode == VyroRepeatMode.all) {
          idx = idx % len;
        } else {
          break;
        }
      }
      if (idx == currentIndex) continue;
      final candidate = state.queue[idx];
      final vid = candidate.effectiveVideoId;
      if (candidate.isStreamTrack &&
          vid != null &&
          vid.isNotEmpty &&
          !_cachedVideoIdsSet.contains(vid) &&
          seenVids.add(vid)) {
        targets.add(candidate);
      }
    }
    return targets;
  }

  @override
  void _scheduleNextTrackPrefetch(int currentIndex) {
    // Queue changed: keep the engine's preloaded next item in sync (independent
    // of the disk cache switch below).
    _refreshPreload();
    _nextPrefetchTimer?.cancel();
    if (!_cacheEnabled) return;
    final targets = _upcomingQueueTargets(currentIndex, count: 2);
    if (targets.isEmpty) return;

    _nextPrefetchTimer = Timer(const Duration(milliseconds: 250), () {
      if (isClosed) return;
      unawaited(_prefetchTargetsSequentially(targets));
    });
  }

  Future<void> _prefetchTargetsSequentially(
    List<VyroAudioTrack> targets,
  ) async {
    for (final track in targets) {
      if (isClosed || !_cacheEnabled) return;
      final vid = track.effectiveVideoId;
      if (vid == null || vid.isEmpty) continue;
      try {
        final info = await _resolveStreamInfo(vid);
        if (isClosed || !_cacheEnabled) return;
        await _playerService.prefetchStream(
          videoId: vid,
          streamUrl: info.streamUrl,
          userAgent: info.userAgent,
          maxBytes: 262144,
        );
      } catch (_) {}
    }
  }
}
