import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/services/native_platform_service.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/services/song_tagger.dart';
import '../../../../core/utils/friendly_error.dart';
import '../../../downloader/data/datasources/youtube_extractor.dart';
import '../../../downloader/data/datasources/youtube_extractor/youtube_playback_resolver.dart';
import '../../../downloader/data/models/download_task.dart';
import '../../data/datasources/gapless_player_support.dart';
import '../../data/datasources/vyro_audio_player_service.dart';
import '../../data/datasources/windows_audio_player_service.dart';
import '../../data/datasources/yt_music_service.dart';
import '../../data/discover_feed_cache.dart';
import '../../data/models/vyro_audio_track.dart';
import '../../domain/radio_taste.dart';
import 'music_player_state.dart';
import 'vyro_eq_presets.dart';

export 'vyro_eq_presets.dart';

part 'music_player_cubit/cache_part.dart';
part 'music_player_cubit/search_part.dart';
part 'music_player_cubit/discovery_part.dart';
part 'music_player_cubit/radio_part.dart';
part 'music_player_cubit/queue_part.dart';
part 'music_player_cubit/stream_part.dart';
part 'music_player_cubit/playback_part.dart';
part 'music_player_cubit/preload_part.dart';
part 'music_player_cubit/effects_part.dart';

typedef PlaybackStreamResolver =
    Future<PlaybackStreamInfo> Function(
      String videoId,
      StreamingAudioQuality quality,
    );

abstract class _MusicPlayerCubitBase extends Cubit<MusicPlayerState> {
  final VyroAudioPlayerService _playerService;
  final YtMusicService _ytMusicService;
  final DiscoverFeedCache _discoverFeedCache;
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
  int _radioFetchGeneration = 0;
  int _radioRetryGeneration = 0;

  /// Waits between retries when an autoplay fetch comes back empty (network
  /// hiccup, all duplicates). Off under `flutter test` (a pending retry timer
  /// would fail every widget test); tests that cover retries set it.
  List<Duration> radioRetryDelays =
      Platform.environment.containsKey('FLUTTER_TEST')
      ? const []
      : const [Duration(seconds: 4), Duration(seconds: 12)];
  bool _discoveryInFlight = false;
  DateTime? _discoveryFetchedAt;

  // Gapless preloading of the next track (see preload_part.dart).
  final Duration _preloadDelay;
  Timer? _preloadTimer;
  int _preloadGeneration = 0;
  bool _preloadEligible = false;
  bool _enginePreloadMaybe = false;
  _PreloadedNext? _preloaded;
  int? _plannedShuffleNext;
  String? _plannedShufflePath;
  int _crossfadeSeconds = kDefaultCrossfadeSeconds;
  DateTime? _lastAutoAdvanceAt;
  String? _preloadRecoveryPath;

  /// Track whose stream already got one automatic cache-purge retry.
  String? _streamRetryPath;
  int _streamRetries = 0;
  bool? _notificationFavorite;

  /// What the listener likes, learned from skips / listens / favourites.
  late final RadioTaste _taste = RadioTaste.fromJsonString(
    SettingsService.instance.getRadioTasteJson(),
  );

  /// Autoplay fills done for the current radio; blending in other seeds starts
  /// after the first, so the first songs stay close to the chosen one.
  int _radioFillCount = 0;
  final Set<String> _radioUsedExtraSeeds = <String>{};

  @visibleForTesting
  double radioTasteScore(String artist) => _taste.scoreOf(artist);
  DateTime? _streamRetryAt;

  _MusicPlayerCubitBase(
    super.initialState,
    this._playerService,
    this._ytMusicService, {
    this.streamResolver,
    DiscoverFeedCache? discoverFeedCache,
    this._preloadDelay = const Duration(seconds: 2),
    Future<bool> Function()? onlineCheck,
  }) : _discoverFeedCache = discoverFeedCache ?? DiscoverFeedCache(),
       _onlineCheck = onlineCheck ?? _reachesYoutube;

  /// Whether there is internet right now (decides the offline mix).
  final Future<bool> Function() _onlineCheck;

  /// A real connection attempt: a cached DNS answer is not being online.
  static Future<bool> _reachesYoutube() async {
    try {
      final socket = await Socket.connect(
        'music.youtube.com',
        443,
        timeout: const Duration(seconds: 3),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  bool _playsOffline(VyroAudioTrack t);
  List<VyroAudioTrack> _offlineMix();
  bool _claimStreamRetry(String path);
  void _resetStreamSession();
  Future<void> refreshLibrary({
    List<DownloadTask> completedAudioTasks = const [],
  });

  /// Master "Usar caché de canciones" switch (read synchronously).
  bool get _cacheEnabled => SettingsService.instance.isCacheEnabled();

  // Cross-mixin members, implemented by the part mixins below.
  Future<void> refreshCacheStats();
  Future<int> loadMoreRadioTracks();
  Future<void> nextTrack({bool fromAutoComplete = false});
  Future<void> stop();
  Future<void> togglePlayPause();
  Future<void> playTrack(
    VyroAudioTrack track, {
    List<VyroAudioTrack>? queue,
    String? contextName,
    String? contextId,
  });
  Future<void> playNow(VyroAudioTrack track);
  Future<void> playQueueIndex(int index);
  void _cancelRadioFetch();

  /// The song at [index] is about to play: it leaves the hand-made queue and
  /// the songs still waiting there move right behind it. Returns its new index.
  int _settleQueueAt(int index) {
    final queue = state.queue;
    final queued = state.queuedPaths;
    if (queued.isEmpty) return index;
    final waiting = <VyroAudioTrack>[];
    final rest = <VyroAudioTrack>[];
    var at = 0;
    for (var i = 0; i < queue.length; i++) {
      if (i != index && queued.contains(queue[i].path)) {
        waiting.add(queue[i]);
      } else {
        if (i == index) at = rest.length;
        rest.add(queue[i]);
      }
    }
    rest.insertAll(at + 1, waiting);
    emit(
      state.copyWith(
        queue: rest,
        currentIndex: at,
        queuedPaths: {...queued}..remove(queue[index].path),
      ),
    );
    return at;
  }

  /// Nothing but (at most) one more song of the current list is left, not
  /// counting the hand-made queue.
  bool get _nothingElseAhead =>
      state.queue
          .skip(state.currentIndex + 1)
          .where((t) => !state.queuedPaths.contains(t.path))
          .length <=
      1;

  /// [additions] at the end of the queue, marked as autoplay suggestions.
  void _appendSuggestions(List<VyroAudioTrack> additions) {
    emit(
      state.copyWith(
        queue: [...state.queue, ...additions],
        suggestedPaths: {
          ...state.suggestedPaths,
          ...additions.map((t) => t.path),
        },
        isLoadingRadio: false,
      ),
    );
  }
  Future<void> _startTrackAt(int index);
  Future<void> seekTo(Duration position);
  Future<PlaybackStreamInfo> _resolveStreamInfo(String videoId);
  void _warmTopExploreUrls(
    List<VyroAudioTrack> tracks, {
    int urlLimit,
    int bytePrefetchLimit,
  });
  void _scheduleNextTrackPrefetch(int currentIndex);
  void _scheduleCacheStatsRefresh();
  Future<void> _appendUpNextRadio(String seedVideoId);
  void _maybeAppendAutoRadioForIndex(int idx);
  void _refreshPreload();
  void _schedulePreload({bool withDelay = false});
  void _resetPreloadState();
  int _pickShuffleNext();
  Future<bool> _tryAdvanceToPreloaded(int nextIndex);
  Future<void> _handleTrackCompleted();
  void _noteManualSkip();
  void _noteListened();
  void _noteFavorited(String path);
  void _onPlaybackReadyConfirmed(int generation);
}

/// What came of importing a shared list.
class PlaylistImportResult {
  final String playlistId;
  final int found;
  final int missing;

  /// The list was deleted while it was being filled.
  final bool cancelled;

  const PlaylistImportResult({
    required this.playlistId,
    required this.found,
    required this.missing,
    this.cancelled = false,
  });
}

class MusicPlayerCubit extends _MusicPlayerCubitBase
    with
        _CacheMixin,
        _SearchMixin,
        _DiscoveryMixin,
        _RadioMixin,
        _QueueMixin,
        _StreamPrefetchMixin,
        _PreloadMixin,
        _PlaybackMixin,
        _EffectsMixin {
  MusicPlayerCubit({
    VyroAudioPlayerService? playerService,
    YtMusicService? ytMusicService,
    PlaybackStreamResolver? streamResolver,
    DiscoverFeedCache? discoverFeedCache,
    Duration preloadDelay = const Duration(seconds: 2),
    Future<bool> Function()? onlineCheck,
  }) : super(
         MusicPlayerState(
           localPlaylists: SettingsService.instance
               .getLocalPlaylists()
               .map(VyroLocalPlaylist.fromJsonMap)
               .where((p) => p.id.isNotEmpty)
               .toList(),
           favoritePaths: SettingsService.instance
               .getFavoriteTrackPaths()
               .toSet(),
           recentPaths: SettingsService.instance.getRecentTrackPaths(),
           cacheLimitMb: SettingsService.instance.getMusicCacheLimitMb(),
           autoRadioEnabled: SettingsService.instance.getAutoRadioSimilar(),
           playbackSpeed: SettingsService.instance.getPlaybackSpeed(),
           equalizerEnabled: SettingsService.instance.getEqualizerEnabled(),
           equalizerPresetName: SettingsService.instance.getEqualizerPreset(),
           eqBandLevelsMb: SettingsService.instance.getEqualizerBandsMb(),
           bassBoostStrength: SettingsService.instance.getBassBoostStrength(),
           virtualizerStrength: SettingsService.instance
               .getVirtualizerStrength(),
           loudnessGainMb: SettingsService.instance.getLoudnessGainMb(),
         ),
         playerService ??
             (Platform.isWindows
                 ? WindowsAudioPlayerService()
                 : NativeAndroidAudioPlayerService()),
         ytMusicService ?? YtMusicService(),
         streamResolver: streamResolver,
         discoverFeedCache: discoverFeedCache,
         preloadDelay: preloadDelay,
         // With a custom engine (tests, previews) the network is only probed
         // when the caller says how.
         onlineCheck:
             onlineCheck ?? (playerService == null ? null : () async => true),
       ) {
    _stateSub = _playerService.stateStream.listen(_onNativeStateChanged);
    _remoteSub = _playerService.remoteCommandStream.listen(_onRemoteCommand);
    _errorSub = _playerService.errorStream.listen(_onNativePlayerError);
    unawaited(_syncPersistedAudioEffectsToEngine());
    unawaited(_syncCacheLimitOnStart());
    unawaited(_syncCrossfadeOnStart());
    _scheduleEngineWarmUp();
  }

  Future<void> _syncCacheLimitOnStart() async {
    try {
      final limit = SettingsService.instance.getEffectiveMusicCacheLimitMb();
      await _playerService.setMusicCacheLimitMb(limit);
      if (limit == 0) _cancelCachePrefetch();
      await refreshCacheStats();
    } catch (_) {}
  }

  @override
  void onChange(Change<MusicPlayerState> change) {
    super.onChange(change);
    _syncNotificationFavorite(change.nextState);
  }

  /// Keeps the heart button of the system notification in step with the
  /// current song's favourite state.
  void _syncNotificationFavorite(MusicPlayerState s) {
    final service = _playerService;
    if (service is! VyroNotificationControls) return;
    final track = s.currentTrack;
    final fav = track != null && s.favoritePaths.contains(track.path);
    if (fav == _notificationFavorite) return;
    _notificationFavorite = fav;
    unawaited(
      (service as VyroNotificationControls).setNotificationFavorite(fav),
    );
  }

  void _onNativePlayerError(String message) {
    if (isClosed) return;
    if (_recoverFromPreloadError()) return;
    if (_recoverFromStreamError(message)) return;
    emit(
      state.copyWith(
        isPlaying: false,
        isBuffering: false,
        errorMessage: friendlyPlayerError(message),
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
      case 'favorite':
        final track = state.currentTrack;
        if (track != null) unawaited(toggleFavorite(track.path));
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
          eqBandLevelsMb:
              state.eqBandLevelsMb.length == info.centerFreqsHz.length
              ? state.eqBandLevelsMb
              : List<int>.filled(info.centerFreqsHz.length, 0),
        ),
      );
    } catch (_) {}
  }

  void _onNativeStateChanged(NativePlayerStateEvent event) {
    if (isClosed) return;
    if (event.autoAdvanced) {
      _onAutoAdvanced(event);
      return;
    }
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

  @override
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

    emit(state.copyWith(isPlaying: false, position: Duration.zero));
  }

  @override
  Future<void> close() {
    _sleepTimer?.cancel();
    _eqPersistTimer?.cancel();
    _cacheRefreshTimer?.cancel();
    _nextPrefetchTimer?.cancel();
    _preloadTimer?.cancel();
    _stateSub?.cancel();
    _remoteSub?.cancel();
    _errorSub?.cancel();
    _ownedExtractor?.close();
    _playerService.dispose();
    return super.close();
  }
}
