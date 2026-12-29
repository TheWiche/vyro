part of '../music_player_cubit.dart';

/// The next track the engine has accepted for gapless hand-over.
class _PreloadedNext {
  final int index;
  final String path;
  const _PreloadedNext({required this.index, required this.path});
}

/// True when a YouTube stream URL (`expire=<epoch seconds>`) is gone or about
/// to be within [margin]. URLs without an `expire` parameter are never stale.
bool streamUrlExpiresSoon(
  String url, {
  DateTime? now,
  Duration margin = const Duration(minutes: 15),
}) {
  final raw = Uri.tryParse(url)?.queryParameters['expire'];
  final seconds = int.tryParse(raw ?? '');
  if (seconds == null) return false;
  final expiry = DateTime.fromMillisecondsSinceEpoch(
    seconds * 1000,
    isUtc: true,
  );
  return expiry.difference((now ?? DateTime.now()).toUtc()) < margin;
}

/// Gapless next-track preloading, manual-skip fast path and the optional
/// fade between songs. The engine prepares the next item in memory (bounded
/// buffer); nothing here depends on the on-disk song cache.
mixin _PreloadMixin on _MusicPlayerCubitBase {
  VyroGaplessPlayer? get _gapless {
    final Object player = _playerService;
    return player is VyroGaplessPlayer ? player : null;
  }

  Future<void> _syncCrossfadeOnStart() async {
    try {
      _crossfadeSeconds = SettingsService.instance.getCrossfadeSeconds();
      await _gapless?.setCrossfadeSeconds(_crossfadeSeconds);
    } catch (_) {}
    try {
      await _gapless?.setSkipSilenceBetweenTracks(
        SettingsService.instance.getSkipSilenceBetweenTracks(),
      );
    } catch (_) {}
    try {
      await _loudness?.setNormalizeVolume(
        SettingsService.instance.getNormalizeVolume(),
      );
    } catch (_) {}
  }

  VyroLoudnessPlayer? get _loudness {
    final Object player = _playerService;
    return player is VyroLoudnessPlayer ? player : null;
  }

  /// Persists and applies "Nivelar volumen entre canciones", live.
  Future<void> setNormalizeVolume(bool enabled) async {
    await SettingsService.instance.setNormalizeVolume(enabled);
    try {
      await _loudness?.setNormalizeVolume(enabled);
    } catch (_) {}
  }

  /// Persists and applies "Omitir silencios entre canciones", live.
  Future<void> setSkipSilenceBetweenTracks(bool enabled) async {
    await SettingsService.instance.setSkipSilenceBetweenTracks(enabled);
    try {
      await _gapless?.setSkipSilenceBetweenTracks(enabled);
    } catch (_) {}
  }

  /// Persists and applies the fade between songs (0 = gapless only), live.
  Future<void> setCrossfadeSeconds(int seconds) async {
    final value = normalizeCrossfadeSeconds(seconds);
    _crossfadeSeconds = value;
    await SettingsService.instance.setCrossfadeSeconds(value);
    try {
      await _gapless?.setCrossfadeSeconds(value);
    } catch (_) {}
    // The engine queues the next song differently with and without a fade.
    _preloaded = null;
    _schedulePreload();
  }

  int get crossfadeSeconds => _crossfadeSeconds;

  @override
  void _resetPreloadState() {
    _preloadTimer?.cancel();
    _preloadGeneration++;
    _preloadEligible = false;
    _preloaded = null;
    _enginePreloadMaybe = false;
    _plannedShuffleNext = null;
    _plannedShufflePath = null;
  }

  /// Shuffle target, chosen ahead of time so the preloaded item is the one
  /// "next" really plays.
  @override
  int _pickShuffleNext() {
    final queue = state.queue;
    final cur = state.currentIndex;
    // Shuffle never jumps over the songs queued by hand.
    if (cur >= 0 &&
        cur + 1 < queue.length &&
        state.queuedPaths.contains(queue[cur + 1].path)) {
      return cur + 1;
    }
    final planned = _plannedShuffleNext;
    if (planned != null &&
        planned != cur &&
        planned < queue.length &&
        queue[planned].path == _plannedShufflePath) {
      return planned;
    }
    int next;
    do {
      next = _random.nextInt(queue.length);
    } while (next == cur);
    _plannedShuffleNext = next;
    _plannedShufflePath = queue[next].path;
    return next;
  }

  /// Index that follows the current track on its own (auto-advance), or null
  /// when playback should end / be handled by the normal completion path.
  int? _planNextIndex() {
    final queue = state.queue;
    final cur = state.currentIndex;
    if (cur < 0 || cur >= queue.length || queue.length < 2) return null;
    if (state.repeatMode == VyroRepeatMode.one ||
        state.sleepAfterCurrentTrack) {
      return null;
    }
    if (state.shuffleEnabled) return _pickShuffleNext();
    if (cur + 1 < queue.length) return cur + 1;
    if (state.repeatMode == VyroRepeatMode.all) return 0;
    return null;
  }

  /// Track that will start on its own when the current one ends: the same
  /// plan the gapless preload follows (null for repeat-one, sleep-after-track,
  /// a lone track or the last track without repeat). Drives the "Siguiente"
  /// card of the full player.
  VyroAudioTrack? get upNextTrack {
    final idx = _planNextIndex();
    final queue = state.queue;
    if (idx == null || idx < 0 || idx >= queue.length) return null;
    return queue[idx];
  }

  @override
  void _schedulePreload({bool withDelay = false}) {
    _preloadTimer?.cancel();
    if (isClosed || _gapless == null || !_preloadEligible) return;
    if (withDelay && _preloadDelay > Duration.zero) {
      _preloadTimer = Timer(_preloadDelay, () {
        if (!isClosed) unawaited(_syncPreload());
      });
      return;
    }
    unawaited(_syncPreload());
  }

  /// Call whenever the queue, shuffle, repeat or sleep mode changed: keeps the
  /// engine's next item equal to what "next" will play.
  @override
  void _refreshPreload() {
    if (isClosed || _gapless == null || !_preloadEligible) return;
    final pre = _preloaded;
    if (pre != null) {
      final idx = _planNextIndex();
      final queue = state.queue;
      if (idx != null &&
          idx == pre.index &&
          idx < queue.length &&
          queue[idx].path == pre.path) {
        return;
      }
    }
    unawaited(_syncPreload());
  }

  Future<void> _dropPreloaded() async {
    _preloaded = null;
    if (!_enginePreloadMaybe) return;
    _enginePreloadMaybe = false;
    try {
      await _gapless?.clearPreloadedNext();
    } catch (_) {}
  }

  Future<PlaybackStreamInfo> _resolveFreshStreamInfo(String videoId) {
    final cached = _resolvedStreamCache[videoId];
    if (cached != null && streamUrlExpiresSoon(cached.streamUrl)) {
      _resolvedStreamCache.remove(videoId);
    }
    return _resolveStreamInfo(videoId);
  }

  Future<void> _syncPreload() async {
    final gapless = _gapless;
    if (gapless == null || isClosed) return;
    final gen = ++_preloadGeneration;
    bool stale() => isClosed || gen != _preloadGeneration;

    final idx = _preloadEligible ? _planNextIndex() : null;
    if (idx == null) {
      await _dropPreloaded();
      return;
    }
    final track = state.queue[idx];
    final existing = _preloaded;
    if (existing != null &&
        existing.index == idx &&
        existing.path == track.path) {
      return;
    }
    // Whatever the engine holds is no longer the right "next".
    if (existing != null) {
      await _dropPreloaded();
      if (stale()) return;
    }

    var accepted = false;
    try {
      if (track.isStreamTrack) {
        final vid = track.effectiveVideoId;
        if (vid == null || vid.isEmpty) return;
        final cachedLocally =
            _cachedVideoIdsSet.contains(vid) || track.isCachedOffline;
        PlaybackStreamInfo? info;
        try {
          info = await _resolveFreshStreamInfo(vid);
        } catch (_) {
          if (!cachedLocally) return;
        }
        if (stale()) return;
        _enginePreloadMaybe = true;
        accepted = await gapless.preloadNext(
          videoId: vid,
          streamUrl: info?.streamUrl,
          userAgent: info?.userAgent,
          title: track.title,
          artist: track.displayArtist,
          album: track.album,
          thumbnailUrl: track.thumbnailUrl,
          durationMs: track.durationMs,
        );
      } else {
        _enginePreloadMaybe = true;
        accepted = await gapless.preloadNext(
          filePath: track.path,
          title: track.title,
          artist: track.displayArtist,
          album: track.album,
          artworkPath: track.artworkPath,
          durationMs: track.durationMs,
        );
      }
    } catch (_) {
      accepted = false;
    }
    if (stale()) return;
    _preloaded = accepted ? _PreloadedNext(index: idx, path: track.path) : null;
    if (!accepted) _enginePreloadMaybe = false;
  }

  /// Engine moved on by itself to the preloaded item: update the UI/state
  /// without calling play again.
  void _onAutoAdvanced(NativePlayerStateEvent event) {
    final queue = state.queue;
    final cur = state.currentIndex;
    final pre = _preloaded;
    int? idx;
    if (pre != null &&
        pre.index < queue.length &&
        queue[pre.index].path == event.path) {
      idx = pre.index;
    } else {
      // Race with a queue edit: adopt the closest matching track after the
      // current one (wrapping), if any.
      for (var step = 1; step <= queue.length; step++) {
        final candidate = (cur + step) % queue.length;
        if (queue[candidate].path == event.path) {
          idx = candidate;
          break;
        }
      }
    }
    if (idx == null) {
      // Unknown track playing: fall back to the normal path (never silent).
      _preloaded = null;
      _enginePreloadMaybe = false;
      unawaited(_handleTrackCompleted());
      return;
    }
    _lastAutoAdvanceAt = DateTime.now();
    _noteListened();
    _adoptTrackAt(idx, event);
  }

  void _adoptTrackAt(int idx, NativePlayerStateEvent event) {
    idx = _settleQueueAt(idx);
    final track = state.queue[idx];
    _resetPreloadState();
    _nextPrefetchTimer?.cancel();
    emit(
      state.copyWith(
        currentIndex: idx,
        position: event.position,
        duration: event.duration > Duration.zero
            ? event.duration
            : track.duration,
        isPlaying: true,
        isBuffering: false,
        clearError: true,
      ),
    );
    _pendingPostReadyGeneration = _playGeneration;
    _onPlaybackReadyConfirmed(_playGeneration);
  }

  /// Manual "next" onto the already preloaded item. False = not possible, the
  /// caller must play from scratch.
  @override
  Future<bool> _tryAdvanceToPreloaded(int nextIndex) async {
    final gapless = _gapless;
    final pre = _preloaded;
    final queue = state.queue;
    if (gapless == null ||
        pre == null ||
        pre.index != nextIndex ||
        nextIndex >= queue.length ||
        queue[nextIndex].path != pre.path) {
      return false;
    }
    final generation = ++_playGeneration;
    _exploreWarmupGeneration++;
    _resetPreloadState();
    NativePlayerStateEvent? event;
    try {
      event = await gapless.skipToPreloaded(fade: _crossfadeSeconds > 0);
    } catch (_) {
      event = null;
    }
    if (isClosed || generation != _playGeneration) return true;
    if (event == null) return false;
    _lastAutoAdvanceAt = null;
    _adoptTrackAt(nextIndex, event);
    return true;
  }

  /// Engine errors right around a gapless hand-over (typically an expired or
  /// rejected preloaded URL) are retried once from scratch with a fresh URL.
  bool _recoverFromPreloadError() {
    if (state.currentTrack == null) return false;
    int? target;
    final advancedAt = _lastAutoAdvanceAt;
    if (advancedAt != null &&
        DateTime.now().difference(advancedAt) < const Duration(seconds: 8)) {
      target = state.currentIndex;
    } else {
      final pre = _preloaded;
      if (pre != null &&
          state.duration > Duration.zero &&
          state.duration - state.position <= const Duration(seconds: 20)) {
        target = pre.index;
      }
    }
    if (target == null || target < 0 || target >= state.queue.length) {
      return false;
    }
    final track = state.queue[target];
    if (_preloadRecoveryPath == track.path) return false;
    _preloadRecoveryPath = track.path;
    final vid = track.effectiveVideoId;
    if (vid != null) _resolvedStreamCache.remove(vid);
    _lastAutoAdvanceAt = null;
    unawaited(_startTrackAt(target));
    return true;
  }
}
