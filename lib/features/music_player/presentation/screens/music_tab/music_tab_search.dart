part of '../music_tab.dart';

// ignore_for_file: invalid_use_of_protected_member

/// Search results and the desktop track table slivers.
extension _MusicTabSearch on _MusicTabState {
  Widget _buildSearchResultsList(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final cols = state.exploreCollections;
    final tracks = state.exploreTracks;

    final local = _localQuery.isEmpty
        ? UnifiedLocalResults.empty
        : _localSearchCache.resolve(
            query: _localQuery,
            library: state.libraryTracks,
            queue: state.queue,
          );
    final noOnline = cols.isEmpty && tracks.isEmpty;
    // Online request for this text has not started yet (debounce) or runs.
    final onlinePending =
        _localQuery.length >= 2 && state.exploreQuery != _localQuery;
    final onlineBusy = state.isSearchingOnline || onlinePending;
    final onlineUnavailable =
        noOnline &&
        !onlineBusy &&
        (state.errorMessage?.startsWith('Error buscando') ?? false);
    final queryLabel = _localQuery.isNotEmpty
        ? _localQuery
        : state.exploreQuery;

    if (local.isEmpty && noOnline) {
      if (onlineBusy) {
        return VyroPulseLoader(tokens: tokens, label: 'Buscando música');
      }
      return VyroEmptyNote(
        tokens: tokens,
        icon: onlineUnavailable
            ? Icons.cloud_off_rounded
            : Icons.search_off_rounded,
        title: 'Sin resultados para "$queryLabel"',
        body: onlineUnavailable
            ? 'No hay conexión: solo se buscó en tu dispositivo y en la cola. '
                  'Prueba con otra palabra o vuelve a intentarlo en línea.'
            : _localQuery.length < 2
            ? 'Sigue escribiendo para buscar también en línea.'
            : 'No encontramos nada en tu dispositivo ni en línea. '
                  'Prueba con otra palabra o cambia el filtro.',
      );
    }

    final hasMoreSlot =
        state.isLoadingMoreOnline || state.exploreContinuationToken != null;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        final metrics = notification.metrics;
        if (metrics.pixels >= metrics.maxScrollExtent - 300) {
          cubit.loadMoreOnlineMusic();
        }
        // Row offsets are only meaningful when no local section sits above.
        if (notification is ScrollEndNotification &&
            tracks.isNotEmpty &&
            local.isEmpty) {
          final perRow = _isDesktop && _layoutWidth < kMusicTableBreakpoint
              ? (_layoutWidth / 356).floor().clamp(1, 8)
              : 1;
          final firstIdx = ((metrics.pixels / kMusicRowExtent).floor() * perRow)
              .clamp(0, tracks.length - 1);
          final endIdx = (firstIdx + 5).clamp(0, tracks.length);
          cubit.warmVisibleExploreTracks(tracks.sublist(firstIdx, endIdx));
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= kMusicDesktopBreakpoint;
          final hp = isWide ? kMusicDesktopPad : 12.0;

          Widget buildTrackRow(int trackIdx) {
            final track = tracks[trackIdx];
            final isActive = state.currentTrack?.path == track.path;
            return RepaintBoundary(
              child: VyroTrackRow(
                key: ValueKey('ytm_${track.path}'),
                track: track,
                isActive: isActive,
                isPlaying: isActive && state.isPlaying,
                isFavorite: state.favoritePaths.contains(track.path),
                tokens: tokens,
                onTap: () => cubit.playFromSearch(track, searchResults: tracks),
                onFavoriteToggle: () => cubit.toggleFavorite(track.path),
                onDownloadTap: _canDownloadTracks && track.shareableUrl != null
                    ? () => _downloadTrackPermanently(context, track)
                    : null,
                onLongPress: () =>
                    _showTrackContextMenu(context, tokens, track),
              ),
            );
          }

          Widget buildColRow(int idx) => VyroCollectionRowTile(
            item: cols[idx],
            tokens: tokens,
            onTap: () =>
                VyroCollectionDetailScreen.openCollection(context, cols[idx]),
          );

          const gridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 340,
            crossAxisSpacing: 16,
            mainAxisExtent: kMusicRowExtent,
          );

          final headerPad = isWide ? kMusicDesktopPad : 20.0;
          final showOnlineHeader = local.isNotEmpty;

          return CustomScrollView(
            slivers: [
              ..._localSearchSlivers(
                context: context,
                tokens: tokens,
                state: state,
                local: local,
                isWide: isWide,
                hp: headerPad,
              ),
              if (showOnlineHeader &&
                  (!noOnline ||
                      onlineBusy ||
                      state.exploreQuery.isNotEmpty))
                _searchSectionHeader(
                  tokens,
                  'En línea',
                  hp: headerPad,
                  top: 16,
                ),
              if (noOnline && onlineBusy)
                _onlineStatusSliver(
                  tokens,
                  hp: headerPad,
                  text: 'Buscando en línea…',
                  loading: true,
                )
              else if (onlineUnavailable && local.isNotEmpty)
                _onlineStatusSliver(
                  tokens,
                  hp: headerPad,
                  text:
                      'Sin conexión: los resultados en línea no están '
                      'disponibles. Mostrando solo tu dispositivo.',
                )
              else if (noOnline &&
                  local.isNotEmpty &&
                  state.exploreQuery.isNotEmpty)
                _onlineStatusSliver(
                  tokens,
                  hp: headerPad,
                  icon: Icons.search_off_rounded,
                  text: 'Sin resultados en línea para "${state.exploreQuery}".',
                ),
              if (cols.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hp, 0, hp, 8),
                  sliver: isWide
                      ? SliverGrid(
                          delegate: SliverChildBuilderDelegate(
                            (_, idx) => buildColRow(idx),
                            childCount: cols.length,
                          ),
                          gridDelegate: gridDelegate,
                        )
                      : SliverFixedExtentList(
                          itemExtent: kMusicRowExtent,
                          delegate: SliverChildBuilderDelegate(
                            (_, idx) => buildColRow(idx),
                            childCount: cols.length,
                          ),
                        ),
                ),
              if (tracks.isNotEmpty && isWide)
                ..._desktopTrackSlivers(
                  context: context,
                  tokens: tokens,
                  state: state,
                  tracks: tracks,
                  keyPrefix: 'ytm_',
                  width: constraints.maxWidth,
                  onPlay: (t) => cubit.playFromSearch(t, searchResults: tracks),
                  canDownload: (t) =>
                      _canDownloadTracks && t.shareableUrl != null,
                )
              else if (tracks.isNotEmpty)
                // Narrow only: the wide case is handled by the branch above.
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  sliver: SliverFixedExtentList(
                    itemExtent: kMusicRowExtent,
                    delegate: SliverChildBuilderDelegate(
                      (_, idx) => buildTrackRow(idx),
                      childCount: tracks.length,
                    ),
                  ),
                ),
              if (hasMoreSlot)
                SliverToBoxAdapter(
                  child: state.isLoadingMoreOnline
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: tokens.primary,
                              ),
                            ),
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Center(
                            child: VyroTonalAction(
                              tokens: tokens,
                              icon: Icons.expand_more_rounded,
                              label: 'Cargar más',
                              onTap: cubit.loadMoreOnlineMusic,
                            ),
                          ),
                        ),
                ),
              SliverToBoxAdapter(
                child: SizedBox(height: musicDockSpace(context)),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Desktop track listing: a table (title / artist / album / duration) from
  /// 1000px, otherwise a multi-column grid of rows with 56px art.
  List<Widget> _desktopTrackSlivers({
    required BuildContext context,
    required VyroThemeTokens tokens,
    required MusicPlayerState state,
    required List<VyroAudioTrack> tracks,
    required String keyPrefix,
    required double width,
    required void Function(VyroAudioTrack track) onPlay,
    required bool Function(VyroAudioTrack track) canDownload,
    bool autofocusFirst = false,
  }) {
    final cubit = context.read<MusicPlayerCubit>();
    final table = width >= kMusicTableBreakpoint;

    Widget row(int i) {
      final track = tracks[i];
      final isActive = state.currentTrack?.path == track.path;
      final isPlaying = isActive && state.isPlaying;
      final isFav = state.favoritePaths.contains(track.path);
      void download() => _downloadTrackPermanently(context, track);
      void menu() => _showTrackContextMenu(context, tokens, track);
      final focusFirst = autofocusFirst && VyroDevice.isTv && i == 0;
      return RepaintBoundary(
        child: table
            ? VyroTrackTableRow(
                key: ValueKey('$keyPrefix${track.path}'),
                autofocus: focusFirst,
                track: track,
                isActive: isActive,
                isPlaying: isPlaying,
                isFavorite: isFav,
                tokens: tokens,
                onTap: () => onPlay(track),
                onFavoriteToggle: () => cubit.toggleFavorite(track.path),
                onDownloadTap: canDownload(track) ? download : null,
                onLongPress: menu,
              )
            : VyroTrackRow(
                key: ValueKey('$keyPrefix${track.path}'),
                autofocus: focusFirst,
                track: track,
                artSize: 56,
                isActive: isActive,
                isPlaying: isPlaying,
                isFavorite: isFav,
                tokens: tokens,
                onTap: () => onPlay(track),
                onFavoriteToggle: () => cubit.toggleFavorite(track.path),
                onDownloadTap: canDownload(track) ? download : null,
                onLongPress: menu,
              ),
      );
    }

    if (table) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            kMusicDesktopPad,
            4,
            kMusicDesktopPad,
            4,
          ),
          sliver: SliverToBoxAdapter(
            child: VyroTrackTableHeader(tokens: tokens),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            kMusicDesktopPad,
            0,
            kMusicDesktopPad,
            12,
          ),
          sliver: SliverFixedExtentList(
            itemExtent: kMusicTableRowExtent,
            delegate: SliverChildBuilderDelegate(
              (_, i) => row(i),
              childCount: tracks.length,
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          kMusicDesktopPad,
          0,
          kMusicDesktopPad,
          12,
        ),
        sliver: SliverGrid(
          delegate: SliverChildBuilderDelegate(
            (_, i) => row(i),
            childCount: tracks.length,
          ),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 340,
            crossAxisSpacing: 16,
            mainAxisExtent: kMusicRowExtent,
          ),
        ),
      ),
    ];
  }
}
