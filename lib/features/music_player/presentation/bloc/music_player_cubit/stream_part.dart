part of '../music_player_cubit.dart';

/// Stream URL resolution, warm-up and prefetch.
mixin _StreamPrefetchMixin on _MusicPlayerCubitBase {
  @override
  Future<PlaybackStreamInfo> _resolveStreamInfo(String videoId) {
    var cached = _resolvedStreamCache[videoId];
    if (cached != null && streamUrlExpiresSoon(cached.streamUrl)) {
      _resolvedStreamCache.remove(videoId);
      _ownedExtractor?.invalidatePlaybackStream(videoId);
      cached = null;
    }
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
          // Sent before the URL is handed back, so the engine has the level of
          // the song by the time it starts it.
          final Object player = _playerService;
          if (player is VyroLoudnessPlayer) {
            unawaited(
              player.setStreamGain(videoId, volumeGainFor(info.loudnessDb)),
            );
          }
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

  /// Builds the native song-cache index and player classes shortly after
  /// start-up, once the first frames are out, so the first tap on a song does
  /// not pay for them (this is why only the first song felt slow).
  void _scheduleEngineWarmUp() {
    final service = _playerService;
    if (service is! VyroPlayerWarmable) return;
    Timer(const Duration(milliseconds: 1500), () {
      if (isClosed) return;
      unawaited((service as VyroPlayerWarmable).warmUp());
    });
  }

  /// Two quiet retries per song per minute before the person hears about it.
  @override
  bool _claimStreamRetry(String path) {
    final now = DateTime.now();
    final last = _streamRetryAt;
    if (_streamRetryPath != path ||
        last == null ||
        now.difference(last) >= const Duration(seconds: 60)) {
      _streamRetries = 0;
    }
    if (_streamRetries >= 2) return false;
    _streamRetryPath = path;
    _streamRetryAt = now;
    _streamRetries++;
    return true;
  }

  /// Every resolved URL, the YouTube visitor id and the open connections are
  /// dropped: what restarting the app used to do.
  @override
  void _resetStreamSession() {
    _resolvedStreamCache.clear();
    _inflightStreamResolutions.clear();
    YoutubePlaybackResolver.resetSession();
    _ownedExtractor?.close();
    _ownedExtractor = null;
  }

  /// A stream that fails to open usually has a stale cache entry or a dead URL
  /// (network change, update, expiry). Purge both and retry with a fresh one.
  /// Saved data (favorites, playlists, downloads, settings) is not touched.
  bool _recoverFromStreamError(String message) {
    final track = state.currentTrack;
    if (track == null || !track.isStreamTrack) return false;
    final vid = track.effectiveVideoId;
    if (vid == null || vid.isEmpty) return false;
    // A complete copy saved for offline is never thrown away: it may be all
    // there is without internet. The flag alone is not proof (restored songs
    // carry it even when nothing was cached), the engine's list is.
    if (track.isCachedOffline && _cachedVideoIdsSet.contains(vid)) {
      return false;
    }
    final lower = message.toLowerCase();
    if (lower.contains('audio filter') || lower.contains('audio output')) {
      return false;
    }
    if (!_claimStreamRetry(track.path)) return false;
    final index = state.currentIndex;
    final resumeAt = state.position;
    _resetStreamSession();
    _cachedVideoIdsSet.remove(vid);
    if (track.isCachedOffline) {
      final queue = [...state.queue];
      queue[index] = track.copyWith(isCachedOffline: false);
      emit(state.copyWith(queue: queue));
    }
    unawaited(() async {
      final service = _playerService;
      if (service is VyroPlayerWarmable) {
        await (service as VyroPlayerWarmable).purgeStreamCache(vid);
      }
      if (isClosed || state.currentIndex != index) return;
      await _startTrackAt(index);
      // Carry on where the song broke off, not from the beginning.
      if (isClosed ||
          state.currentIndex != index ||
          state.errorMessage != null ||
          resumeAt < const Duration(seconds: 3)) {
        return;
      }
      await seekTo(resumeAt);
    }());
    return true;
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
