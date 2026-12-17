part of '../music_player_cubit.dart';

/// Library scan and music cache management.
mixin _CacheMixin on _MusicPlayerCubitBase {
  @override
  Future<void> refreshLibrary({
    List<DownloadTask> completedAudioTasks = const [],
  }) async {
    emit(state.copyWith(isScanning: true, clearError: true));
    try {
      final localTracks = await LocalAudioLibraryScanner.loadLibrary(
        playerService: _playerService,
        completedAudioTasks: completedAudioTasks,
      );
      final cachedIds = await _playerService.getCachedVideoIds();
      final cacheStats = await _playerService.getMusicCacheStats();
      if (isClosed) return;

      final cachedIdSet = cachedIds.toSet();
      _cachedVideoIdsSet
        ..clear()
        ..addAll(cachedIdSet);
      final cachedMeta = SettingsService.instance.getCachedYtMusicTracks();
      final cachedTracks = <VyroAudioTrack>[];
      for (final vid in cachedIds) {
        final rawMap = cachedMeta[vid];
        if (rawMap != null) {
          cachedTracks.add(
            VyroAudioTrack.fromJsonMap(rawMap).copyWith(
              videoId: vid,
              isOnlineTrack: true,
              isCachedOffline: true,
            ),
          );
        } else {
          cachedTracks.add(
            VyroAudioTrack(
              path: 'ytm://$vid',
              videoId: vid,
              title: 'Canción guardada ($vid)',
              isOnlineTrack: true,
              isCachedOffline: true,
            ),
          );
        }
      }

      final combined = <VyroAudioTrack>[
        ...localTracks,
        ...cachedTracks.where(
          (ct) => !localTracks.any((lt) => lt.path == ct.path),
        ),
      ]..sort((a, b) => b.modifiedMs.compareTo(a.modifiedMs));

      final syncedExplore = state.exploreTracks
          .map(
            (t) => t.copyWith(
              isCachedOffline: cachedIdSet.contains(t.effectiveVideoId),
            ),
          )
          .toList();

      final favs = SettingsService.instance.getFavoriteTrackPaths().toSet();
      final recents = SettingsService.instance.getRecentTrackPaths();
      final updatedQueue = state.queue.isEmpty ? combined : state.queue;
      emit(
        state.copyWith(
          libraryTracks: combined,
          exploreTracks: syncedExplore,
          queue: updatedQueue,
          favoritePaths: favs,
          recentPaths: recents,
          cacheSizeBytes: cacheStats.sizeBytes,
          cacheLimitMb: cacheStats.limitMb,
          cachedTrackCount: cacheStats.count,
          isScanning: false,
        ),
      );
      unawaited(_backfillCovers(completedAudioTasks));
    } catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isScanning: false,
          errorMessage: 'No se pudo cargar la biblioteca.',
        ),
      );
    }
  }

  /// Songs downloaded before covers were written into the file get theirs now,
  /// while the download history still knows where each cover lives. Quiet and
  /// one at a time; the next library scan shows the result.
  Future<void> _backfillCovers(List<DownloadTask> tasks) async {
    for (final task in tasks) {
      if (isClosed) return;
      final path = task.savedPath;
      final thumbnail = task.thumbnailUrl;
      if (task.mediaType != MediaType.audio ||
          path == null ||
          path.isEmpty ||
          thumbnail == null ||
          thumbnail.isEmpty) {
        continue;
      }
      final added = await SongTagger.backfill(
        path,
        title: task.title,
        author: task.author,
        thumbnailUrl: thumbnail,
      );
      if (added && Platform.isAndroid) {
        await NativePlatformService.instance.scanMediaFile(
          path,
          mimeType: 'audio/mp4',
        );
      }
    }
  }

  @override
  Future<void> refreshCacheStats() async {
    try {
      final stats = await _playerService.getMusicCacheStats();
      final cachedIds = (await _playerService.getCachedVideoIds()).toSet();
      _cachedVideoIdsSet
        ..clear()
        ..addAll(cachedIds);
      if (isClosed) return;
      final syncedExplore = state.exploreTracks
          .map(
            (t) => t.copyWith(
              isCachedOffline: cachedIds.contains(t.effectiveVideoId),
            ),
          )
          .toList();
      final syncedLibrary = state.libraryTracks.map((t) {
        if (!t.isStreamTrack) return t;
        return t.copyWith(
          isCachedOffline: cachedIds.contains(t.effectiveVideoId),
        );
      }).toList();
      emit(
        state.copyWith(
          cacheSizeBytes: stats.sizeBytes,
          cacheLimitMb: stats.limitMb,
          cachedTrackCount: stats.count,
          exploreTracks: syncedExplore,
          libraryTracks: syncedLibrary,
        ),
      );
    } catch (_) {}
  }

  Future<void> setCacheLimitMb(int limitMb) async {
    final clamped = limitMb.clamp(100, 4096);
    await SettingsService.instance.setMusicCacheLimitMb(clamped);
    await _playerService.setMusicCacheLimitMb(
      SettingsService.instance.getEffectiveMusicCacheLimitMb(),
    );
    await refreshCacheStats();
  }

  /// Turns the "Usar caché de canciones" switch on/off, live.
  ///
  /// Off: the player stops writing the song cache (limit 0) and pending byte
  /// prefetch is cancelled. Library songs the user saved and songs already
  /// cached are untouched (use [clearMusicCache] to delete the latter).
  Future<void> setCacheEnabled(bool enabled) async {
    await SettingsService.instance.setCacheEnabled(enabled);
    if (!enabled) _cancelCachePrefetch();
    try {
      await _playerService.setMusicCacheLimitMb(
        SettingsService.instance.getEffectiveMusicCacheLimitMb(),
      );
    } catch (_) {}
    await refreshCacheStats();
  }

  /// Cancels pending byte prefetch (song cache off).
  void _cancelCachePrefetch() {
    _nextPrefetchTimer?.cancel();
  }

  Future<void> clearMusicCache() async {
    _nextPrefetchTimer?.cancel();
    _cachedVideoIdsSet.clear();
    _resolvedStreamCache.clear();
    await _playerService.clearMusicCache();
    await SettingsService.instance.clearCachedYtMusicTracks();
    if (isClosed) return;
    final remainingLocal = state.libraryTracks
        .where((t) => !t.isStreamTrack)
        .toList();
    final updatedQueue = state.queue.where((t) => !t.isStreamTrack).toList();
    final currentRemoved = state.currentTrack?.isStreamTrack ?? false;
    emit(
      state.copyWith(
        libraryTracks: remainingLocal,
        exploreTracks: state.exploreTracks
            .map((t) => t.copyWith(isCachedOffline: false))
            .toList(),
        queue: updatedQueue,
        currentIndex: currentRemoved ? -1 : state.currentIndex,
        isPlaying: currentRemoved ? false : state.isPlaying,
        isBuffering: false,
        position: currentRemoved ? Duration.zero : state.position,
        cacheSizeBytes: 0,
        cachedTrackCount: 0,
      ),
    );
    _refreshPreload();
  }

  @override
  void _scheduleCacheStatsRefresh() {
    _cacheRefreshTimer?.cancel();
    _cacheRefreshTimer = Timer(const Duration(seconds: 3), () {
      if (!isClosed) {
        unawaited(refreshCacheStats());
      }
    });
  }
}
