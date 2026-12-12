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
        }
      }

      final fetchedAt = _discoveryFetchedAt;
      if (!forceRefresh &&
          fetchedAt != null &&
          state.discoveryShelves.isNotEmpty) {
        final age = _discoverFeedCache.now().difference(fetchedAt);
        if (age < DiscoverFeedCache.freshFor) return;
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
