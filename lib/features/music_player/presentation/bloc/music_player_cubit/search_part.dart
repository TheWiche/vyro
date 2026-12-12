part of '../music_player_cubit.dart';

/// Online search, discovery feed and collection details.
mixin _SearchMixin on _MusicPlayerCubitBase {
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
                isCachedOffline: _cachedVideoIdsSet.contains(
                  t.effectiveVideoId,
                ),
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
          state.copyWith(isSearchingOnline: false, isLoadingMoreOnline: false),
        );
      }
      unawaited(_syncCachedVideoIdsQuietly(gen));
    } catch (e) {
      if (isClosed || gen != _searchGeneration) return;
      emit(
        state.copyWith(
          isSearchingOnline: false,
          isLoadingMoreOnline: false,
          errorMessage:
              'Error buscando en línea. Revisa tu conexión e inténtalo '
              'de nuevo.',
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
              isCachedOffline: _cachedVideoIdsSet.contains(t.effectiveVideoId),
            ),
          )
          .toList();

      emit(
        state.copyWith(
          exploreTracks: [...state.exploreTracks, ...additions],
          exploreCollections: [
            ...state.exploreCollections,
            ...page.collections.where(
              (c) => !state.exploreCollections.any(
                (e) => e.browseId == c.browseId,
              ),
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

  // ─── Collections (Albums/Artists/Playlists) ───────────────────────────────

  Future<YtMusicCollectionDetail?> fetchCollectionDetail(
    String browseId,
  ) async {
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
}
