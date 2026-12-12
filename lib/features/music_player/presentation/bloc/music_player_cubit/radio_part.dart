part of '../music_player_cubit.dart';

/// Autoplay ("Reproducción automática"): similar-songs queueing.
mixin _RadioMixin on _MusicPlayerCubitBase {
  /// Plays a track tapped from online search results.
  ///
  /// When autoplay is on, starts a similar-songs
  /// radio seeded from [track] immediately (instead of queuing unrelated search
  /// results). Otherwise plays through [searchResults].
  Future<void> playFromSearch(
    VyroAudioTrack track, {
    required List<VyroAudioTrack> searchResults,
  }) async {
    if (state.autoRadioEnabled && (track.effectiveVideoId ?? '').isNotEmpty) {
      await startSimilarRadio(track);
      return;
    }
    await playTrack(track, queue: searchResults);
  }

  /// Starts playing [track] as a single-track queue and fills Up Next with
  /// similar tracks from YouTube Music Radio (`RDAMVM<videoId>`).
  Future<void> startSimilarRadio(VyroAudioTrack track) async {
    _radioContinuationToken = null;
    _lastAutoRadioCheckedPath = null;
    var seedVid = track.effectiveVideoId;

    if (seedVid == null || seedVid.isEmpty) {
      await playTrack(track, queue: [track]);
      try {
        final query = '${track.title} ${track.displayArtist}'.trim();
        final matches = await _ytMusicService.searchSongs(query, limit: 1);
        if (isClosed) return;
        seedVid = matches.firstOrNull?.effectiveVideoId;
      } catch (_) {}
      if (seedVid != null &&
          seedVid.isNotEmpty &&
          state.currentTrack?.path == track.path) {
        _radioSeedVideoId = seedVid;
        await _appendUpNextRadio(seedVid, requireSingleQueue: false);
      }
      return;
    }

    _radioSeedVideoId = seedVid;
    await playTrack(track, queue: [track]);
    // Explicit user request: follow with similar music even if autoplay is off.
    if (!state.autoRadioEnabled && state.currentTrack?.path == track.path) {
      unawaited(_appendUpNextRadio(seedVid, requireSingleQueue: false));
    }
  }

  /// Toggles autoplay ("Reproducción automática"), see [setAutoplayEnabled].
  Future<void> toggleAutoRadio() => setAutoplayEnabled(!state.autoRadioEnabled);

  /// Persists and applies autoplay live. When ON near the end of an online
  /// queue it fetches more music right away; when OFF any in-flight fetch is
  /// cancelled (already-appended tracks stay in the queue).
  Future<void> setAutoplayEnabled(bool enabled) async {
    if (enabled == state.autoRadioEnabled) {
      await SettingsService.instance.setAutoplayEnabled(enabled);
      return;
    }
    if (!enabled) {
      _cancelRadioFetch();
      _pendingUpNextSeedVideoId = null;
    }
    await SettingsService.instance.setAutoplayEnabled(enabled);
    if (isClosed) return;
    emit(
      state.copyWith(
        autoRadioEnabled: enabled,
        isLoadingRadio: enabled ? state.isLoadingRadio : false,
      ),
    );
    if (enabled && state.currentIndex >= 0) {
      _lastAutoRadioCheckedPath = null;
      _maybeAppendAutoRadioForIndex(state.currentIndex);
    }
    _refreshPreload();
  }

  void _cancelRadioFetch() {
    _radioFetchGeneration++;
    _isFetchingRadio = false;
    if (!isClosed && state.isLoadingRadio) {
      emit(state.copyWith(isLoadingRadio: false));
    }
  }

  /// Appends another batch of similar radio tracks to the end of the queue.
  /// Returns the number of newly added tracks.
  @override
  Future<int> loadMoreRadioTracks() async {
    if (_isFetchingRadio || isClosed || state.queue.isEmpty) return 0;

    final fallbackTrack = state.queue.lastWhere(
      (t) => (t.effectiveVideoId ?? '').isNotEmpty,
      orElse: () => state.currentTrack ?? state.queue.last,
    );
    final seedVid = _radioSeedVideoId ?? fallbackTrack.effectiveVideoId;
    if ((seedVid == null || seedVid.isEmpty) &&
        (_radioContinuationToken == null || _radioContinuationToken!.isEmpty)) {
      return 0;
    }

    _isFetchingRadio = true;
    final fetchGen = ++_radioFetchGeneration;
    bool cancelled() => isClosed || fetchGen != _radioFetchGeneration;
    emit(state.copyWith(isLoadingRadio: true));
    try {
      var page = await _ytMusicService.getUpNextRadioPage(
        videoId: seedVid,
        continuationToken: _radioContinuationToken,
        limit: 25,
      );
      if (cancelled()) return 0;

      // If continuation exhausted or returned duplicates only, re-seed from the
      // last track in the queue so radio continues seamlessly.
      if (page.tracks.isEmpty &&
          _radioContinuationToken != null &&
          fallbackTrack.effectiveVideoId != null) {
        _radioContinuationToken = null;
        page = await _ytMusicService.getUpNextRadioPage(
          videoId: fallbackTrack.effectiveVideoId,
          limit: 25,
        );
        if (cancelled()) return 0;
      }

      if (page.continuationToken != null &&
          page.continuationToken!.isNotEmpty) {
        _radioContinuationToken = page.continuationToken;
      }

      final existingPaths = state.queue.map((t) => t.path).toSet();
      final existingVideoIds = state.queue
          .map((t) => t.effectiveVideoId)
          .whereType<String>()
          .toSet();
      final cachedIds = (await _playerService.getCachedVideoIds()).toSet();
      if (cancelled()) return 0;

      final additions = page.tracks
          .where((s) {
            if (existingPaths.contains(s.path)) return false;
            final vid = s.effectiveVideoId;
            if (vid != null && existingVideoIds.contains(vid)) return false;
            return true;
          })
          .map((s) {
            return s.copyWith(
              isCachedOffline: cachedIds.contains(s.effectiveVideoId),
            );
          })
          .toList();

      if (additions.isEmpty) return 0;

      emit(
        state.copyWith(
          queue: [...state.queue, ...additions],
          isLoadingRadio: false,
        ),
      );
      if (state.currentIndex >= 0) {
        _scheduleNextTrackPrefetch(state.currentIndex);
      }
      return additions.length;
    } catch (_) {
      return 0;
    } finally {
      if (fetchGen == _radioFetchGeneration) {
        _isFetchingRadio = false;
        if (!isClosed && state.isLoadingRadio) {
          emit(state.copyWith(isLoadingRadio: false));
        }
      }
    }
  }

  @override
  void _maybeAppendAutoRadioForIndex(int idx) {
    if (!state.autoRadioEnabled ||
        state.shuffleEnabled ||
        state.repeatMode == VyroRepeatMode.all ||
        _isFetchingRadio) {
      return;
    }
    if (idx < 0 || idx >= state.queue.length) return;
    final current = state.queue[idx];
    if (!current.isStreamTrack) return;

    final remaining = state.queue.length - 1 - idx;
    if (remaining > 1) return;

    if (_lastAutoRadioCheckedPath == current.path) return;
    _lastAutoRadioCheckedPath = current.path;
    unawaited(loadMoreRadioTracks());
  }

  @override
  Future<void> _appendUpNextRadio(
    String seedVideoId, {
    bool requireSingleQueue = true,
  }) async {
    if (_isFetchingRadio || isClosed) return;
    _isFetchingRadio = true;
    final fetchGen = ++_radioFetchGeneration;
    bool cancelled() => isClosed || fetchGen != _radioFetchGeneration;
    emit(state.copyWith(isLoadingRadio: true));
    try {
      final page = await _ytMusicService.getUpNextRadioPage(
        videoId: seedVideoId,
        limit: 25,
      );
      if (cancelled() || page.tracks.isEmpty) return;
      if (state.currentTrack?.effectiveVideoId != seedVideoId) return;
      if (requireSingleQueue && state.queue.length > 2) return;

      _radioSeedVideoId = seedVideoId;
      if (page.continuationToken != null &&
          page.continuationToken!.isNotEmpty) {
        _radioContinuationToken = page.continuationToken;
      }

      final existingPaths = state.queue.map((t) => t.path).toSet();
      final existingVideoIds = state.queue
          .map((t) => t.effectiveVideoId)
          .whereType<String>()
          .toSet();
      final cachedIds = (await _playerService.getCachedVideoIds()).toSet();
      if (cancelled()) return;

      final additions = page.tracks
          .where((s) {
            if (existingPaths.contains(s.path)) return false;
            final vid = s.effectiveVideoId;
            if (vid != null && existingVideoIds.contains(vid)) return false;
            return true;
          })
          .map(
            (s) => s.copyWith(
              isCachedOffline: cachedIds.contains(s.effectiveVideoId),
            ),
          )
          .toList();
      if (additions.isEmpty || cancelled()) return;

      emit(
        state.copyWith(
          queue: [...state.queue, ...additions],
          isLoadingRadio: false,
        ),
      );
      _scheduleNextTrackPrefetch(state.currentIndex);
    } catch (_) {
    } finally {
      if (fetchGen == _radioFetchGeneration) {
        _isFetchingRadio = false;
        if (!isClosed && state.isLoadingRadio) {
          emit(state.copyWith(isLoadingRadio: false));
        }
      }
    }
  }
}
