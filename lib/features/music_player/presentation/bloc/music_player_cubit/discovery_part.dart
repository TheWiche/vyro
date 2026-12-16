part of '../music_player_cubit.dart';

/// Discover (Descubrir) feed with stale-while-revalidate persistence.
///
/// Policy:
/// * First load with nothing in memory: render the saved feed immediately (no
///   spinner), then refresh in the background unless it is younger than
///   [DiscoverFeedCache.freshFor].
/// * A refresh only swaps the content when it actually differs, so the lists
///   (and their scroll position) do not jump.
/// * If a refresh fails while content is visible, the content stays and
///   [MusicPlayerState.discoveryFeedOffline] is raised for a subtle hint.
/// * `forceRefresh` (pull to refresh / "Reintentar") always hits the network.
mixin _DiscoveryMixin on _MusicPlayerCubitBase {
  Future<void> loadDiscoveryFeed({bool forceRefresh = false}) async {
    if (_discoveryInFlight) return;
    _discoveryInFlight = true;
    try {
      if (state.discoveryShelves.isEmpty) {
        final snapshot = await _discoverFeedCache.read();
        if (isClosed) return;
        if (snapshot != null && state.discoveryShelves.isEmpty) {
          _discoveryFetchedAt = snapshot.savedAt;
          emit(
            state.copyWith(
              discoveryShelves: _hydrateShelves(snapshot.shelves),
              isLoadingDiscoveryFeed: false,
            ),
          );
          _warmDiscoveryTracks();
        }
      }

      final fetchedAt = _discoveryFetchedAt;
      if (!forceRefresh &&
          fetchedAt != null &&
          state.discoveryShelves.isNotEmpty) {
        final age = _discoverFeedCache.now().difference(fetchedAt);
        if (age < DiscoverFeedCache.freshFor) {
          _warmDiscoveryTracks();
          return;
        }
      }

      await _refreshDiscoveryFeed(forceRefresh: forceRefresh);
    } finally {
      _discoveryInFlight = false;
    }
  }

  Future<void> _refreshDiscoveryFeed({required bool forceRefresh}) async {
    final hadContent = state.discoveryShelves.isNotEmpty;
    if (!hadContent) emit(state.copyWith(isLoadingDiscoveryFeed: true));

    List<YtMusicShelf> fresh = const [];
    try {
      fresh = await _ytMusicService.fetchDiscoveryFeed(
        forceRefresh: forceRefresh,
      );
    } catch (_) {
      fresh = const [];
    }
    if (isClosed) return;

    if (fresh.isEmpty) {
      // Keep whatever is on screen; only flag it when there is content.
      emit(
        state.copyWith(
          isLoadingDiscoveryFeed: false,
          discoveryFeedOffline: state.discoveryShelves.isNotEmpty,
        ),
      );
      return;
    }

    final hydrated = _hydrateShelves(fresh);
    final changed = !DiscoverFeedCache.sameFeed(
      state.discoveryShelves,
      hydrated,
    );
    _discoveryFetchedAt = _discoverFeedCache.now();
    emit(
      state.copyWith(
        discoveryShelves: changed ? hydrated : state.discoveryShelves,
        isLoadingDiscoveryFeed: false,
        discoveryFeedOffline: false,
      ),
    );
    unawaited(_discoverFeedCache.write(fresh));
    _warmDiscoveryTracks();
  }

  /// Songs a user is most likely to tap first on Discover: the head of the
  /// first shelves, in on-screen order. Their stream URLs are resolved ahead
  /// of time (cheap, kept ~90 min) and the first bytes of the top two are
  /// fetched, so a tap starts almost at once. Never competes with playback:
  /// starting a track cancels the warm-up, and nothing is fetched while a
  /// song is starting.
  void _warmDiscoveryTracks() {
    if (isClosed || state.discoveryShelves.isEmpty) return;
    final seen = <String>{};
    final tracks = <VyroAudioTrack>[];
    for (final shelf in state.discoveryShelves) {
      for (final t in shelf.tracks.take(3)) {
        final vid = t.effectiveVideoId;
        if (vid != null && vid.isNotEmpty && seen.add(vid)) tracks.add(t);
      }
      if (tracks.length >= 6) break;
    }
    _warmTopExploreUrls(
      tracks,
      urlLimit: 6,
      bytePrefetchLimit: state.isPlaying ? 0 : 2,
    );
  }

  List<YtMusicShelf> _hydrateShelves(List<YtMusicShelf> shelves) {
    return shelves
        .map(
          (s) => YtMusicShelf(
            title: s.title,
            tracks: s.tracks
                .map(
                  (t) => t.copyWith(
                    isCachedOffline: _cachedVideoIdsSet.contains(
                      t.effectiveVideoId,
                    ),
                  ),
                )
                .toList(),
            collections: s.collections,
          ),
        )
        .toList();
  }
}
