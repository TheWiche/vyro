import 'package:equatable/equatable.dart';
import '../../data/datasources/yt_music_service.dart';
import '../../data/models/vyro_audio_track.dart';

class MusicPlayerState extends Equatable {
  final List<VyroAudioTrack> libraryTracks;
  final List<VyroAudioTrack> exploreTracks;
  final List<YtMusicCollectionItem> exploreCollections;
  final List<YtMusicShelf> discoveryShelves;
  final bool isLoadingDiscoveryFeed;

  /// True when the last feed refresh failed and saved content is shown.
  final bool discoveryFeedOffline;
  final List<VyroLocalPlaylist> localPlaylists;
  final List<VyroAudioTrack> queue;
  final int currentIndex;

  /// Songs the listener added by hand that have not played yet. They play right
  /// after the current one and survive a change of list.
  final Set<String> queuedPaths;

  /// Similar songs added by autoplay; replaced when another song is picked.
  final Set<String> suggestedPaths;

  /// Name and id of the list being played, when it is one.
  final String? contextName;
  final String? contextId;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final bool shuffleEnabled;
  final VyroRepeatMode repeatMode;
  final bool autoRadioEnabled;

  /// "Reproducción automática" (alias of [autoRadioEnabled]).
  bool get autoplayEnabled => autoRadioEnabled;
  final bool isLoadingRadio;
  final Set<String> favoritePaths;
  final List<String> recentPaths;
  final bool isScanning;
  final bool isSearchingOnline;
  final bool isLoadingMoreOnline;
  final String exploreQuery;
  final YtMusicSearchFilter exploreFilter;
  final String? exploreContinuationToken;
  final String activeCategoryId;
  final int cacheSizeBytes;
  final int cacheLimitMb;
  final int cachedTrackCount;
  final String? errorMessage;

  // Player options & hardware Equalizer DSP
  final double playbackSpeed;
  final int? sleepTimerRemainingSeconds;
  final bool sleepAfterCurrentTrack;
  final bool equalizerEnabled;
  final String equalizerPresetName;
  final int eqMinLevelMb;
  final int eqMaxLevelMb;
  final List<int> eqCenterFreqsHz;
  final List<int> eqBandLevelsMb;
  final int bassBoostStrength;
  final int virtualizerStrength;
  final int loudnessGainMb;

  const MusicPlayerState({
    this.libraryTracks = const [],
    this.exploreTracks = const [],
    this.exploreCollections = const [],
    this.discoveryShelves = const [],
    this.isLoadingDiscoveryFeed = false,
    this.discoveryFeedOffline = false,
    this.localPlaylists = const [],
    this.queue = const [],
    this.currentIndex = -1,
    this.queuedPaths = const {},
    this.suggestedPaths = const {},
    this.contextName,
    this.contextId,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.shuffleEnabled = false,
    this.repeatMode = VyroRepeatMode.off,
    this.autoRadioEnabled = true,
    this.isLoadingRadio = false,
    this.favoritePaths = const {},
    this.recentPaths = const [],
    this.isScanning = false,
    this.isSearchingOnline = false,
    this.isLoadingMoreOnline = false,
    this.exploreQuery = '',
    this.exploreFilter = YtMusicSearchFilter.all,
    this.exploreContinuationToken,
    this.activeCategoryId = 'top',
    this.cacheSizeBytes = 0,
    this.cacheLimitMb = 500,
    this.cachedTrackCount = 0,
    this.errorMessage,
    this.playbackSpeed = 1.0,
    this.sleepTimerRemainingSeconds,
    this.sleepAfterCurrentTrack = false,
    this.equalizerEnabled = false,
    this.equalizerPresetName = 'Plano',
    this.eqMinLevelMb = -1500,
    this.eqMaxLevelMb = 1500,
    this.eqCenterFreqsHz = const [60, 230, 910, 3600, 14000],
    this.eqBandLevelsMb = const [0, 0, 0, 0, 0],
    this.bassBoostStrength = 0,
    this.virtualizerStrength = 0,
    this.loudnessGainMb = 0,
  });

  VyroAudioTrack? get currentTrack {
    if (currentIndex >= 0 && currentIndex < queue.length) {
      return queue[currentIndex];
    }
    return null;
  }

  double get progress {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  bool get hasSleepTimerActive =>
      sleepAfterCurrentTrack || (sleepTimerRemainingSeconds ?? 0) > 0;

  List<VyroAudioTrack> get localSavedTracks =>
      libraryTracks.where((t) => !t.isStreamTrack).toList();

  List<VyroAudioTrack> get cachedOfflineTracks =>
      libraryTracks.where((t) => t.isStreamTrack && t.isCachedOffline).toList();

  Map<String, VyroAudioTrack> get _indexedTracks {
    final map = <String, VyroAudioTrack>{};
    for (final t in exploreTracks) {
      map[t.path] = t;
    }
    for (final t in queue) {
      map[t.path] = t;
    }
    for (final t in libraryTracks) {
      map[t.path] = t;
    }
    return map;
  }

  List<VyroAudioTrack> get favoriteTracks {
    final byPath = _indexedTracks;
    return favoritePaths
        .map((p) => byPath[p])
        .whereType<VyroAudioTrack>()
        .toList();
  }

  List<VyroAudioTrack> get recentTracks {
    final byPath = _indexedTracks;
    return recentPaths
        .map((p) => byPath[p])
        .whereType<VyroAudioTrack>()
        .toList();
  }

  /// Heading that opens a stretch of the queue at [index]: the songs queued by
  /// hand, the rest of the list, or the similar songs. Null when the row
  /// continues the stretch above, and for a plain list with nothing to tell
  /// apart.
  String? queueSectionAt(int index) {
    if (currentIndex < 0 || index <= currentIndex || index >= queue.length) {
      return null;
    }
    String section(int i) {
      final path = queue[i].path;
      if (queuedPaths.contains(path)) return 'En la cola';
      if (suggestedPaths.contains(path)) return 'Canciones similares';
      return contextName == null
          ? 'A continuación'
          : 'A continuación de $contextName';
    }

    final here = section(index);
    if (index > currentIndex + 1 && section(index - 1) == here) return null;
    if (here == 'A continuación' &&
        queuedPaths.isEmpty &&
        suggestedPaths.isEmpty) {
      return null;
    }
    return here;
  }

  MusicPlayerState copyWith({
    List<VyroAudioTrack>? libraryTracks,
    List<VyroAudioTrack>? exploreTracks,
    List<YtMusicCollectionItem>? exploreCollections,
    List<YtMusicShelf>? discoveryShelves,
    bool? isLoadingDiscoveryFeed,
    bool? discoveryFeedOffline,
    List<VyroLocalPlaylist>? localPlaylists,
    List<VyroAudioTrack>? queue,
    int? currentIndex,
    Set<String>? queuedPaths,
    Set<String>? suggestedPaths,
    String? contextName,
    String? contextId,
    bool clearContext = false,
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? duration,
    bool? shuffleEnabled,
    VyroRepeatMode? repeatMode,
    bool? autoRadioEnabled,
    bool? isLoadingRadio,
    Set<String>? favoritePaths,
    List<String>? recentPaths,
    bool? isScanning,
    bool? isSearchingOnline,
    bool? isLoadingMoreOnline,
    String? exploreQuery,
    YtMusicSearchFilter? exploreFilter,
    String? exploreContinuationToken,
    bool clearExploreContinuation = false,
    String? activeCategoryId,
    int? cacheSizeBytes,
    int? cacheLimitMb,
    int? cachedTrackCount,
    String? errorMessage,
    bool clearError = false,
    double? playbackSpeed,
    int? sleepTimerRemainingSeconds,
    bool clearSleepTimer = false,
    bool? sleepAfterCurrentTrack,
    bool? equalizerEnabled,
    String? equalizerPresetName,
    int? eqMinLevelMb,
    int? eqMaxLevelMb,
    List<int>? eqCenterFreqsHz,
    List<int>? eqBandLevelsMb,
    int? bassBoostStrength,
    int? virtualizerStrength,
    int? loudnessGainMb,
  }) {
    return MusicPlayerState(
      libraryTracks: libraryTracks ?? this.libraryTracks,
      exploreTracks: exploreTracks ?? this.exploreTracks,
      exploreCollections: exploreCollections ?? this.exploreCollections,
      discoveryShelves: discoveryShelves ?? this.discoveryShelves,
      isLoadingDiscoveryFeed:
          isLoadingDiscoveryFeed ?? this.isLoadingDiscoveryFeed,
      discoveryFeedOffline: discoveryFeedOffline ?? this.discoveryFeedOffline,
      localPlaylists: localPlaylists ?? this.localPlaylists,
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      queuedPaths: queuedPaths ?? this.queuedPaths,
      suggestedPaths: suggestedPaths ?? this.suggestedPaths,
      contextName: clearContext ? contextName : (contextName ?? this.contextName),
      contextId: clearContext ? contextId : (contextId ?? this.contextId),
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      repeatMode: repeatMode ?? this.repeatMode,
      autoRadioEnabled: autoRadioEnabled ?? this.autoRadioEnabled,
      isLoadingRadio: isLoadingRadio ?? this.isLoadingRadio,
      favoritePaths: favoritePaths ?? this.favoritePaths,
      recentPaths: recentPaths ?? this.recentPaths,
      isScanning: isScanning ?? this.isScanning,
      isSearchingOnline: isSearchingOnline ?? this.isSearchingOnline,
      isLoadingMoreOnline: isLoadingMoreOnline ?? this.isLoadingMoreOnline,
      exploreQuery: exploreQuery ?? this.exploreQuery,
      exploreFilter: exploreFilter ?? this.exploreFilter,
      exploreContinuationToken: clearExploreContinuation
          ? null
          : (exploreContinuationToken ?? this.exploreContinuationToken),
      activeCategoryId: activeCategoryId ?? this.activeCategoryId,
      cacheSizeBytes: cacheSizeBytes ?? this.cacheSizeBytes,
      cacheLimitMb: cacheLimitMb ?? this.cacheLimitMb,
      cachedTrackCount: cachedTrackCount ?? this.cachedTrackCount,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      sleepTimerRemainingSeconds: clearSleepTimer
          ? null
          : (sleepTimerRemainingSeconds ?? this.sleepTimerRemainingSeconds),
      sleepAfterCurrentTrack:
          sleepAfterCurrentTrack ?? this.sleepAfterCurrentTrack,
      equalizerEnabled: equalizerEnabled ?? this.equalizerEnabled,
      equalizerPresetName: equalizerPresetName ?? this.equalizerPresetName,
      eqMinLevelMb: eqMinLevelMb ?? this.eqMinLevelMb,
      eqMaxLevelMb: eqMaxLevelMb ?? this.eqMaxLevelMb,
      eqCenterFreqsHz: eqCenterFreqsHz ?? this.eqCenterFreqsHz,
      eqBandLevelsMb: eqBandLevelsMb ?? this.eqBandLevelsMb,
      bassBoostStrength: bassBoostStrength ?? this.bassBoostStrength,
      virtualizerStrength: virtualizerStrength ?? this.virtualizerStrength,
      loudnessGainMb: loudnessGainMb ?? this.loudnessGainMb,
    );
  }

  @override
  List<Object?> get props => [
        libraryTracks,
        exploreTracks,
        exploreCollections,
        discoveryShelves,
        isLoadingDiscoveryFeed,
        discoveryFeedOffline,
        localPlaylists,
        queue,
        currentIndex,
        queuedPaths,
        suggestedPaths,
        contextName,
        contextId,
        isPlaying,
        isBuffering,
        position,
        duration,
        shuffleEnabled,
        repeatMode,
        autoRadioEnabled,
        isLoadingRadio,
        favoritePaths,
        recentPaths,
        isScanning,
        isSearchingOnline,
        isLoadingMoreOnline,
        exploreQuery,
        exploreFilter,
        exploreContinuationToken,
        activeCategoryId,
        cacheSizeBytes,
        cacheLimitMb,
        cachedTrackCount,
        errorMessage,
        playbackSpeed,
        sleepTimerRemainingSeconds,
        sleepAfterCurrentTrack,
        equalizerEnabled,
        equalizerPresetName,
        eqMinLevelMb,
        eqMaxLevelMb,
        eqCenterFreqsHz,
        eqBandLevelsMb,
        bassBoostStrength,
        virtualizerStrength,
        loudnessGainMb,
      ];
}
