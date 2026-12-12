part of '../music_tab.dart';

// ignore_for_file: invalid_use_of_protected_member

/// Discovery shelves (phone and desktop) and track stacks.
extension _MusicTabShelves on _MusicTabState {
  /// Desktop shelves: horizontal carousels with hover arrows and large covers.
  List<Widget> _buildShelvesDesktop(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final out = <Widget>[];
    var stackTurn = true;

    Widget trackCarousel(
      List<VyroAudioTrack> tracks,
      double size,
      double radius,
    ) {
      return VyroDesktopCarousel(
        tokens: tokens,
        height: VyroCoverCard.heightFor(size, hasSubtitle: true),
        itemWidth: size,
        gap: 20,
        arrowTop: size / 2 - 20,
        itemCount: tracks.length,
        itemBuilder: (_, i) => _trackCover(
          context,
          tokens,
          state,
          tracks[i],
          tracks,
          size,
          radius,
        ),
      );
    }

    for (var s = 0; s < state.discoveryShelves.length; s++) {
      final shelf = state.discoveryShelves[s];
      if (shelf.isEmpty) continue;
      final isHeroShelf = out.isEmpty;
      out.add(
        _sectionTitle(
          tokens,
          shelf.title,
          top: 36,
          horizontal: kMusicDesktopPad,
        ),
      );

      if (shelf.collections.isNotEmpty) {
        final allArtists = shelf.collections.every(
          (c) => c.type == YtMusicCollectionType.artist,
        );
        final double size = isHeroShelf ? 200 : (allArtists ? 160 : 184);
        out.add(
          VyroDesktopCarousel(
            tokens: tokens,
            height: VyroCoverCard.heightFor(size, hasSubtitle: true),
            itemWidth: size,
            gap: 20,
            arrowTop: size / 2 - 20,
            itemCount: shelf.collections.length,
            itemBuilder: (_, i) {
              final col = shelf.collections[i];
              final isArtist = col.type == YtMusicCollectionType.artist;
              return VyroCoverCard(
                tokens: tokens,
                thumbnailUrl: col.thumbnailUrl,
                title: col.title,
                subtitle: col.subtitle,
                size: size,
                radius: isHeroShelf ? 22 : 20,
                circle: isArtist,
                hoverPlay: true,
                hoverIcon: Icons.arrow_forward_rounded,
                fallbackIcon: isArtist
                    ? Icons.person_rounded
                    : Icons.album_rounded,
                onTap: () =>
                    VyroCollectionDetailScreen.openCollection(context, col),
              );
            },
          ),
        );
      }

      if (shelf.tracks.isNotEmpty) {
        final tracks = shelf.tracks;
        if (isHeroShelf) {
          out.add(trackCarousel(tracks, 200, 22));
        } else if (stackTurn) {
          stackTurn = false;
          const perStack = 3;
          final pages = (tracks.length / perStack).ceil();
          out.add(
            VyroDesktopCarousel(
              tokens: tokens,
              height: kMusicRowExtent * perStack,
              itemWidth: 340,
              gap: 16,
              arrowTop: kMusicRowExtent * perStack / 2 - 20,
              itemCount: pages,
              itemBuilder: (_, page) {
                final start = page * perStack;
                final end = (start + perStack).clamp(0, tracks.length);
                return SizedBox(
                  width: 340,
                  child: Column(
                    children: [
                      for (var i = start; i < end; i++)
                        SizedBox(
                          height: kMusicRowExtent,
                          child: VyroTrackRow(
                            key: ValueKey('shelf_${tracks[i].path}'),
                            track: tracks[i],
                            compact: true,
                            artSize: 56,
                            isActive:
                                state.currentTrack?.path == tracks[i].path,
                            isPlaying:
                                state.currentTrack?.path == tracks[i].path &&
                                state.isPlaying,
                            isFavorite: state.favoritePaths.contains(
                              tracks[i].path,
                            ),
                            tokens: tokens,
                            onTap: () =>
                                cubit.playTrack(tracks[i], queue: tracks),
                            onFavoriteToggle: () =>
                                cubit.toggleFavorite(tracks[i].path),
                            onLongPress: () => _showTrackContextMenu(
                              context,
                              tokens,
                              tracks[i],
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        } else {
          stackTurn = true;
          out.add(trackCarousel(tracks, 184, 18));
        }
      }
    }
    return out;
  }

  /// Shelves with deliberately mixed shapes:
  /// first shelf = large covers; then compact stacked rows, mid covers and
  /// discs for artists, alternating so no two neighbours look alike.
  List<Widget> _buildShelves(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final out = <Widget>[];
    var stackTurn = true;

    for (var s = 0; s < state.discoveryShelves.length; s++) {
      final shelf = state.discoveryShelves[s];
      if (shelf.isEmpty) continue;
      final isHeroShelf = out.isEmpty;
      out.add(_sectionTitle(tokens, shelf.title, top: isHeroShelf ? 32 : 28));

      if (shelf.collections.isNotEmpty) {
        final allArtists = shelf.collections.every(
          (c) => c.type == YtMusicCollectionType.artist,
        );
        final double size = isHeroShelf ? 168 : (allArtists ? 112 : 140);
        out.add(
          SizedBox(
            height: VyroCoverCard.heightFor(size, hasSubtitle: true),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: shelf.collections.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (_, i) {
                final col = shelf.collections[i];
                final isArtist = col.type == YtMusicCollectionType.artist;
                return VyroCoverCard(
                  tokens: tokens,
                  thumbnailUrl: col.thumbnailUrl,
                  title: col.title,
                  subtitle: col.subtitle,
                  size: size,
                  radius: isHeroShelf ? 22 : 20,
                  circle: isArtist,
                  fallbackIcon: isArtist
                      ? Icons.person_rounded
                      : Icons.album_rounded,
                  onTap: () =>
                      VyroCollectionDetailScreen.openCollection(context, col),
                );
              },
            ),
          ),
        );
      }

      if (shelf.tracks.isNotEmpty) {
        final tracks = shelf.tracks;
        if (isHeroShelf) {
          out.add(
            SizedBox(
              height: VyroCoverCard.heightFor(168, hasSubtitle: true),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: tracks.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) => _trackCover(
                  context,
                  tokens,
                  state,
                  tracks[i],
                  tracks,
                  168,
                  22,
                ),
              ),
            ),
          );
        } else if (stackTurn) {
          stackTurn = false;
          out.add(_buildTrackStacks(context, tokens, state, tracks));
        } else {
          stackTurn = true;
          out.add(
            SizedBox(
              height: VyroCoverCard.heightFor(132, hasSubtitle: true),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: tracks.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) => _trackCover(
                  context,
                  tokens,
                  state,
                  tracks[i],
                  tracks,
                  132,
                  18,
                ),
              ),
            ),
          );
        }
      }
    }
    return out;
  }

  Widget _trackCover(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
    VyroAudioTrack track,
    List<VyroAudioTrack> queue,
    double size,
    double radius,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    return VyroCoverCard(
      tokens: tokens,
      artworkPath: track.artworkPath,
      thumbnailUrl: track.thumbnailUrl,
      title: track.title,
      subtitle: track.displayArtist,
      size: size,
      radius: radius,
      active: state.currentTrack?.path == track.path,
      hoverPlay: _isDesktop,
      fallbackIcon: Icons.music_note_rounded,
      onTap: () => cubit.playTrack(track, queue: queue),
      onLongPress: () => _showTrackContextMenu(context, tokens, track),
    );
  }

  /// Horizontal pages, each a stack of three compact rows.
  Widget _buildTrackStacks(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
    List<VyroAudioTrack> tracks,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    const perStack = 3;
    final pages = (tracks.length / perStack).ceil();
    final width = (MediaQuery.sizeOf(context).width * 0.86).clamp(260.0, 360.0);

    return SizedBox(
      height: kMusicRowExtent * perStack,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: pages,
        itemBuilder: (_, page) {
          final start = page * perStack;
          final end = (start + perStack).clamp(0, tracks.length);
          return SizedBox(
            width: width,
            child: Column(
              children: [
                for (var i = start; i < end; i++)
                  SizedBox(
                    height: kMusicRowExtent,
                    child: VyroTrackRow(
                      key: ValueKey('shelf_${tracks[i].path}'),
                      track: tracks[i],
                      compact: true,
                      isActive: state.currentTrack?.path == tracks[i].path,
                      isPlaying:
                          state.currentTrack?.path == tracks[i].path &&
                          state.isPlaying,
                      isFavorite: state.favoritePaths.contains(tracks[i].path),
                      tokens: tokens,
                      onTap: () => cubit.playTrack(tracks[i], queue: tracks),
                      onFavoriteToggle: () =>
                          cubit.toggleFavorite(tracks[i].path),
                      onLongPress: () =>
                          _showTrackContextMenu(context, tokens, tracks[i]),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
