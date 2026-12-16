part of '../music_player_cubit.dart';

/// How many songs may remain before autoplay fetches more.
const int _radioLowWater = 3;

/// Max pages pulled in one go when a page only brings songs already queued.
const int _radioMaxPages = 3;

/// Same song under another videoId ("Official Audio", "Lyrics"...) maps to the
/// same key so autoplay does not queue it twice.
String _radioSongKey(VyroAudioTrack t) {
  String norm(String s) => s
      .toLowerCase()
      .replaceAll(
        RegExp(
          r'[\(\[][^\)\]]*(official|video|audio|lyrics?|letra|visuali[sz]er|hd|4k)[^\)\]]*[\)\]]',
        ),
        ' ',
      )
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
  return '${norm(t.title)}|${norm(t.displayArtist)}';
}

String _radioArtistKey(VyroAudioTrack t) =>
    t.displayArtist.trim().toLowerCase();

/// Reorders [items] so the same artist never plays more than twice in a row,
/// counting the last songs already in the queue ([tail]). Nothing is dropped.
List<VyroAudioTrack> _spreadRadioArtists(
  List<VyroAudioTrack> tail,
  List<VyroAudioTrack> items,
) {
  final recent = tail.map(_radioArtistKey).toList();
  final pending = List<VyroAudioTrack>.of(items);
  final out = <VyroAudioTrack>[];
  bool blocked(String key) =>
      key.isNotEmpty &&
      recent.length >= 2 &&
      recent[recent.length - 1] == key &&
      recent[recent.length - 2] == key;
  while (pending.isNotEmpty) {
    var i = pending.indexWhere((t) => !blocked(_radioArtistKey(t)));
    if (i < 0) i = 0; // only one artist left: nothing better to do
    final pick = pending.removeAt(i);
    out.add(pick);
    recent.add(_radioArtistKey(pick));
  }
  return out;
}

/// Round-robin merge of several ranked lists (first list leads each round).
List<VyroAudioTrack> _interleaveRadioLists(List<List<VyroAudioTrack>> lists) {
  final out = <VyroAudioTrack>[];
  final longest = lists.fold<int>(0, (m, l) => l.length > m ? l.length : m);
  for (var i = 0; i < longest; i++) {
    for (final l in lists) {
      if (i < l.length) out.add(l[i]);
    }
  }
  return out;
}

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
    _radioFillCount = 0;
    _radioUsedExtraSeeds.clear();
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
    _radioRetryGeneration++;
    _radioFetchGeneration++;
    _isFetchingRadio = false;
    if (!isClosed && state.isLoadingRadio) {
      emit(state.copyWith(isLoadingRadio: false));
    }
  }

  /// Songs from [tracks] not yet in the queue (by path, video id or song
  /// key), artist-spread, with their offline flag set.
  List<VyroAudioTrack> _freshRadioTracks(
    List<VyroAudioTrack> tracks,
    Set<String> cachedIds,
  ) {
    final paths = state.queue.map((t) => t.path).toSet();
    final videoIds = state.queue
        .map((t) => t.effectiveVideoId)
        .whereType<String>()
        .toSet();
    final songKeys = state.queue.map(_radioSongKey).toSet();
    final fresh = <VyroAudioTrack>[];
    for (final s in tracks) {
      final vid = s.effectiveVideoId;
      final key = _radioSongKey(s);
      if (paths.contains(s.path)) continue;
      if (vid != null && videoIds.contains(vid)) continue;
      if (songKeys.contains(key)) continue;
      paths.add(s.path);
      if (vid != null) videoIds.add(vid);
      songKeys.add(key);
      fresh.add(
        s.copyWith(isCachedOffline: cachedIds.contains(s.effectiveVideoId)),
      );
    }
    final tail = state.queue.length <= 2
        ? state.queue
        : state.queue.sublist(state.queue.length - 2);
    return _spreadRadioArtists(tail, _taste.rank(fresh));
  }

  /// Fetches more songs and, if nothing came back, tries again after a short
  /// backoff while the queue is still about to run dry.
  Future<void> _loadRadioWithRetry(String forPath) async {
    final gen = ++_radioRetryGeneration;
    for (var attempt = 0; ; attempt++) {
      final added = await loadMoreRadioTracks();
      if (added > 0 || isClosed) return;
      if (await _extendOffline()) return;
      if (attempt >= radioRetryDelays.length) return;
      await Future<void>.delayed(radioRetryDelays[attempt]);
      if (isClosed || gen != _radioRetryGeneration) return;
      // The next song runs its own check; only retry for the same one.
      if (!state.autoRadioEnabled || state.currentTrack?.path != forPath) {
        return;
      }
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

      final cachedIds = (await _playerService.getCachedVideoIds()).toSet();
      if (cancelled()) return 0;

      var pageTracks = page.tracks;
      if (_radioFillCount > 0) {
        final extras = await _extraSeedTracks(
          mainSeed: seedVid,
          current: state.currentTrack,
        );
        if (cancelled()) return 0;
        if (extras.isNotEmpty) {
          pageTracks = _interleaveRadioLists([page.tracks, ...extras]);
        }
      }
      var additions = _freshRadioTracks(pageTracks, cachedIds);

      // A page of songs already queued: ask for the next ones (bounded).
      var pages = 1;
      while (additions.isEmpty &&
          pages < _radioMaxPages &&
          (_radioContinuationToken ?? '').isNotEmpty) {
        pages++;
        final next = await _ytMusicService.getUpNextRadioPage(
          videoId: seedVid,
          continuationToken: _radioContinuationToken,
          limit: 25,
        );
        if (cancelled()) return 0;
        if (next.tracks.isEmpty) break;
        _radioContinuationToken = (next.continuationToken ?? '').isNotEmpty
            ? next.continuationToken
            : null;
        additions = _freshRadioTracks(next.tracks, cachedIds);
      }

      if (additions.isEmpty) return 0;

      _radioFillCount++;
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
    final remaining = state.queue.length - 1 - idx;
    if (remaining > _radioLowWater) return;

    if (_lastAutoRadioCheckedPath == current.path) return;
    _lastAutoRadioCheckedPath = current.path;
    // Saved files have no radio; without internet they still get a mix.
    unawaited(
      current.isStreamTrack
          ? _loadRadioWithRetry(current.path)
          : _extendOffline(),
    );
  }

  /// Saved songs (files on the device and fully cached streams).
  @override
  bool _playsOffline(VyroAudioTrack t) =>
      !t.isStreamTrack ||
      t.isCachedOffline ||
      _cachedVideoIdsSet.contains(t.effectiveVideoId);

  /// The next batch of saved songs: nothing already queued, recently heard
  /// ones last, skipped artists out and no artist three times in a row.
  @override
  List<VyroAudioTrack> _offlineMix() {
    final pool = state.libraryTracks.where(_playsOffline).toList()
      ..shuffle(_random);
    final fresh = _freshRadioTracks(pool, _cachedVideoIdsSet);
    final recent = state.recentPaths.take(10).toSet();
    return [
      ...fresh.where((t) => !recent.contains(t.path)),
      ...fresh.where((t) => recent.contains(t.path)),
    ].take(25).toList();
  }

  /// Appends saved songs when autoplay is on and there is no internet.
  Future<bool> _extendOffline() async {
    if (!state.autoRadioEnabled ||
        state.shuffleEnabled ||
        state.repeatMode == VyroRepeatMode.all) {
      return false;
    }
    if (await _onlineCheck() || isClosed) return false;
    if (state.libraryTracks.isEmpty) await refreshLibrary();
    if (isClosed) return false;
    final additions = _offlineMix();
    if (additions.isEmpty) return false;
    emit(state.copyWith(queue: [...state.queue, ...additions]));
    if (state.currentIndex >= 0) {
      _scheduleNextTrackPrefetch(state.currentIndex);
    }
    return true;
  }

  @override
  Future<void> _appendUpNextRadio(
    String seedVideoId, {
    bool requireSingleQueue = true,
  }) async {
    final gen = ++_radioRetryGeneration;
    if (await _appendUpNextRadioOnce(
      seedVideoId,
      requireSingleQueue: requireSingleQueue,
    )) {
      return;
    }
    if (await _extendOffline()) return;
    // Failed or came back empty: retry quietly in the background.
    unawaited(() async {
      for (final delay in radioRetryDelays) {
        await Future<void>.delayed(delay);
        if (isClosed ||
            gen != _radioRetryGeneration ||
            state.currentTrack?.effectiveVideoId != seedVideoId) {
          return;
        }
        if (await _appendUpNextRadioOnce(
          seedVideoId,
          requireSingleQueue: requireSingleQueue,
        )) {
          return;
        }
      }
    }());
  }

  /// One attempt. False only when it should be retried (network failure or
  /// nothing new); deliberate no-ops count as done.
  Future<bool> _appendUpNextRadioOnce(
    String seedVideoId, {
    bool requireSingleQueue = true,
  }) async {
    if (_isFetchingRadio) return false;
    if (isClosed) return true;
    _isFetchingRadio = true;
    final fetchGen = ++_radioFetchGeneration;
    bool cancelled() => isClosed || fetchGen != _radioFetchGeneration;
    emit(state.copyWith(isLoadingRadio: true));
    try {
      final page = await _ytMusicService.getUpNextRadioPage(
        videoId: seedVideoId,
        limit: 25,
      );
      if (cancelled()) return true;
      if (page.tracks.isEmpty) return false;
      if (state.currentTrack?.effectiveVideoId != seedVideoId) return true;
      if (requireSingleQueue && state.queue.length > 2) return true;

      _radioSeedVideoId = seedVideoId;
      if (page.continuationToken != null &&
          page.continuationToken!.isNotEmpty) {
        _radioContinuationToken = page.continuationToken;
      }

      final cachedIds = (await _playerService.getCachedVideoIds()).toSet();
      if (cancelled()) return true;

      final additions = _freshRadioTracks(page.tracks, cachedIds);
      if (cancelled()) return true;
      if (additions.isEmpty) return false;

      _radioFillCount++;
      emit(
        state.copyWith(
          queue: [...state.queue, ...additions],
          isLoadingRadio: false,
        ),
      );
      _scheduleNextTrackPrefetch(state.currentIndex);
      return true;
    } catch (_) {
      return false;
    } finally {
      if (fetchGen == _radioFetchGeneration) {
        _isFetchingRadio = false;
        if (!isClosed && state.isLoadingRadio) {
          emit(state.copyWith(isLoadingRadio: false));
        }
      }
    }
  }

  /// Radios of up to two other songs the listener likes (one favourite, one
  /// recent), so later autoplay batches reflect their taste and not only the
  /// song that started the radio. Each seed is used once per radio session.
  Future<List<List<VyroAudioTrack>>> _extraSeedTracks({
    required String? mainSeed,
    required VyroAudioTrack? current,
  }) async {
    String? vidOf(String path) =>
        path.startsWith('ytm://') ? path.substring(6) : null;
    final meta = SettingsService.instance.getCachedYtMusicTracks();
    final currentArtist = current == null
        ? ''
        : RadioTaste.keyOf(current.displayArtist);
    final queued = state.queue
        .map((t) => t.effectiveVideoId)
        .whereType<String>()
        .toSet();

    String? pick(List<String> paths, int window) {
      final candidates = <String>[];
      for (final path in paths.take(window)) {
        final vid = vidOf(path);
        if (vid == null ||
            vid == mainSeed ||
            queued.contains(vid) ||
            _radioUsedExtraSeeds.contains(vid)) {
          continue;
        }
        final artist = meta[vid]?['artist']?.toString() ?? '';
        if (artist.isNotEmpty &&
            (RadioTaste.keyOf(artist) == currentArtist ||
                _taste.scoreOf(artist) <= RadioTaste.dislikeAt)) {
          continue;
        }
        candidates.add(vid);
      }
      if (candidates.isEmpty) return null;
      return candidates[Random().nextInt(candidates.length)];
    }

    final favoriteSeed = pick(
      SettingsService.instance.getFavoriteTrackPaths().reversed.toList(),
      20,
    );
    final recentSeed = pick(SettingsService.instance.getRecentTrackPaths(), 10);
    final seeds = <String>[
      ?favoriteSeed,
      if (recentSeed != null && recentSeed != favoriteSeed) recentSeed,
    ];
    if (seeds.isEmpty) return const [];
    _radioUsedExtraSeeds.addAll(seeds);

    final pages = await Future.wait(
      seeds.map((vid) async {
        try {
          final page = await _ytMusicService
              .getUpNextRadioPage(videoId: vid, limit: 25)
              .timeout(const Duration(seconds: 6));
          return page.tracks.take(10).toList();
        } catch (_) {
          return <VyroAudioTrack>[];
        }
      }),
    );
    return pages.where((p) => p.isNotEmpty).toList();
  }

  // ─── Taste learning ───────────────────────────────────────────────────────

  void _saveTaste() {
    unawaited(
      SettingsService.instance.setRadioTasteJson(_taste.toJsonString()),
    );
  }

  /// The listener moved on by hand: a quick skip counts against the artist; a
  /// skip late in the song says nothing.
  @override
  void _noteManualSkip() {
    final track = state.currentTrack;
    if (track == null || !track.isStreamTrack) return;
    if (state.position < const Duration(seconds: 30)) {
      _taste.recordSkip(track.displayArtist);
      _saveTaste();
    }
  }

  /// The song played through (or the engine moved on by itself).
  @override
  void _noteListened() {
    final track = state.currentTrack;
    if (track == null || !track.isStreamTrack) return;
    _taste.recordListen(track.displayArtist);
    _saveTaste();
  }

  @override
  void _noteFavorited(String path) {
    final track = state.queue.firstWhere(
      (t) => t.path == path,
      orElse: () => state.currentTrack?.path == path
          ? state.currentTrack!
          : const VyroAudioTrack(path: '', title: ''),
    );
    if (track.path.isEmpty || !track.isStreamTrack) return;
    _taste.recordFavorite(track.displayArtist);
    _saveTaste();
  }
}
