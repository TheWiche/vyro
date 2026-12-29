part of '../music_tab.dart';

// ignore_for_file: invalid_use_of_protected_member

/// Collection section: favorites, playlists and recents.
extension _MusicTabCollection on _MusicTabState {
  Widget _buildCollection(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    const panes = _CollectionPane.values;
    final content = switch (_pane) {
      _CollectionPane.favorites => _buildFavoritesTab(context, tokens, state),
      _CollectionPane.playlists => _buildPlaylistsTab(context, tokens, state),
      _CollectionPane.recents => _buildRecentsTab(context, tokens, state),
    };

    final desktop = _isDesktop;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        VyroEditorialTabs(
          labels: const ['Favoritos', 'Listas', 'Recientes'],
          index: panes.indexOf(_pane),
          padding: desktop
              ? const EdgeInsets.fromLTRB(
                  kMusicDesktopPad,
                  32,
                  kMusicDesktopPad,
                  16,
                )
              : const EdgeInsets.fromLTRB(20, 10, 20, 10),
          onChanged: (i) => setState(() => _pane = panes[i]),
        ),
        _buildErrorBanner(
          tokens,
          state,
          horizontal: desktop ? kMusicDesktopPad : 20,
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: _dur(tokens, VyroMotion.fast),
            switchInCurve: VyroMotion.settle,
            child: KeyedSubtree(key: ValueKey(_pane), child: content),
          ),
        ),
      ],
    );
  }

  Widget _buildFavoritesTab(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final allFavs = state.favoriteTracks;
    final q = _favQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? allFavs
        : allFavs
              .where(
                (t) =>
                    t.title.toLowerCase().contains(q) ||
                    t.displayArtist.toLowerCase().contains(q),
              )
              .toList();

    final desktop = _isDesktop;
    void clearFavSearch() {
      _favSearchController.clear();
      setState(() => _favQuery = '');
    }

    return Column(
      children: [
        // Filtering favorites needs typing: not offered on TV.
        if (allFavs.isNotEmpty && VyroDevice.isTv)
          const SizedBox.shrink()
        else if (allFavs.isNotEmpty && desktop)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              kMusicDesktopPad,
              0,
              kMusicDesktopPad,
              16,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: _buildPill(
                  tokens: tokens,
                  controller: _favSearchController,
                  hint: 'Buscar en favoritos',
                  onChanged: (v) => setState(() => _favQuery = v),
                  showClear: _favQuery.isNotEmpty,
                  onClear: clearFavSearch,
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
          )
        else if (allFavs.isNotEmpty)
          _buildPill(
            tokens: tokens,
            controller: _favSearchController,
            hint: 'Buscar en favoritos',
            onChanged: (v) => setState(() => _favQuery = v),
            showClear: _favQuery.isNotEmpty,
            onClear: clearFavSearch,
          ),
        Expanded(
          child: filtered.isEmpty
              ? VyroEmptyNote(
                  tokens: tokens,
                  icon: Icons.favorite_border_rounded,
                  title: allFavs.isEmpty
                      ? 'Aún no tienes favoritos'
                      : 'Nada coincide con tu búsqueda',
                  body: allFavs.isEmpty
                      ? 'Marca una canción con el corazón y aparecerá aquí.'
                      : 'Prueba con otra palabra.',
                )
              : desktop
              ? CustomScrollView(
                  slivers: [
                    ..._desktopTrackSlivers(
                      context: context,
                      tokens: tokens,
                      state: state,
                      tracks: filtered,
                      keyPrefix: 'fav_',
                      autofocusFirst: true,
                      width: _layoutWidth,
                      onPlay: (t) => cubit.playTrack(t, queue: filtered),
                      canDownload: (t) =>
                          _canDownloadTracks &&
                          t.isStreamTrack &&
                          t.shareableUrl != null,
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(height: musicDockSpace(context)),
                    ),
                  ],
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    0,
                    12,
                    musicDockSpace(context),
                  ),
                  itemExtent: kMusicRowExtent,
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final track = filtered[index];
                    final isActive = state.currentTrack?.path == track.path;
                    return RepaintBoundary(
                      child: VyroTrackRow(
                        key: ValueKey('fav_${track.path}'),
                        track: track,
                        isActive: isActive,
                        isPlaying: isActive && state.isPlaying,
                        isFavorite: state.favoritePaths.contains(track.path),
                        tokens: tokens,
                        onTap: () => cubit.playTrack(track, queue: filtered),
                        onFavoriteToggle: () =>
                            cubit.toggleFavorite(track.path),
                        onDownloadTap:
                            _canDownloadTracks &&
                                track.isStreamTrack &&
                                track.shareableUrl != null
                            ? () => _downloadTrackPermanently(context, track)
                            : null,
                        onLongPress: () =>
                            _showTrackContextMenu(context, tokens, track),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRecentsTab(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final recents = state.recentTracks;

    if (recents.isEmpty) {
      return VyroEmptyNote(
        tokens: tokens,
        icon: Icons.history_rounded,
        title: 'Todavía no has escuchado nada',
        body: 'Lo que reproduzcas aparecerá aquí para retomarlo rápido.',
      );
    }

    if (_isDesktop) {
      return CustomScrollView(
        slivers: [
          ..._desktopTrackSlivers(
            context: context,
            tokens: tokens,
            state: state,
            tracks: recents,
            keyPrefix: 'rec_',
            autofocusFirst: true,
            width: _layoutWidth,
            onPlay: (t) => cubit.playTrack(t, queue: recents),
            canDownload: (t) =>
                _canDownloadTracks && t.isStreamTrack && t.shareableUrl != null,
          ),
          SliverToBoxAdapter(child: SizedBox(height: musicDockSpace(context))),
        ],
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(12, 0, 12, musicDockSpace(context)),
      itemExtent: kMusicRowExtent,
      itemCount: recents.length,
      itemBuilder: (context, index) {
        final track = recents[index];
        final isActive = state.currentTrack?.path == track.path;
        return RepaintBoundary(
          child: VyroTrackRow(
            key: ValueKey('rec_${track.path}'),
            track: track,
            isActive: isActive,
            isPlaying: isActive && state.isPlaying,
            isFavorite: state.favoritePaths.contains(track.path),
            tokens: tokens,
            onTap: () => cubit.playTrack(track, queue: recents),
            onFavoriteToggle: () => cubit.toggleFavorite(track.path),
            onDownloadTap:
                _canDownloadTracks &&
                    track.isStreamTrack &&
                    track.shareableUrl != null
                ? () => _downloadTrackPermanently(context, track)
                : null,
            onLongPress: () => _showTrackContextMenu(context, tokens, track),
          ),
        );
      },
    );
  }

  Future<void> _showPlaylistMenu(
    BuildContext context,
    VyroThemeTokens tokens,
    VyroLocalPlaylist pl,
    Offset position,
  ) async {
    final cubit = context.read<MusicPlayerCubit>();
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final value = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      color: tokens.elevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: [
        // Renaming needs a keyboard: not offered on TV.
        if (!VyroDevice.isTv)
          PopupMenuItem(
            value: 'rename',
            child: Text(
              'Renombrar',
              style: VyroTypography.bodyMedium.copyWith(
                color: tokens.textPrimary,
              ),
            ),
          ),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            'Eliminar lista',
            style: VyroTypography.bodyMedium.copyWith(color: tokens.error),
          ),
        ),
      ],
    );
    if (!context.mounted) return;
    if (value == 'rename') {
      await _promptRenamePlaylist(context, tokens, pl);
    } else if (value == 'delete') {
      await cubit.deleteLocalPlaylist(pl.id);
    }
  }

  /// Desktop playlists: grid of cover cards, "Nueva playlist" first.
  Widget _buildPlaylistsDesktop(
    BuildContext context,
    VyroThemeTokens tokens,
    List<VyroLocalPlaylist> playlists,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    const spacing = 20.0;
    const maxExtent = 200.0;

    return LayoutBuilder(
      builder: (context, c) {
        final avail = c.maxWidth - kMusicDesktopPad * 2;
        final count = (avail / (maxExtent + spacing)).ceil().clamp(1, 24);
        final cell = (avail - spacing * (count - 1)) / count;

        return GridView.builder(
          padding: EdgeInsets.fromLTRB(
            kMusicDesktopPad,
            4,
            kMusicDesktopPad,
            musicDockSpace(context),
          ),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: maxExtent,
            crossAxisSpacing: spacing,
            mainAxisSpacing: 24,
            mainAxisExtent: cell + 58,
          ),
          itemCount: playlists.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return VyroNewPlaylistTile(
                tokens: tokens,
                size: cell,
                hasPlaylists: playlists.isNotEmpty,
                autofocus: VyroDevice.isTv,
                onTap: () => _promptCreatePlaylist(context, tokens),
              );
            }
            final pl = playlists[index - 1];
            return VyroPlaylistCard(
              key: ValueKey('pl_${pl.id}'),
              tokens: tokens,
              playlist: pl,
              size: cell,
              onOpen: () =>
                  VyroCollectionDetailScreen.openLocalPlaylist(context, pl.id),
              onPlay: pl.tracks.isEmpty
                  ? null
                  : () => cubit.playTrack(
                      pl.tracks.first,
                      queue: pl.tracks,
                      contextId: pl.id,
                      contextName: pl.name,
                    ),
              onMenu: (pos) => _showPlaylistMenu(context, tokens, pl, pos),
            );
          },
        );
      },
    );
  }

  Widget _buildPlaylistsTab(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final playlists = state.localPlaylists;

    if (_isDesktop) {
      return _buildPlaylistsDesktop(context, tokens, playlists);
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(12, 0, 12, musicDockSpace(context)),
      itemCount: playlists.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return VyroRowShell(
            tokens: tokens,
            onTap: () => _promptCreatePlaylist(context, tokens),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: tokens.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    color: tokens.primary,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Nueva lista',
                        style: musicRowTitle(tokens.primary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        playlists.isEmpty
                            ? 'Junta canciones de tu biblioteca y de lo que descubras'
                            : 'Crea otra lista y ponle nombre',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: musicRowMeta(tokens),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        final pl = playlists[index - 1];
        final count = pl.tracks.length;
        return VyroRowShell(
          tokens: tokens,
          onTap: () =>
              VyroCollectionDetailScreen.openLocalPlaylist(context, pl.id),
          child: Row(
            children: [
              VyroArt(
                artworkPath: pl.coverFilePath,
                thumbnailUrl: pl.coverUrl,
                size: 56,
                radius: 14,
                fallbackIcon: Icons.queue_music_rounded,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pl.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: musicRowTitle(tokens.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      count == 1 ? '1 canción' : '$count canciones',
                      style: musicRowMeta(tokens),
                    ),
                  ],
                ),
              ),
              if (pl.tracks.isNotEmpty)
                IconButton(
                  tooltip: 'Reproducir lista',
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: () => cubit.playTrack(
                    pl.tracks.first,
                    queue: pl.tracks,
                    contextId: pl.id,
                    contextName: pl.name,
                  ),
                  icon: Icon(
                    Icons.play_circle_rounded,
                    color: tokens.primary,
                    size: 30,
                  ),
                ),
              PopupMenuButton<String>(
                tooltip: 'Más opciones',
                icon: Icon(
                  Icons.more_horiz_rounded,
                  color: tokens.textSecondary,
                  size: 22,
                ),
                color: tokens.elevated,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                onSelected: (val) {
                  if (val == 'rename') {
                    _promptRenamePlaylist(context, tokens, pl);
                  } else if (val == 'delete') {
                    cubit.deleteLocalPlaylist(pl.id);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'rename',
                    child: Text(
                      'Renombrar',
                      style: VyroTypography.bodyMedium.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      'Eliminar lista',
                      style: VyroTypography.bodyMedium.copyWith(
                        color: tokens.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
