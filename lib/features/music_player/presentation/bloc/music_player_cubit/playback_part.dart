part of '../music_player_cubit.dart';

/// Track start, transport controls and favorites.
mixin _PlaybackMixin on _MusicPlayerCubitBase {
  /// Plays [track] as part of a list. The list replaces what was playing, but
  /// the songs added to the queue by hand stay and play right after it.
  @override
  Future<void> playTrack(
    VyroAudioTrack track, {
    List<VyroAudioTrack>? queue,
    String? contextName,
    String? contextId,
  }) async {
    // Picked from the queue itself: jump there, nothing is rebuilt.
    if (identical(queue, state.queue)) {
      final at = state.queue.indexWhere((t) => t.path == track.path);
      if (at >= 0) return playQueueIndex(at);
    }
    final baseQueue = (queue != null && queue.isNotEmpty)
        ? queue
        : (track.isStreamTrack &&
              state.exploreTracks.any((t) => t.path == track.path))
        ? state.exploreTracks
        : state.libraryTracks;
    final workingQueue = baseQueue.any((t) => t.path == track.path)
        ? List<VyroAudioTrack>.from(baseQueue)
        : <VyroAudioTrack>[track, ...baseQueue];
    final waiting = state.queue
        .where(
          (t) => state.queuedPaths.contains(t.path) && t.path != track.path,
        )
        .toList();
    final waitingPaths = waiting.map((t) => t.path).toSet();
    workingQueue.removeWhere((t) => waitingPaths.contains(t.path));
    final idx = workingQueue.indexWhere((t) => t.path == track.path);
    if (idx < 0) return;
    final listSize = workingQueue.length;
    workingQueue.insertAll(idx + 1, waiting);

    _resetRadioSession();
    final seedFromTrack = track.isStreamTrack && listSize <= 2;
    _radioSeedVideoId = seedFromTrack ? track.effectiveVideoId : null;

    emit(
      state.copyWith(
        queue: workingQueue,
        currentIndex: idx,
        queuedPaths: waitingPaths,
        suggestedPaths: const {},
        clearContext: true,
        contextName: contextName,
        contextId: contextId,
        clearError: true,
      ),
    );
    _pendingUpNextSeedVideoId = (state.autoRadioEnabled && seedFromTrack)
        ? track.effectiveVideoId
        : null;
    await _startTrackAt(idx);
  }

  /// Plays a song picked on its own (a search result) without throwing the
  /// queue away: it goes right after the current one. Only the similar songs
  /// still ahead are dropped, to be replaced by ones that match the new song.
  @override
  Future<void> playNow(VyroAudioTrack track) async {
    final queue = state.queue;
    final cur = state.currentIndex;
    if (cur < 0 || cur >= queue.length) {
      return playTrack(track, queue: [track]);
    }
    final current = queue[cur];
    if (current.path == track.path) return _startTrackAt(cur);

    final stale = state.suggestedPaths;
    final next = <VyroAudioTrack>[
      for (var i = 0; i < queue.length; i++)
        if (queue[i].path != track.path &&
            (i <= cur || !stale.contains(queue[i].path)))
          queue[i],
    ];
    final at = next.indexWhere((t) => t.path == current.path) + 1;
    next.insert(at, track);
    final queued = {...state.queuedPaths}..remove(track.path);
    final listGoesOn = next.skip(at + 1).any((t) => !queued.contains(t.path));
    final kept = next.map((t) => t.path).toSet()..remove(track.path);

    _resetRadioSession();
    final seedFromTrack = track.isStreamTrack && !listGoesOn;
    _radioSeedVideoId = seedFromTrack ? track.effectiveVideoId : null;

    emit(
      state.copyWith(
        queue: next,
        currentIndex: at,
        queuedPaths: queued,
        suggestedPaths: stale.intersection(kept),
        clearError: true,
      ),
    );
    _pendingUpNextSeedVideoId = (state.autoRadioEnabled && seedFromTrack)
        ? track.effectiveVideoId
        : null;
    await _startTrackAt(at);
  }

  /// Forgets the autoplay session of the previous song, including a fetch
  /// still on its way.
  void _resetRadioSession() {
    _cancelRadioFetch();
    _radioContinuationToken = null;
    _radioFillCount = 0;
    _radioUsedExtraSeeds.clear();
    _lastAutoRadioCheckedPath = null;
  }

  @override
  Future<void> _startTrackAt(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    index = _settleQueueAt(index);
    final track = state.queue[index];
    final generation = ++_playGeneration;
    _exploreWarmupGeneration++;
    _nextPrefetchTimer?.cancel();
    _resetPreloadState();
    _pendingPostReadyGeneration = generation;

    try {
      final vid = track.effectiveVideoId;
      final bool isCachedInMemory =
          track.isStreamTrack &&
          vid != null &&
          (_cachedVideoIdsSet.contains(vid) || track.isCachedOffline);

      emit(
        state.copyWith(
          currentIndex: index,
          position: Duration.zero,
          duration: track.duration,
          isPlaying: true,
          isBuffering: track.isStreamTrack && !isCachedInMemory,
          clearError: true,
        ),
      );

      late final NativePlayerStateEvent nativeState;
      if (track.isStreamTrack) {
        if (vid == null || vid.isEmpty) {
          throw Exception('ID de canción no válido');
        }

        if (isCachedInMemory) {
          try {
            nativeState = await _playerService.playStream(
              videoId: vid,
              streamUrl: null,
              title: track.title,
              artist: track.displayArtist,
              album: track.album,
              thumbnailUrl: track.thumbnailUrl,
              durationMs: track.durationMs,
            );
          } catch (_) {
            _cachedVideoIdsSet.remove(vid);
            final info = await _resolveStreamInfo(vid);
            if (isClosed || generation != _playGeneration) return;
            nativeState = await _playerService.playStream(
              videoId: vid,
              streamUrl: info.streamUrl,
              userAgent: info.userAgent,
              title: track.title,
              artist: track.displayArtist,
              album: track.album,
              thumbnailUrl: track.thumbnailUrl,
              durationMs: track.durationMs,
            );
          }
        } else {
          final info = await _resolveStreamInfo(vid);
          if (isClosed || generation != _playGeneration) return;
          nativeState = await _playerService.playStream(
            videoId: vid,
            streamUrl: info.streamUrl,
            userAgent: info.userAgent,
            title: track.title,
            artist: track.displayArtist,
            album: track.album,
            thumbnailUrl: track.thumbnailUrl,
            durationMs: track.durationMs,
          );
        }

        // Not marked as cached here: only part of it may be on disk. The
        // engine says which songs are complete (see refreshCacheStats).
      } else {
        nativeState = await _playerService.playFile(
          track.path,
          title: track.title,
          artist: track.displayArtist,
          album: track.album,
          artworkPath: track.artworkPath,
          durationMs: track.durationMs,
        );
      }

      if (isClosed || generation != _playGeneration) return;

      emit(
        state.copyWith(
          currentIndex: index,
          isPlaying: nativeState.isPlaying,
          isBuffering: nativeState.isBuffering,
          position: nativeState.position,
          duration: nativeState.duration > Duration.zero
              ? nativeState.duration
              : track.duration,
        ),
      );

      if (!nativeState.isBuffering && nativeState.isPlaying) {
        _onPlaybackReadyConfirmed(generation);
      }
    } catch (e) {
      if (isClosed || generation != _playGeneration) return;
      if (_pendingPostReadyGeneration == generation) {
        _pendingPostReadyGeneration = null;
      }
      _pendingUpNextSeedVideoId = null;
      if (await _continueOffline(index, generation)) return;
      if (isClosed || generation != _playGeneration) return;
      // A dropped or dead connection: try again with a fresh one.
      if (track.isStreamTrack &&
          isNetworkError(e) &&
          _claimStreamRetry(track.path)) {
        _resetStreamSession();
        await _startTrackAt(index);
        return;
      }
      emit(
        state.copyWith(
          isPlaying: false,
          isBuffering: false,
          errorMessage:
              'No se pudo reproducir "${track.title}". ${friendlyError(e, fallback: 'Vuelve a intentarlo.')}',
        ),
      );
    }
  }

  /// The song at [index] needs internet and there is none: jump to the next
  /// saved one instead of stopping at an error. False when it does not apply.
  Future<bool> _continueOffline(int index, int generation) async {
    if (!state.autoRadioEnabled ||
        index >= state.queue.length ||
        _playsOffline(state.queue[index]) ||
        await _onlineCheck()) {
      return false;
    }
    if (isClosed || generation != _playGeneration) return false;
    var next = state.queue.indexWhere(_playsOffline, index + 1);
    if (next < 0) {
      if (state.libraryTracks.isEmpty) await refreshLibrary();
      if (isClosed || generation != _playGeneration) return false;
      final additions = _offlineMix();
      if (additions.isEmpty) return false;
      next = state.queue.length;
      _appendSuggestions(additions);
    }
    final path = state.queue[next].path;
    await _startTrackAt(next);
    if (!isClosed && state.currentTrack?.path == path) {
      emit(
        state.copyWith(
          errorMessage: 'Sin internet. Sigue tu música guardada.',
        ),
      );
    }
    return true;
  }

  @override
  void _onPlaybackReadyConfirmed(int generation) {
    if (isClosed ||
        generation != _playGeneration ||
        _pendingPostReadyGeneration != generation) {
      return;
    }
    _pendingPostReadyGeneration = null;

    final idx = state.currentIndex;
    final track = state.currentTrack;
    if (track == null || idx < 0) return;

    if (track.isStreamTrack) {
      final vid = track.effectiveVideoId;
      if (vid != null && vid.isNotEmpty) {
        unawaited(
          SettingsService.instance.saveCachedYtMusicTrack(
            vid,
            track.toJsonMap(),
          ),
        );
      }
      _scheduleCacheStatsRefresh();

      final seedVid = _pendingUpNextSeedVideoId;
      _pendingUpNextSeedVideoId = null;
      if (seedVid != null && seedVid == vid && _nothingElseAhead) {
        unawaited(_appendUpNextRadio(seedVid));
      } else {
        _maybeAppendAutoRadioForIndex(idx);
      }

      _scheduleNextTrackPrefetch(idx);
    } else {
      _maybeAppendAutoRadioForIndex(idx);
    }

    // Playing stably: prepare the next track for a gapless hand-over (works
    // with the song cache off; the engine only buffers a bounded amount).
    if (_preloadRecoveryPath != null && _preloadRecoveryPath != track.path) {
      _preloadRecoveryPath = null;
    }
    _preloadEligible = true;
    _schedulePreload(withDelay: true);

    unawaited(_recordPlaybackMetadata(track, generation));
  }

  Future<void> _recordPlaybackMetadata(
    VyroAudioTrack track,
    int generation,
  ) async {
    try {
      final results = await Future.wait<dynamic>([
        _playerService.getEqualizerInfo(),
        SettingsService.instance.recordRecentTrackPath(track.path),
      ]);
      if (isClosed || generation != _playGeneration) return;
      final eqInfo = results[0] as EqualizerHardwareInfo;
      emit(
        state.copyWith(
          recentPaths: SettingsService.instance.getRecentTrackPaths(),
          eqMinLevelMb: eqInfo.minLevelMb,
          eqMaxLevelMb: eqInfo.maxLevelMb,
          eqCenterFreqsHz: eqInfo.centerFreqsHz,
        ),
      );
    } catch (_) {}
  }

  @override
  Future<void> togglePlayPause() async {
    if (state.currentTrack == null) {
      if (state.libraryTracks.isNotEmpty) {
        await playTrack(state.libraryTracks.first, queue: state.libraryTracks);
      }
      return;
    }

    if (state.isPlaying) {
      await _playerService.pause();
      if (!isClosed) emit(state.copyWith(isPlaying: false));
    } else {
      await _playerService.resume();
      if (!isClosed) emit(state.copyWith(isPlaying: true));
    }
  }

  @override
  Future<void> seekTo(Duration position) async {
    final maxDurMs = max(
      state.duration.inMilliseconds,
      state.currentTrack?.durationMs ?? 0,
    );
    final safePos = Duration(
      milliseconds: maxDurMs > 0
          ? position.inMilliseconds.clamp(0, maxDurMs)
          : max(0, position.inMilliseconds),
    );
    _isSeeking = true;
    emit(state.copyWith(position: safePos));
    try {
      await _playerService.seekTo(safePos);
    } finally {
      _isSeeking = false;
    }
  }

  @override
  Future<void> nextTrack({bool fromAutoComplete = false}) async {
    if (state.queue.isEmpty) return;
    if (fromAutoComplete) {
      _noteListened();
    } else {
      _noteManualSkip();
    }
    int nextIndex;
    if (state.shuffleEnabled && state.queue.length > 1) {
      nextIndex = _pickShuffleNext();
    } else if (state.currentIndex + 1 < state.queue.length) {
      nextIndex = state.currentIndex + 1;
    } else if (state.repeatMode == VyroRepeatMode.all || !fromAutoComplete) {
      nextIndex = 0;
    } else {
      return;
    }
    if (!fromAutoComplete && await _tryAdvanceToPreloaded(nextIndex)) return;
    await _startTrackAt(nextIndex);
  }

  Future<void> previousTrack() async {
    if (state.queue.isEmpty) return;
    if (state.position.inSeconds > 3) {
      await seekTo(Duration.zero);
      return;
    }
    // First song and no repeat: start it again instead of jumping to the end.
    if (state.currentIndex <= 0 && state.repeatMode != VyroRepeatMode.all) {
      await seekTo(Duration.zero);
      return;
    }
    final prevIndex = state.currentIndex > 0
        ? state.currentIndex - 1
        : state.queue.length - 1;
    await _startTrackAt(prevIndex);
  }

  void toggleShuffle() {
    emit(state.copyWith(shuffleEnabled: !state.shuffleEnabled));
    _plannedShuffleNext = null;
    _refreshPreload();
  }

  void cycleRepeatMode() {
    final nextMode = switch (state.repeatMode) {
      VyroRepeatMode.off => VyroRepeatMode.all,
      VyroRepeatMode.all => VyroRepeatMode.one,
      VyroRepeatMode.one => VyroRepeatMode.off,
    };
    emit(state.copyWith(repeatMode: nextMode));
    _refreshPreload();
  }

  Future<void> toggleFavorite(String path) async {
    final nowFavorite = await SettingsService.instance.toggleFavoriteTrackPath(
      path,
    );
    if (isClosed) return;
    if (nowFavorite) _noteFavorited(path);
    emit(
      state.copyWith(
        favoritePaths: SettingsService.instance.getFavoriteTrackPaths().toSet(),
      ),
    );
  }

  @override
  Future<void> stop() async {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _resetPreloadState();
    await _playerService.stop();
    if (!isClosed) {
      emit(
        state.copyWith(
          isPlaying: false,
          position: Duration.zero,
          currentIndex: -1,
          clearSleepTimer: true,
          sleepAfterCurrentTrack: false,
        ),
      );
    }
  }
}
