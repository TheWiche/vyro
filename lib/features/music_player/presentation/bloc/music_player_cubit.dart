import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/services/settings_service.dart';
import '../../../downloader/data/datasources/youtube_extractor.dart';
import '../../../downloader/data/models/download_task.dart';
import '../../data/datasources/vyro_audio_player_service.dart';
import '../../data/datasources/windows_audio_player_service.dart';
import '../../data/datasources/yt_music_service.dart';
import '../../data/models/vyro_audio_track.dart';
import 'music_player_state.dart';

typedef PlaybackStreamResolver = Future<PlaybackStreamInfo> Function(
  String videoId,
  StreamingAudioQuality quality,
);

/// Curated audiophile Equalizer presets normalized in decibels [-6 dB .. +6 dB]
/// and scaled proportionally onto the Android device's actual Equalizer band count & range.
class VyroEqPreset {
  final String name;
  final List<double> gainsDb; // 5 anchor bands: Sub/Bass, LowMid, Mid, UpperMid, Treble
  final int recommendedBass;
  final int recommendedVirtualizer;

  const VyroEqPreset({
    required this.name,
    required this.gainsDb,
    this.recommendedBass = 0,
    this.recommendedVirtualizer = 0,
  });
}

const List<VyroEqPreset> kVyroEqualizerPresets = [
  VyroEqPreset(name: 'Plano', gainsDb: [0, 0, 0, 0, 0]),
  VyroEqPreset(
    name: 'Bass Boost',
    gainsDb: [6.5, 4.0, 0.5, 0.0, 1.0],
    recommendedBass: 550,
  ),
  VyroEqPreset(
    name: 'Pop',
    gainsDb: [-1.0, 2.5, 4.5, 3.0, -1.0],
    recommendedVirtualizer: 200,
  ),
  VyroEqPreset(
    name: 'Rock',
    gainsDb: [4.5, 2.0, -1.5, 3.0, 5.0],
    recommendedBass: 300,
    recommendedVirtualizer: 250,
  ),
  VyroEqPreset(
    name: 'Electrónica',
    gainsDb: [5.5, 3.0, 0.0, 2.5, 5.0],
    recommendedBass: 450,
    recommendedVirtualizer: 400,
  ),
  VyroEqPreset(
    name: 'Hip Hop',
    gainsDb: [6.0, 4.5, 0.0, 1.5, 3.0],
    recommendedBass: 600,
  ),
  VyroEqPreset(
    name: 'Vocal',
    gainsDb: [-2.0, 1.0, 5.0, 4.0, 1.5],
  ),
  VyroEqPreset(
    name: 'Clásica',
    gainsDb: [3.5, 1.5, 0.0, 2.5, 4.0],
    recommendedVirtualizer: 350,
  ),
  VyroEqPreset(
    name: 'Acústica',
    gainsDb: [2.5, 2.0, 1.5, 3.0, 3.5],
    recommendedVirtualizer: 180,
  ),
];

class MusicPlayerCubit extends Cubit<MusicPlayerState> {
  final VyroAudioPlayerService _playerService;
  final YtMusicService _ytMusicService;
  final PlaybackStreamResolver? streamResolver;
  YoutubeExtractor? _ownedExtractor;
  final Random _random = Random();
  StreamSubscription<NativePlayerStateEvent>? _stateSub;
  StreamSubscription<String>? _remoteSub;
  StreamSubscription<String>? _errorSub;
  Timer? _sleepTimer;
  Timer? _eqPersistTimer;
  Timer? _cacheRefreshTimer;
  Timer? _nextPrefetchTimer;
  final Set<String> _cachedVideoIdsSet = <String>{};
  final Map<String, PlaybackStreamInfo> _resolvedStreamCache = {};
  final Map<String, Future<PlaybackStreamInfo>> _inflightStreamResolutions = {};
  bool _isSeeking = false;
  int _playGeneration = 0;
  int _searchGeneration = 0;
  int _exploreWarmupGeneration = 0;
  int? _pendingPostReadyGeneration;
  String? _pendingUpNextSeedVideoId;
  String? _radioSeedVideoId;
  String? _radioContinuationToken;
  String? _lastAutoRadioCheckedPath;
  bool _isFetchingRadio = false;

  MusicPlayerCubit({
    VyroAudioPlayerService? playerService,
    YtMusicService? ytMusicService,
    this.streamResolver,
  })  : _playerService = playerService ??
            (Platform.isWindows
                ? WindowsAudioPlayerService()
                : NativeAndroidAudioPlayerService()),
        _ytMusicService = ytMusicService ?? YtMusicService(),
        super(
          MusicPlayerState(
            localPlaylists: SettingsService.instance
                .getLocalPlaylists()
                .map(VyroLocalPlaylist.fromJsonMap)
                .where((p) => p.id.isNotEmpty)
                .toList(),
            favoritePaths: SettingsService.instance.getFavoriteTrackPaths().toSet(),
            recentPaths: SettingsService.instance.getRecentTrackPaths(),
            cacheLimitMb: SettingsService.instance.getMusicCacheLimitMb(),
            autoRadioEnabled: SettingsService.instance.getAutoRadioSimilar(),
            playbackSpeed: SettingsService.instance.getPlaybackSpeed(),
            equalizerEnabled: SettingsService.instance.getEqualizerEnabled(),
            equalizerPresetName: SettingsService.instance.getEqualizerPreset(),
            eqBandLevelsMb: SettingsService.instance.getEqualizerBandsMb(),
            bassBoostStrength: SettingsService.instance.getBassBoostStrength(),
            virtualizerStrength:
                SettingsService.instance.getVirtualizerStrength(),
            loudnessGainMb: SettingsService.instance.getLoudnessGainMb(),
          ),
        ) {
    _stateSub = _playerService.stateStream.listen(_onNativeStateChanged);
    _remoteSub = _playerService.remoteCommandStream.listen(_onRemoteCommand);
    _errorSub = _playerService.errorStream.listen(_onNativePlayerError);
    unawaited(_syncPersistedAudioEffectsToEngine());
    unawaited(_syncCacheLimitOnStart());
  }

  Future<void> _syncCacheLimitOnStart() async {
    try {
      final limit = SettingsService.instance.getMusicCacheLimitMb();
      await _playerService.setMusicCacheLimitMb(limit);
      await refreshCacheStats();
    } catch (_) {}
  }

  void _onNativePlayerError(String message) {
    if (isClosed) return;
    emit(
      state.copyWith(
        isPlaying: false,
        isBuffering: false,
        errorMessage: message,
      ),
    );
  }

  void _onRemoteCommand(String cmd) {
    if (isClosed) return;
    switch (cmd) {
      case 'next':
        unawaited(nextTrack());
      case 'previous':
        unawaited(previousTrack());
      case 'stop':
        unawaited(stop());
    }
  }

  Future<void> _syncPersistedAudioEffectsToEngine() async {
    try {
      final info = await _playerService.getEqualizerInfo();
      await _playerService.setEqualizerEnabled(state.equalizerEnabled);
      if (state.eqBandLevelsMb.isNotEmpty) {
        await _playerService.setAllEqualizerBands(state.eqBandLevelsMb);
      }
      await _playerService.setBassBoost(state.bassBoostStrength);
      await _playerService.setVirtualizer(state.virtualizerStrength);
      await _playerService.setLoudnessGain(state.loudnessGainMb);
      await _playerService.setPlaybackSpeed(state.playbackSpeed);

      if (isClosed) return;
      emit(
        state.copyWith(
          eqMinLevelMb: info.minLevelMb,
          eqMaxLevelMb: info.maxLevelMb,
          eqCenterFreqsHz: info.centerFreqsHz,
          eqBandLevelsMb: state.eqBandLevelsMb.length == info.centerFreqsHz.length
              ? state.eqBandLevelsMb
              : List<int>.filled(info.centerFreqsHz.length, 0),
        ),
      );
    } catch (_) {}
  }

  void _onNativeStateChanged(NativePlayerStateEvent event) {
    if (isClosed) return;
    final activeTrack = state.currentTrack;
    if (activeTrack == null) return;
    if (event.path != null && event.path != activeTrack.path) return;

    if (event.completed) {
      unawaited(_handleTrackCompleted());
      return;
    }

    if (_isSeeking) return;

    emit(
      state.copyWith(
        isPlaying: event.isPlaying,
        isBuffering: event.isBuffering,
        position: event.position,
        duration: event.duration > Duration.zero
            ? event.duration
            : activeTrack.duration,
      ),
    );

    if (!event.isBuffering &&
        event.isPlaying &&
        _pendingPostReadyGeneration == _playGeneration) {
      _onPlaybackReadyConfirmed(_playGeneration);
    }
  }

  Future<void> _handleTrackCompleted() async {
    if (isClosed) return;
    if (state.sleepAfterCurrentTrack) {
      emit(
        state.copyWith(
          isPlaying: false,
          position: Duration.zero,
          sleepAfterCurrentTrack: false,
        ),
      );
      return;
    }

    if (state.repeatMode == VyroRepeatMode.one && state.currentTrack != null) {
      await _startTrackAt(state.currentIndex);
      return;
    }

    final hasNext = state.currentIndex + 1 < state.queue.length;
    if (hasNext ||
        state.shuffleEnabled ||
        state.repeatMode == VyroRepeatMode.all) {
      await nextTrack(fromAutoComplete: true);
      return;
    }

    if (state.autoRadioEnabled && state.currentTrack != null) {
      final loaded = await loadMoreRadioTracks();
      if (isClosed) return;
      if (loaded > 0 && state.currentIndex + 1 < state.queue.length) {
        await nextTrack(fromAutoComplete: true);
        return;
      }
    }

    emit(
      state.copyWith(
        isPlaying: false,
        position: Duration.zero,
      ),
    );
  }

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
              title: 'Pista en caché ($vid)',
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
    } catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isScanning: false,
          errorMessage: 'No se pudo cargar la biblioteca: $e',
        ),
      );
    }
  }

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
    await _playerService.setMusicCacheLimitMb(clamped);
    await refreshCacheStats();
  }

  Future<void> clearMusicCache() async {
    _nextPrefetchTimer?.cancel();
    _cachedVideoIdsSet.clear();
    _resolvedStreamCache.clear();
    await _playerService.clearMusicCache();
    await SettingsService.instance.clearCachedYtMusicTracks();
    if (isClosed) return;
    final remainingLocal =
        state.libraryTracks.where((t) => !t.isStreamTrack).toList();
    final updatedQueue =
        state.queue.where((t) => !t.isStreamTrack).toList();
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
  }

  Future<void> searchOnlineMusic(
    String query, {
    String? categoryId,
    YtMusicSearchFilter? filter,
  }) async {
    final trimmed = query.trim();
    final activeFilter = filter ?? state.exploreFilter;
    final gen = ++_searchGeneration;

    if (trimmed.isEmpty) {
      emit(
        state.copyWith(
          exploreQuery: '',
          exploreTracks: const [],
          exploreCollections: const [],
          exploreFilter: activeFilter,
          clearExploreContinuation: true,
          isSearchingOnline: false,
          isLoadingMoreOnline: false,
          clearError: true,
        ),
      );
      return;
    }

    emit(
      state.copyWith(
        exploreQuery: trimmed,
        exploreFilter: activeFilter,
        activeCategoryId: categoryId ?? state.activeCategoryId,
        exploreTracks: const [],
        exploreCollections: const [],
        clearExploreContinuation: true,
        isSearchingOnline: true,
        isLoadingMoreOnline: false,
        clearError: true,
      ),
    );

    try {
      bool warmedFirstWave = false;
      bool receivedAnyWave = false;

      await for (final page in _ytMusicService.searchCatalogProgressive(
        trimmed,
        filter: activeFilter,
        isCancelled: () => isClosed || gen != _searchGeneration,
      )) {
        if (isClosed || gen != _searchGeneration) return;
        receivedAnyWave = true;

        final hydrated = page.tracks
            .map(
              (t) => t.copyWith(
                isCachedOffline: _cachedVideoIdsSet.contains(t.effectiveVideoId),
              ),
            )
            .toList();

        emit(
          state.copyWith(
            exploreTracks: hydrated,
            exploreCollections: page.collections,
            exploreContinuationToken: page.continuationToken,
            clearExploreContinuation: page.continuationToken == null,
            isSearchingOnline: false,
            isLoadingMoreOnline: page.isPartial,
          ),
        );

        if (!warmedFirstWave && hydrated.isNotEmpty) {
          warmedFirstWave = true;
          _warmTopExploreUrls(hydrated);
        }
      }

      if (isClosed || gen != _searchGeneration) return;
      if (!receivedAnyWave ||
          state.isSearchingOnline ||
          state.isLoadingMoreOnline) {
        emit(
          state.copyWith(
            isSearchingOnline: false,
            isLoadingMoreOnline: false,
          ),
        );
      }
      unawaited(_syncCachedVideoIdsQuietly(gen));
    } catch (e) {
      if (isClosed || gen != _searchGeneration) return;
      emit(
        state.copyWith(
          isSearchingOnline: false,
          isLoadingMoreOnline: false,
          errorMessage: 'Error buscando en YT Music: $e',
        ),
      );
    }
  }

  Future<void> _syncCachedVideoIdsQuietly(int expectedSearchGen) async {
    try {
      final cachedIds = (await _playerService.getCachedVideoIds()).toSet();
      _cachedVideoIdsSet
        ..clear()
        ..addAll(cachedIds);
      if (isClosed ||
          expectedSearchGen != _searchGeneration ||
          state.exploreTracks.isEmpty) {
        return;
      }
      bool changed = false;
      final updated = state.exploreTracks.map((t) {
        final shouldCache = cachedIds.contains(t.effectiveVideoId);
        if (t.isCachedOffline != shouldCache) {
          changed = true;
          return t.copyWith(isCachedOffline: shouldCache);
        }
        return t;
      }).toList();
      if (changed && !isClosed && expectedSearchGen == _searchGeneration) {
        emit(state.copyWith(exploreTracks: updated));
      }
    } catch (_) {}
  }

  Future<void> setExploreFilter(YtMusicSearchFilter filter) async {
    if (filter == state.exploreFilter) return;
    emit(state.copyWith(exploreFilter: filter));
    if (state.exploreQuery.trim().isNotEmpty) {
      await searchOnlineMusic(state.exploreQuery, filter: filter);
    }
  }

  Future<void> loadMoreOnlineMusic() async {
    final token = state.exploreContinuationToken;
    if (token == null ||
        token.isEmpty ||
        state.isSearchingOnline ||
        state.isLoadingMoreOnline ||
        state.exploreQuery.trim().isEmpty) {
      return;
    }

    final gen = _searchGeneration;
    emit(state.copyWith(isLoadingMoreOnline: true));

    try {
      final page = await _ytMusicService.searchCatalogPage(
        state.exploreQuery,
        filter: state.exploreFilter,
        continuationToken: token,
      );
      if (isClosed || gen != _searchGeneration) return;

      final existingKeys = state.exploreTracks
          .map((t) => t.effectiveVideoId ?? t.path)
          .toSet();
      final additions = page.tracks
          .where((t) => existingKeys.add(t.effectiveVideoId ?? t.path))
          .map(
            (t) => t.copyWith(
              isCachedOffline:
                  _cachedVideoIdsSet.contains(t.effectiveVideoId),
            ),
          )
          .toList();

      emit(
        state.copyWith(
          exploreTracks: [...state.exploreTracks, ...additions],
          exploreCollections: [
            ...state.exploreCollections,
            ...page.collections.where(
              (c) => !state.exploreCollections.any((e) => e.browseId == c.browseId),
            ),
          ],
          exploreContinuationToken: page.continuationToken,
          clearExploreContinuation: page.continuationToken == null,
          isLoadingMoreOnline: false,
        ),
      );
    } catch (_) {
      if (isClosed || gen != _searchGeneration) return;
      emit(state.copyWith(isLoadingMoreOnline: false));
    }
  }

  Future<void> loadExploreCategory(YtMusicCategory category) async {
    await searchOnlineMusic(category.searchQuery, categoryId: category.id);
  }

  Future<void> playTrack(
    VyroAudioTrack track, {
    List<VyroAudioTrack>? queue,
  }) async {
    final baseQueue = (queue != null && queue.isNotEmpty)
        ? queue
        : (track.isStreamTrack && state.exploreTracks.any((t) => t.path == track.path))
            ? state.exploreTracks
            : state.libraryTracks;
    final workingQueue = baseQueue.any((t) => t.path == track.path)
        ? List<VyroAudioTrack>.from(baseQueue)
        : <VyroAudioTrack>[track, ...baseQueue];
    final idx = workingQueue.indexWhere((t) => t.path == track.path);
    if (idx < 0) return;

    _radioContinuationToken = null;
    _lastAutoRadioCheckedPath = null;
    _radioSeedVideoId =
        (track.isStreamTrack && workingQueue.length <= 2)
            ? track.effectiveVideoId
            : null;

    emit(
      state.copyWith(
        queue: workingQueue,
        currentIndex: idx,
        clearError: true,
      ),
    );
    _pendingUpNextSeedVideoId =
        (state.autoRadioEnabled &&
                track.isStreamTrack &&
                workingQueue.length <= 2)
            ? track.effectiveVideoId
            : null;
    await _startTrackAt(idx);
  }

  /// Plays a track tapped from online search results.
  ///
  /// When [MusicPlayerState.autoRadioEnabled] is true, starts a similar-songs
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
  }

  /// Toggles automatic queueing of similar songs and fetches immediately if
  /// enabled near the end of an online queue.
  Future<void> toggleAutoRadio() async {
    final next = !state.autoRadioEnabled;
    await SettingsService.instance.setAutoRadioSimilar(next);
    if (isClosed) return;
    emit(state.copyWith(autoRadioEnabled: next));
    if (next && state.currentIndex >= 0) {
      _lastAutoRadioCheckedPath = null;
      _maybeAppendAutoRadioForIndex(state.currentIndex);
    }
  }

  /// Appends another batch of similar radio tracks to the end of the queue.
  /// Returns the number of newly added tracks.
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
    emit(state.copyWith(isLoadingRadio: true));
    try {
      var page = await _ytMusicService.getUpNextRadioPage(
        videoId: seedVid,
        continuationToken: _radioContinuationToken,
        limit: 25,
      );
      if (isClosed) return 0;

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
        if (isClosed) return 0;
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
      if (isClosed) return 0;

      final additions = page.tracks.where((s) {
        if (existingPaths.contains(s.path)) return false;
        final vid = s.effectiveVideoId;
        if (vid != null && existingVideoIds.contains(vid)) return false;
        return true;
      }).map((s) {
        return s.copyWith(
          isCachedOffline: cachedIds.contains(s.effectiveVideoId),
        );
      }).toList();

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
      _isFetchingRadio = false;
      if (!isClosed && state.isLoadingRadio) {
        emit(state.copyWith(isLoadingRadio: false));
      }
    }
  }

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

  Future<void> _appendUpNextRadio(
    String seedVideoId, {
    bool requireSingleQueue = true,
  }) async {
    if (_isFetchingRadio || isClosed) return;
    _isFetchingRadio = true;
    emit(state.copyWith(isLoadingRadio: true));
    try {
      final page = await _ytMusicService.getUpNextRadioPage(
        videoId: seedVideoId,
        limit: 25,
      );
      if (isClosed || page.tracks.isEmpty) return;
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
      if (isClosed) return;

      final additions = page.tracks.where((s) {
        if (existingPaths.contains(s.path)) return false;
        final vid = s.effectiveVideoId;
        if (vid != null && existingVideoIds.contains(vid)) return false;
        return true;
      }).map(
        (s) => s.copyWith(
          isCachedOffline: cachedIds.contains(s.effectiveVideoId),
        ),
      ).toList();
      if (additions.isEmpty || isClosed) return;

      emit(
        state.copyWith(
          queue: [...state.queue, ...additions],
          isLoadingRadio: false,
        ),
      );
      _scheduleNextTrackPrefetch(state.currentIndex);
    } catch (_) {
    } finally {
      _isFetchingRadio = false;
      if (!isClosed && state.isLoadingRadio) {
        emit(state.copyWith(isLoadingRadio: false));
      }
    }
  }

  void addToQueue(VyroAudioTrack track) {
    final existingIdx = state.queue.indexWhere((t) => t.path == track.path);
    if (existingIdx >= 0) return;
    emit(state.copyWith(queue: [...state.queue, track]));
    if (state.currentIndex >= 0 && state.queue.length - state.currentIndex <= 3) {
      _scheduleNextTrackPrefetch(state.currentIndex);
    }
  }

  void playNextInQueue(VyroAudioTrack track) {
    final nextQueue = List<VyroAudioTrack>.from(state.queue);
    final existingIdx = nextQueue.indexWhere((t) => t.path == track.path);
    if (existingIdx == state.currentIndex && existingIdx >= 0) return;

    var adjustedCurrent = state.currentIndex;
    if (existingIdx >= 0) {
      nextQueue.removeAt(existingIdx);
      if (existingIdx < adjustedCurrent) {
        adjustedCurrent--;
      }
    }

    final insertAt = (adjustedCurrent >= 0 && adjustedCurrent < nextQueue.length)
        ? adjustedCurrent + 1
        : nextQueue.length;
    nextQueue.insert(insertAt, track);
    emit(state.copyWith(queue: nextQueue, currentIndex: adjustedCurrent));
    if (adjustedCurrent >= 0) {
      _scheduleNextTrackPrefetch(adjustedCurrent);
    }
  }

  Future<void> playQueueIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await _startTrackAt(index);
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    if (index == state.currentIndex) {
      final nextQueue = List<VyroAudioTrack>.from(state.queue)..removeAt(index);
      if (nextQueue.isEmpty) {
        await stop();
        if (!isClosed) emit(state.copyWith(queue: const [], currentIndex: -1));
        return;
      }
      final nextIdx = index.clamp(0, nextQueue.length - 1);
      emit(state.copyWith(queue: nextQueue, currentIndex: nextIdx));
      await _startTrackAt(nextIdx);
      return;
    }

    final nextQueue = List<VyroAudioTrack>.from(state.queue)..removeAt(index);
    final newCurrent =
        index < state.currentIndex ? state.currentIndex - 1 : state.currentIndex;
    emit(state.copyWith(queue: nextQueue, currentIndex: newCurrent));
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    final len = state.queue.length;
    if (oldIndex < 0 || oldIndex >= len || newIndex < 0 || newIndex >= len) {
      return;
    }
    if (oldIndex == newIndex) return;

    final nextQueue = List<VyroAudioTrack>.from(state.queue);
    final moved = nextQueue.removeAt(oldIndex);
    nextQueue.insert(newIndex, moved);

    var nextCurrent = state.currentIndex;
    if (nextCurrent == oldIndex) {
      nextCurrent = newIndex;
    } else if (oldIndex < nextCurrent && newIndex >= nextCurrent) {
      nextCurrent -= 1;
    } else if (oldIndex > nextCurrent && newIndex <= nextCurrent) {
      nextCurrent += 1;
    }
    emit(state.copyWith(queue: nextQueue, currentIndex: nextCurrent));
    if (nextCurrent >= 0) {
      _scheduleNextTrackPrefetch(nextCurrent);
    }
  }

  // ─── Metrolist Discovery Feed & Collections (Albums/Artists/Playlists) ─────

  Future<void> loadDiscoveryFeed({bool forceRefresh = false}) async {
    if (state.isLoadingDiscoveryFeed) return;
    if (!forceRefresh && state.discoveryShelves.isNotEmpty) return;

    emit(state.copyWith(isLoadingDiscoveryFeed: true));
    try {
      final rawShelves = await _ytMusicService.fetchDiscoveryFeed(
        forceRefresh: forceRefresh,
      );
      if (isClosed) return;
      final hydratedShelves = rawShelves
          .map(
            (s) => YtMusicShelf(
              title: s.title,
              tracks: s.tracks
                  .map(
                    (t) => t.copyWith(
                      isCachedOffline:
                          _cachedVideoIdsSet.contains(t.effectiveVideoId),
                    ),
                  )
                  .toList(),
              collections: s.collections,
            ),
          )
          .toList();
      emit(
        state.copyWith(
          discoveryShelves: hydratedShelves,
          isLoadingDiscoveryFeed: false,
        ),
      );
    } catch (_) {
      if (!isClosed) emit(state.copyWith(isLoadingDiscoveryFeed: false));
    }
  }

  Future<YtMusicCollectionDetail?> fetchCollectionDetail(String browseId) async {
    final detail = await _ytMusicService.fetchCollectionDetail(browseId);
    if (detail == null) return null;
    final hydratedTracks = detail.tracks
        .map(
          (t) => t.copyWith(
            isCachedOffline: _cachedVideoIdsSet.contains(t.effectiveVideoId),
          ),
        )
        .toList();
    return YtMusicCollectionDetail(
      browseId: detail.browseId,
      title: detail.title,
      subtitle: detail.subtitle,
      artistName: detail.artistName,
      artistBrowseId: detail.artistBrowseId,
      thumbnailUrl: detail.thumbnailUrl,
      type: detail.type,
      tracks: hydratedTracks,
      albums: detail.albums,
      singles: detail.singles,
      related: detail.related,
      playlistUrl: detail.playlistUrl,
    );
  }

  // ─── Local Custom Playlists ────────────────────────────────────────────────

  Future<VyroLocalPlaylist> createLocalPlaylist(
    String name, {
    List<VyroAudioTrack> initialTracks = const [],
  }) async {
    final trimmed = name.trim().isEmpty ? 'Mi playlist' : name.trim();
    final playlist = VyroLocalPlaylist(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      tracks: List<VyroAudioTrack>.unmodifiable(initialTracks),
    );
    final updated = [playlist, ...state.localPlaylists];
    emit(state.copyWith(localPlaylists: updated));
    await _persistPlaylists(updated);
    return playlist;
  }

  Future<void> renameLocalPlaylist(String playlistId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final updated = state.localPlaylists
        .map((p) => p.id == playlistId ? p.copyWith(name: trimmed) : p)
        .toList();
    emit(state.copyWith(localPlaylists: updated));
    await _persistPlaylists(updated);
  }

  Future<void> deleteLocalPlaylist(String playlistId) async {
    final updated =
        state.localPlaylists.where((p) => p.id != playlistId).toList();
    emit(state.copyWith(localPlaylists: updated));
    await _persistPlaylists(updated);
  }

  Future<void> addTrackToLocalPlaylist(
    String playlistId,
    VyroAudioTrack track,
  ) async {
    final updated = state.localPlaylists.map((p) {
      if (p.id != playlistId) return p;
      if (p.tracks.any((t) => t.path == track.path)) return p;
      return p.copyWith(tracks: [...p.tracks, track]);
    }).toList();
    emit(state.copyWith(localPlaylists: updated));
    await _persistPlaylists(updated);
  }

  Future<void> removeTrackFromLocalPlaylist(
    String playlistId,
    int trackIndex,
  ) async {
    final updated = state.localPlaylists.map((p) {
      if (p.id != playlistId) return p;
      if (trackIndex < 0 || trackIndex >= p.tracks.length) return p;
      final copy = List<VyroAudioTrack>.from(p.tracks)..removeAt(trackIndex);
      return p.copyWith(tracks: copy);
    }).toList();
    emit(state.copyWith(localPlaylists: updated));
    await _persistPlaylists(updated);
  }

  Future<void> _persistPlaylists(List<VyroLocalPlaylist> lists) async {
    try {
      await SettingsService.instance.saveLocalPlaylists(
        lists.map((p) => p.toJsonMap()).toList(),
      );
    } catch (_) {}
  }

  Future<PlaybackStreamInfo> _resolveStreamInfo(String videoId) {
    final cached = _resolvedStreamCache[videoId];
    if (cached != null) return Future<PlaybackStreamInfo>.value(cached);

    final inflight = _inflightStreamResolutions[videoId];
    if (inflight != null) return inflight;

    final quality = SettingsService.instance.getStreamingQuality();
    final customResolver = streamResolver;
    final Future<PlaybackStreamInfo> rawFuture = customResolver != null
        ? customResolver(videoId, quality)
        : (_ownedExtractor ??= YoutubeExtractor()).resolveAudioStreamForPlayback(
            videoId,
            quality: quality,
          );

    final tracked = rawFuture.then((info) {
      if (_resolvedStreamCache.length >= 100) {
        _resolvedStreamCache.remove(_resolvedStreamCache.keys.first);
      }
      _resolvedStreamCache[videoId] = info;
      return info;
    }).whenComplete(() {
      _inflightStreamResolutions.remove(videoId);
    });

    _inflightStreamResolutions[videoId] = tracked;
    return tracked;
  }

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
        if (i < bytePrefetchLimit) {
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

  List<VyroAudioTrack> _upcomingQueueTargets(int currentIndex, {int count = 2}) {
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

  void _scheduleNextTrackPrefetch(int currentIndex) {
    _nextPrefetchTimer?.cancel();
    final targets = _upcomingQueueTargets(currentIndex, count: 2);
    if (targets.isEmpty) return;

    _nextPrefetchTimer = Timer(const Duration(milliseconds: 250), () {
      if (isClosed) return;
      unawaited(_prefetchTargetsSequentially(targets));
    });
  }

  Future<void> _prefetchTargetsSequentially(List<VyroAudioTrack> targets) async {
    for (final track in targets) {
      if (isClosed) return;
      final vid = track.effectiveVideoId;
      if (vid == null || vid.isEmpty) continue;
      try {
        final info = await _resolveStreamInfo(vid);
        if (isClosed) return;
        await _playerService.prefetchStream(
          videoId: vid,
          streamUrl: info.streamUrl,
          userAgent: info.userAgent,
          maxBytes: 262144,
        );
      } catch (_) {}
    }
  }

  void _scheduleCacheStatsRefresh() {
    _cacheRefreshTimer?.cancel();
    _cacheRefreshTimer = Timer(const Duration(seconds: 3), () {
      if (!isClosed) {
        unawaited(refreshCacheStats());
      }
    });
  }

  Future<void> _startTrackAt(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    final track = state.queue[index];
    final generation = ++_playGeneration;
    _exploreWarmupGeneration++;
    _nextPrefetchTimer?.cancel();
    _pendingPostReadyGeneration = generation;

    try {
      final vid = track.effectiveVideoId;
      final bool isCachedInMemory = track.isStreamTrack &&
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

        _cachedVideoIdsSet.add(vid);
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
      emit(
        state.copyWith(
          isPlaying: false,
          isBuffering: false,
          errorMessage: 'Error al reproducir "${track.title}": $e',
        ),
      );
    }
  }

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
      if (seedVid != null && seedVid == vid && state.queue.length <= 2) {
        unawaited(_appendUpNextRadio(seedVid));
      } else {
        _maybeAppendAutoRadioForIndex(idx);
      }

      _scheduleNextTrackPrefetch(idx);
    }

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

  Future<void> nextTrack({bool fromAutoComplete = false}) async {
    if (state.queue.isEmpty) return;
    int nextIndex;
    if (state.shuffleEnabled && state.queue.length > 1) {
      do {
        nextIndex = _random.nextInt(state.queue.length);
      } while (nextIndex == state.currentIndex);
    } else if (state.currentIndex + 1 < state.queue.length) {
      nextIndex = state.currentIndex + 1;
    } else if (state.repeatMode == VyroRepeatMode.all || !fromAutoComplete) {
      nextIndex = 0;
    } else {
      return;
    }
    await _startTrackAt(nextIndex);
  }

  Future<void> previousTrack() async {
    if (state.queue.isEmpty) return;
    if (state.position.inSeconds > 3) {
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
  }

  void cycleRepeatMode() {
    final nextMode = switch (state.repeatMode) {
      VyroRepeatMode.off => VyroRepeatMode.all,
      VyroRepeatMode.all => VyroRepeatMode.one,
      VyroRepeatMode.one => VyroRepeatMode.off,
    };
    emit(state.copyWith(repeatMode: nextMode));
  }

  Future<void> toggleFavorite(String path) async {
    await SettingsService.instance.toggleFavoriteTrackPath(path);
    if (isClosed) return;
    emit(
      state.copyWith(
        favoritePaths: SettingsService.instance.getFavoriteTrackPaths().toSet(),
      ),
    );
  }

  // ── Playback Speed & Sleep Timer ────────────────────────────────────────────

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    await _playerService.setPlaybackSpeed(clamped);
    await SettingsService.instance.setPlaybackSpeed(clamped);
    if (!isClosed) {
      emit(state.copyWith(playbackSpeed: clamped));
    }
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;

    if (duration == null || duration.inSeconds <= 0) {
      emit(
        state.copyWith(
          clearSleepTimer: true,
          sleepAfterCurrentTrack: false,
        ),
      );
      return;
    }

    emit(
      state.copyWith(
        sleepTimerRemainingSeconds: duration.inSeconds,
        sleepAfterCurrentTrack: false,
      ),
    );

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (isClosed) {
        timer.cancel();
        return;
      }
      final current = state.sleepTimerRemainingSeconds ?? 0;
      if (current <= 1) {
        timer.cancel();
        _sleepTimer = null;
        if (state.isPlaying) {
          unawaited(togglePlayPause());
        }
        emit(state.copyWith(clearSleepTimer: true));
      } else {
        emit(state.copyWith(sleepTimerRemainingSeconds: current - 1));
      }
    });
  }

  void setSleepAfterCurrentTrack(bool enabled) {
    if (enabled) {
      _sleepTimer?.cancel();
      _sleepTimer = null;
    }
    emit(
      state.copyWith(
        clearSleepTimer: enabled,
        sleepAfterCurrentTrack: enabled,
      ),
    );
  }

  // ── Equalizer & Hardware AudioFX ────────────────────────────────────────────

  Future<void> setEqualizerEnabled(bool enabled) async {
    await _playerService.setEqualizerEnabled(enabled);
    await SettingsService.instance.setEqualizerEnabled(enabled);
    if (!isClosed) {
      emit(state.copyWith(equalizerEnabled: enabled));
    }
  }

  Future<void> applyEqualizerPreset(VyroEqPreset preset) async {
    final bandsCount = state.eqCenterFreqsHz.length;
    final mapped = List<int>.generate(bandsCount, (i) {
      final srcIdx = bandsCount <= 1
          ? 0
          : ((i / (bandsCount - 1)) * (preset.gainsDb.length - 1)).round();
      final db = preset.gainsDb[srcIdx];
      return (db * 100).round().clamp(state.eqMinLevelMb, state.eqMaxLevelMb);
    });

    await _playerService.setEqualizerEnabled(true);
    await _playerService.setAllEqualizerBands(mapped);
    await _playerService.setBassBoost(preset.recommendedBass);
    await _playerService.setVirtualizer(preset.recommendedVirtualizer);

    await SettingsService.instance.setEqualizerEnabled(true);
    await SettingsService.instance.setEqualizerPreset(preset.name);
    await SettingsService.instance.setEqualizerBandsMb(mapped);
    await SettingsService.instance.setBassBoostStrength(preset.recommendedBass);
    await SettingsService.instance
        .setVirtualizerStrength(preset.recommendedVirtualizer);

    if (!isClosed) {
      emit(
        state.copyWith(
          equalizerEnabled: true,
          equalizerPresetName: preset.name,
          eqBandLevelsMb: mapped,
          bassBoostStrength: preset.recommendedBass,
          virtualizerStrength: preset.recommendedVirtualizer,
        ),
      );
    }
  }

  Future<void> setEqualizerBand(int index, int levelMb) async {
    final clamped = levelMb.clamp(state.eqMinLevelMb, state.eqMaxLevelMb);
    final updated = List<int>.from(state.eqBandLevelsMb);
    if (index < 0 || index >= updated.length) return;
    updated[index] = clamped;

    emit(
      state.copyWith(
        equalizerEnabled: true,
        equalizerPresetName: 'Personalizado',
        eqBandLevelsMb: updated,
      ),
    );

    unawaited(_playerService.setEqualizerEnabled(true));
    unawaited(_playerService.setEqualizerBand(index, clamped));
    _scheduleEqPersist();
  }

  Future<void> setBassBoost(int strength) async {
    final clamped = strength.clamp(0, 1000);
    emit(
      state.copyWith(
        equalizerEnabled: true,
        bassBoostStrength: clamped,
      ),
    );
    unawaited(_playerService.setEqualizerEnabled(true));
    unawaited(_playerService.setBassBoost(clamped));
    _scheduleEqPersist();
  }

  Future<void> setVirtualizer(int strength) async {
    final clamped = strength.clamp(0, 1000);
    emit(
      state.copyWith(
        equalizerEnabled: true,
        virtualizerStrength: clamped,
      ),
    );
    unawaited(_playerService.setEqualizerEnabled(true));
    unawaited(_playerService.setVirtualizer(clamped));
    _scheduleEqPersist();
  }

  Future<void> setLoudnessGain(int gainMb) async {
    final clamped = gainMb.clamp(0, 1500);
    emit(
      state.copyWith(
        equalizerEnabled: true,
        loudnessGainMb: clamped,
      ),
    );
    unawaited(_playerService.setEqualizerEnabled(true));
    unawaited(_playerService.setLoudnessGain(clamped));
    _scheduleEqPersist();
  }

  void _scheduleEqPersist() {
    _eqPersistTimer?.cancel();
    _eqPersistTimer = Timer(const Duration(milliseconds: 160), () {
      if (isClosed) return;
      unawaited(SettingsService.instance.setEqualizerEnabled(state.equalizerEnabled));
      unawaited(SettingsService.instance.setEqualizerPreset(state.equalizerPresetName));
      unawaited(SettingsService.instance.setEqualizerBandsMb(state.eqBandLevelsMb));
      unawaited(SettingsService.instance.setBassBoostStrength(state.bassBoostStrength));
      unawaited(
        SettingsService.instance.setVirtualizerStrength(state.virtualizerStrength),
      );
      unawaited(SettingsService.instance.setLoudnessGainMb(state.loudnessGainMb));
    });
  }

  Future<void> resetEqualizer() async {
    final flat = List<int>.filled(state.eqCenterFreqsHz.length, 0);
    await _playerService.setAllEqualizerBands(flat);
    await _playerService.setBassBoost(0);
    await _playerService.setVirtualizer(0);
    await _playerService.setLoudnessGain(0);

    await SettingsService.instance.setEqualizerPreset('Plano');
    await SettingsService.instance.setEqualizerBandsMb(flat);
    await SettingsService.instance.setBassBoostStrength(0);
    await SettingsService.instance.setVirtualizerStrength(0);
    await SettingsService.instance.setLoudnessGainMb(0);

    if (!isClosed) {
      emit(
        state.copyWith(
          equalizerPresetName: 'Plano',
          eqBandLevelsMb: flat,
          bassBoostStrength: 0,
          virtualizerStrength: 0,
          loudnessGainMb: 0,
        ),
      );
    }
  }

  Future<void> stop() async {
    _sleepTimer?.cancel();
    _sleepTimer = null;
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

  @override
  Future<void> close() {
    _sleepTimer?.cancel();
    _eqPersistTimer?.cancel();
    _cacheRefreshTimer?.cancel();
    _nextPrefetchTimer?.cancel();
    _stateSub?.cancel();
    _remoteSub?.cancel();
    _errorSub?.cancel();
    _ownedExtractor?.close();
    _playerService.dispose();
    return super.close();
  }
}
