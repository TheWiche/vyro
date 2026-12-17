part of '../music_tab.dart';

// ignore_for_file: invalid_use_of_protected_member

/// Discover header, feed and empty state.
extension _MusicTabDiscover on _MusicTabState {
  Widget _buildDiscover(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final hasSearchQuery =
        _localQuery.isNotEmpty ||
        state.exploreQuery.isNotEmpty ||
        state.exploreTracks.isNotEmpty ||
        state.exploreCollections.isNotEmpty;

    final headline = Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Descubrir',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.headingLarge.copyWith(
                fontSize: 36,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.4,
                height: 1.05,
                color: tokens.textPrimary,
              ),
            ),
          ),
          IconButton(
            onPressed: () => _openEqualizer(context),
            tooltip: 'Ecualizador',
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            icon: Icon(
              Icons.equalizer_rounded,
              color: state.equalizerEnabled
                  ? tokens.primary
                  : tokens.textSecondary.withValues(alpha: 0.7),
              size: 22,
            ),
          ),
        ],
      ),
    );

    final desktop = _isDesktop;
    final hp = desktop ? kMusicDesktopPad : 20.0;
    // TV is music-only: no "Videos" search filter.
    final searchFilters = [
      for (final f in YtMusicSearchFilter.values)
        if (!(VyroDevice.isTv && f == YtMusicSearchFilter.videos)) f,
    ];

    void clearSearch() {
      _searchDebounce?.cancel();
      _onlineSearchController.clear();
      _setLocalQuery('', immediate: true);
      cubit.searchOnlineMusic('');
      setState(() {});
    }

    // Desktop: headline left, search pill + mic + equalizer on the same row.
    // On narrow desktop/TV widths (e.g. 960x540 with a rail) the pill drops to
    // its own row so it never gets squeezed to a few pixels.
    final stackedHeader = _layoutWidth < 820;
    final desktopTitle = Text(
      'Descubrir',
      maxLines: 1,
      style: VyroTypography.headingLarge.copyWith(
        fontSize: 40,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.6,
        height: 1.05,
        color: tokens.textPrimary,
      ),
    );
    final desktopSearch = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: stackedHeader ? 720 : 560),
      child: _buildPill(
        tokens: tokens,
        controller: _onlineSearchController,
        hint: 'Canciones, álbumes o artistas',
        onTap: cubit.prewarmConnections,
        onSubmitted: _submitOnlineSearch,
        onChanged: _onOnlineSearchChanged,
        showClear: _onlineSearchController.text.isNotEmpty,
        onClear: clearSearch,
        padding: EdgeInsets.zero,
      ),
    );
    final desktopActions = <Widget>[
      // Song recognition needs the microphone: not offered on TV.
      if (!VyroDevice.isTv) ...[
        Tooltip(
          message: 'Reconocer canción',
          child: Material(
            color: tokens.primary,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onListenMusic,
              child: SizedBox(
                width: 56,
                height: 56,
                child: Icon(
                  Icons.mic_rounded,
                  size: 24,
                  color: tokens.onPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
      ],
      IconButton(
        onPressed: () => _openEqualizer(context),
        tooltip: 'Ecualizador',
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        icon: Icon(
          Icons.equalizer_rounded,
          color: state.equalizerEnabled
              ? tokens.primary
              : tokens.textSecondary.withValues(alpha: 0.7),
          size: 22,
        ),
      ),
    ];
    final desktopHeader = Padding(
      padding: const EdgeInsets.fromLTRB(
        kMusicDesktopPad,
        32,
        kMusicDesktopPad,
        18,
      ),
      child: stackedHeader
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: desktopTitle),
                    ...desktopActions,
                  ],
                ),
                const SizedBox(height: 14),
                desktopSearch,
              ],
            )
          : Row(
              children: [
                desktopTitle,
                const SizedBox(width: 32),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: desktopSearch,
                  ),
                ),
                const SizedBox(width: 12),
                ...desktopActions,
              ],
            ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (desktop)
          desktopHeader
        else ...[
          AnimatedSize(
            duration: _dur(tokens, VyroMotion.base),
            curve: VyroMotion.settle,
            alignment: Alignment.topCenter,
            child: hasSearchQuery
                ? const SizedBox(width: double.infinity, height: 8)
                : headline,
          ),
          _buildPill(
            tokens: tokens,
            controller: _onlineSearchController,
            hint: 'Canciones, álbumes o artistas',
            onTap: cubit.prewarmConnections,
            onSubmitted: _submitOnlineSearch,
            onChanged: _onOnlineSearchChanged,
            showClear: _onlineSearchController.text.isNotEmpty,
            onClear: clearSearch,
            trailing: _buildListenButton(tokens),
          ),
        ],
        _buildErrorBanner(tokens, state, horizontal: hp),
        if (hasSearchQuery)
          SizedBox(
            height: musicChipRowHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: hp),
              itemCount: searchFilters.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final filter = searchFilters[i];
                return VyroChip(
                  label: filter.label,
                  active: state.exploreFilter == filter,
                  tokens: tokens,
                  onTap: () => cubit.setExploreFilter(filter),
                );
              },
            ),
          ),
        if (hasSearchQuery) const SizedBox(height: 6),
        if ((state.exploreTracks.isNotEmpty ||
                state.exploreCollections.isNotEmpty) &&
            state.isLoadingMoreOnline)
          Padding(
            padding: EdgeInsets.fromLTRB(hp, 0, hp, 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: tokens.primary,
                backgroundColor: tokens.textSecondary.withValues(alpha: 0.18),
              ),
            ),
          ),
        Expanded(
          // Local matches never wait for the network: the unified list owns
          // the "searching online" state itself.
          child: !hasSearchQuery
              ? _buildDiscoveryFeedView(context, tokens, state)
              : _buildSearchResultsList(context, tokens, state),
        ),
      ],
    );
  }

  Widget _sectionTitle(
    VyroThemeTokens tokens,
    String text, {
    double top = 28,
    double horizontal = 20,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontal, top, horizontal, 12),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: VyroTypography.headingMedium.copyWith(
          fontSize: 21,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
          color: tokens.textPrimary,
        ),
      ),
    );
  }

  Widget _buildDiscoveryFeedView(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final recents = state.recentTracks.take(12).toList();
    final heroTrack =
        state.currentTrack ?? (recents.isNotEmpty ? recents.first : null);
    final discs = recents.where((t) => t.path != heroTrack?.path).toList();

    if (_isDesktop) {
      return _buildDiscoveryFeedDesktop(
        context,
        tokens,
        state,
        recents,
        heroTrack,
        discs,
      );
    }

    return RefreshIndicator(
      color: tokens.primary,
      onRefresh: () => cubit.loadDiscoveryFeed(forceRefresh: true),
      child: ListView(
        padding: EdgeInsets.fromLTRB(0, 2, 0, musicDockSpace(context)),
        children: [
          // Moods: quiet tonal chips that start a search.
          SizedBox(
            height: musicChipRowHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: YtMusicService.quickCategories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, index) {
                final category = YtMusicService.quickCategories[index];
                return VyroChip(
                  label: category.label,
                  active: false,
                  tokens: tokens,
                  onTap: () {
                    _searchDebounce?.cancel();
                    _onlineSearchController.text = category.searchQuery;
                    _setLocalQuery(category.searchQuery, immediate: true);
                    cubit.loadExploreCategory(category);
                  },
                );
              },
            ),
          ),

          if (heroTrack != null) ...[
            const SizedBox(height: 20),
            _buildHero(context, tokens, state, heroTrack, recents),
          ],

          if (discs.isNotEmpty) ...[
            _sectionTitle(tokens, 'Volver a escuchar'),
            SizedBox(
              height: VyroCoverCard.heightFor(84, hasSubtitle: false),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: discs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 16),
                itemBuilder: (_, i) {
                  final track = discs[i];
                  return VyroCoverCard(
                    tokens: tokens,
                    artworkPath: track.artworkPath,
                    thumbnailUrl: track.thumbnailUrl,
                    title: track.title,
                    size: 84,
                    circle: true,
                    fallbackIcon: Icons.music_note_rounded,
                    onTap: () => cubit.playTrack(track, queue: recents),
                    onLongPress: () =>
                        _showTrackContextMenu(context, tokens, track),
                  );
                },
              ),
            ),
          ],

          if (state.isLoadingDiscoveryFeed && state.discoveryShelves.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 36),
              child: VyroPulseLoader(
                tokens: tokens,
                label: 'Preparando música para ti',
              ),
            )
          else if (state.discoveryShelves.isEmpty)
            _buildFeedEmpty(context, tokens, cubit)
          else ...[
            if (state.discoveryFeedOffline)
              VyroSavedContentHint(tokens: tokens),
            ..._buildShelves(context, tokens, state),
          ],
        ],
      ),
    );
  }

  // -- Desktop discover feed ---------------------------------------------------

  Widget _buildDiscoveryFeedDesktop(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
    List<VyroAudioTrack> recents,
    VyroAudioTrack? heroTrack,
    List<VyroAudioTrack> discs,
  ) {
    final cubit = context.read<MusicPlayerCubit>();

    final feed = ListView(
      // TV: build a couple of screens ahead so D-pad Down always finds the
      // next shelf (focus traversal only sees built items).
      scrollCacheExtent: VyroDevice.isTv
          ? const ScrollCacheExtent.pixels(1200)
          : null,
      padding: EdgeInsets.fromLTRB(0, 0, 0, musicDockSpace(context)),
      children: [
        SizedBox(
          height: musicChipRowHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: kMusicDesktopPad),
            itemCount: YtMusicService.quickCategories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, index) {
              final category = YtMusicService.quickCategories[index];
              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: VyroChip(
                  label: category.label,
                  active: false,
                  autofocus: VyroDevice.isTv && index == 0 && heroTrack == null,
                  tokens: tokens,
                  onTap: () {
                    _searchDebounce?.cancel();
                    _onlineSearchController.text = category.searchQuery;
                    _setLocalQuery(category.searchQuery, immediate: true);
                    cubit.loadExploreCategory(category);
                  },
                ),
              );
            },
          ),
        ),
        if (heroTrack != null) ...[
          const SizedBox(height: 28),
          _buildHeroDesktop(context, tokens, state, heroTrack, recents, discs),
        ],
        if (state.isLoadingDiscoveryFeed && state.discoveryShelves.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 36),
            child: VyroPulseLoader(
              tokens: tokens,
              label: 'Preparando música para ti',
            ),
          )
        else if (state.discoveryShelves.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _buildFeedEmpty(context, tokens, cubit),
          )
        else ...[
          if (state.discoveryFeedOffline)
            VyroSavedContentHint(tokens: tokens, horizontal: kMusicDesktopPad),
          ..._buildShelvesDesktop(context, tokens, state),
        ],
      ],
    );
    // No pull-to-refresh on TV: there is no touch (the empty state has a
    // "Reintentar" action instead).
    if (VyroDevice.isTv) return feed;
    return RefreshIndicator(
      color: tokens.primary,
      onRefresh: () => cubit.loadDiscoveryFeed(forceRefresh: true),
      child: feed,
    );
  }

  Widget _buildFeedEmpty(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerCubit cubit,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 0),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'No hay sugerencias por ahora',
              style: VyroTypography.headingSmall.copyWith(
                fontSize: 19,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              VyroDevice.isTv
                  ? 'Revisa tu conexión y reintenta, o abre tu música guardada.'
                  : 'Revisa tu conexión y reintenta. También puedes buscar una canción arriba o escuchar lo que ya guardaste.',
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                VyroTonalAction(
                  tokens: tokens,
                  icon: Icons.refresh_rounded,
                  label: 'Reintentar',
                  filled: true,
                  autofocus: VyroDevice.isTv,
                  onTap: () => cubit.loadDiscoveryFeed(forceRefresh: true),
                ),
                if (widget.onGoToLibrary != null)
                  VyroTonalAction(
                    tokens: tokens,
                    icon: Icons.folder_outlined,
                    label: 'Abrir guardadas',
                    onTap: widget.onGoToLibrary!,
                  ),
                if (!VyroDevice.isTv)
                  VyroTonalAction(
                    tokens: tokens,
                    icon: Icons.mic_rounded,
                    label: 'Reconocer canción',
                    onTap: widget.onListenMusic,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
