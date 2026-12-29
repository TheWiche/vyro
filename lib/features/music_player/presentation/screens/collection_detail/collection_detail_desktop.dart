part of '../vyro_collection_detail_screen.dart';

extension _CollectionDetailDesktop on _VyroCollectionDetailScreenState {
  Widget _buildDesktop(
    BuildContext context, {
    required VyroThemeTokens tokens,
    required Color? tint,
    required MusicPlayerState playerState,
    required VyroLocalPlaylist? localPl,
    required String title,
    required String subtitle,
    required String? artistName,
    required String? artistBrowseId,
    required String? thumbUrl,
    required String? localArtworkPath,
    required List<VyroAudioTrack> tracks,
    required bool isArtist,
  }) {
    final washDur = tokens.reduceAnimations ? Duration.zero : VyroMotion.slow;
    final washTop = tint == null
        ? tokens.background
        : Color.lerp(tokens.background, tint, 0.18)!;
    final washBottom = tint == null
        ? tokens.background
        : Color.lerp(tokens.background, tint, 0.06)!;
    final currentPath = playerState.currentTrack?.path;
    final playing = playerState.isPlaying;
    final tv = VyroDevice.isTv;
    final tvInsets = VyroDevice.tvSafeInsets(context);
    final leftArt = tv ? 240.0 : 340.0;

    void trailing(BuildContext ctx, int index, VyroAudioTrack track) {
      if (_isLocal && localPl != null) {
        context.read<MusicPlayerCubit>().removeTrackFromLocalPlaylist(
          localPl.id,
          index,
        );
      } else {
        VyroPlaylistPickerSheet.show(ctx, track);
      }
    }

    Future<void> trackMenu(
      BuildContext ctx,
      Offset pos,
      int index,
      VyroAudioTrack track,
    ) async {
      final overlay = Overlay.of(ctx).context.findRenderObject() as RenderBox;
      final canDownload = !tv && !_isLocal && track.shareableUrl != null;
      PopupMenuItem<String> item(String value, IconData icon, String label) {
        return PopupMenuItem<String>(
          value: value,
          child: Row(
            children: [
              Icon(icon, size: 20, color: tokens.textSecondary),
              const SizedBox(width: 12),
              Text(
                label,
                style: VyroTypography.label.copyWith(color: tokens.textPrimary),
              ),
            ],
          ),
        );
      }

      final choice = await showMenu<String>(
        context: ctx,
        color: tokens.elevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        position: RelativeRect.fromRect(
          pos & const Size(1, 1),
          Offset.zero & overlay.size,
        ),
        items: [
          item('play', Icons.play_arrow_rounded, 'Reproducir'),
          item('next', Icons.playlist_play_rounded, 'Reproducir siguiente'),
          item('queue', Icons.queue_music_rounded, 'Añadir a la cola'),
          item(
            'playlist',
            _isLocal
                ? Icons.remove_circle_outline_rounded
                : Icons.playlist_add_rounded,
            _isLocal
                ? 'Quitar de lista'
                : (tv ? 'Añadir a lista' : 'Guardar en lista'),
          ),
          if (canDownload)
            item('download', Icons.download_rounded, 'Descargar canción'),
        ],
      );
      if (choice == null || !ctx.mounted) return;
      switch (choice) {
        case 'play':
          _play(track, tracks);
        case 'next':
          _queue(track, next: true);
        case 'queue':
          _queue(track, next: false);
        case 'playlist':
          trailing(ctx, index, track);
        case 'download':
          _downloadSingleTrack(track);
      }
    }

    final left = Padding(
      padding: EdgeInsets.fromLTRB(tv ? 24 : 40, 0, 32, 0),
      child: SizedBox(
        width: leftArt,
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.only(top: 12, bottom: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  autofocus: tv && tracks.isEmpty,
                  onPressed: () => Navigator.of(context).maybePop(),
                  tooltip: tv ? 'Volver' : 'Volver (Esc)',
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: tokens.textPrimary,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(isArtist ? leftArt : 28),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 40,
                      offset: const Offset(0, 18),
                    ),
                  ],
                ),
                child: VyroArt(
                  artworkPath: localArtworkPath,
                  thumbnailUrl: thumbUrl,
                  size: leftArt,
                  radius: 28,
                  circle: isArtist,
                  cacheSize: 720,
                  fallbackIcon: isArtist
                      ? Icons.person_rounded
                      : Icons.album_rounded,
                ),
              ),
              const SizedBox(height: 26),
              Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.headingLarge.copyWith(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                  height: 1.08,
                  color: tokens.textPrimary,
                ),
              ),
              if (artistName != null && artistName.isNotEmpty) ...[
                const SizedBox(height: 8),
                InkWell(
                  onTap: artistBrowseId != null && artistBrowseId.isNotEmpty
                      ? () => VyroCollectionDetailScreen.openCollection(
                          context,
                          YtMusicCollectionItem(
                            browseId: artistBrowseId,
                            title: artistName,
                            type: YtMusicCollectionType.artist,
                          ),
                        )
                      : null,
                  mouseCursor: SystemMouseCursors.click,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      artistName,
                      style: VyroTypography.label.copyWith(
                        fontSize: 15,
                        color: artistBrowseId != null
                            ? tokens.primary
                            : tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
              if (!_isLocal && tracks.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '${tracks.length} canciones',
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
              if (tracks.isNotEmpty) ...[
                const SizedBox(height: 22),
                Row(
                  children: [
                    _tvFocusable(
                      autofocus: true,
                      radius: 20,
                      scale: 1.08,
                      onTap: () => _playAll(tracks),
                      child: Semantics(
                        button: true,
                        label: 'Reproducir',
                        child: Tooltip(
                          message: 'Reproducir',
                          child: Material(
                            color: tokens.primary,
                            borderRadius: BorderRadius.circular(20),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => _playAll(tracks),
                              canRequestFocus: !tv,
                              mouseCursor: SystemMouseCursors.click,
                              child: SizedBox(
                                width: 56,
                                height: 56,
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  size: 32,
                                  color: tokens.onPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    VyroCollectionActionIcon(
                      icon: Icons.shuffle_rounded,
                      tooltip: 'Reproducir al azar',
                      color: tokens.textPrimary,
                      onTap: () => _playAll(tracks, shuffled: true),
                    ),
                    if (!tv && tracks.any((t) => t.shareableUrl != null))
                      VyroCollectionActionIcon(
                        icon: Icons.download_for_offline_outlined,
                        tooltip: 'Descargar todo',
                        color: tokens.textPrimary,
                        onTap: () => _downloadAllTracks(tracks),
                      ),
                    if (!_isLocal)
                      VyroCollectionActionIcon(
                        icon: Icons.playlist_add_rounded,
                        tooltip: tv ? 'Añadir como lista' : 'Guardar como lista',
                        color: tokens.textPrimary,
                        onTap: () => _saveRemoteAsLocalPlaylist(title, tracks),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final right = LayoutBuilder(
      builder: (context, constraints) {
        final showAlbum = constraints.maxWidth >= 640;
        return CustomScrollView(
          physics: const ClampingScrollPhysics(),
          slivers: [
            if (tracks.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 68, 40, 8),
                  child: Text(
                    isArtist ? 'Canciones populares' : 'Canciones',
                    style: VyroTypography.headingSmall.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: VyroCollectionTableHeader(
                  tokens: tokens,
                  showAlbum: showAlbum,
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(8, 0, 32, 0),
                sliver: SliverList.builder(
                  itemCount: tracks.length,
                  itemBuilder: (ctx, index) {
                    final track = tracks[index];
                    return VyroCollectionDesktopTrackRow(
                      track: track,
                      tokens: tokens,
                      index: index,
                      active: currentPath == track.path,
                      playing: playing,
                      showAlbum: showAlbum,
                      canDownload:
                          !tv && !_isLocal && track.shareableUrl != null,
                      removable: _isLocal,
                      onTap: () => _play(track, tracks),
                      onDownload: () => _downloadSingleTrack(track),
                      onTrailing: () => trailing(ctx, index, track),
                      onContext: (pos) => trackMenu(ctx, pos, index, track),
                    );
                  },
                ),
              ),
            ] else
              const SliverToBoxAdapter(child: SizedBox(height: 68)),
            if (_detail != null && _detail!.albums.isNotEmpty)
              VyroCollectionCarouselSliver(
                title: 'Álbumes',
                items: _detail!.albums,
                tokens: tokens,
                hPad: 20,
                desktop: true,
              ),
            if (_detail != null && _detail!.singles.isNotEmpty)
              VyroCollectionCarouselSliver(
                title: 'Sencillos y EP',
                items: _detail!.singles,
                tokens: tokens,
                hPad: 20,
                desktop: true,
              ),
            if (_detail != null && _detail!.related.isNotEmpty)
              VyroCollectionCarouselSliver(
                title: 'Relacionados',
                items: _detail!.related,
                tokens: tokens,
                hPad: 20,
                desktop: true,
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        );
      },
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: !tv,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 452,
              child: AnimatedContainer(
                duration: washDur,
                curve: VyroMotion.settle,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [washTop, washBottom],
                  ),
                ),
              ),
            ),
            Padding(
              padding: tvInsets,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  left,
                  Expanded(child: right),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// TV only: D-pad focus + ring around a custom tappable.
  Widget _tvFocusable({
    required Widget child,
    required VoidCallback onTap,
    bool autofocus = false,
    double radius = 14,
    double scale = 1.03,
  }) {
    if (!VyroDevice.isTv) return child;
    return VyroFocusable(
      onTap: onTap,
      autofocus: autofocus,
      borderRadius: radius,
      focusScale: scale,
      child: child,
    );
  }

  /// TV only: ten-foot text (+15%) and visible focus on buttons / inkwells.
  Widget _tvScope(BuildContext context, VyroThemeTokens tokens, Widget child) {
    if (!VyroDevice.isTv) return child;
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        textScaler: TextScaler.linear(media.textScaler.scale(1.0) * 1.15),
      ),
      child: Theme(
        data: theme.copyWith(
          focusColor: tokens.primary.withValues(alpha: 0.22),
          iconButtonTheme: IconButtonThemeData(
            style: ButtonStyle(
              shape: const WidgetStatePropertyAll(CircleBorder()),
              side: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? BorderSide(color: tokens.primary, width: 3)
                    : null,
              ),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? tokens.primary.withValues(alpha: 0.16)
                    : null,
              ),
            ),
          ),
        ),
        child: child,
      ),
    );
  }
}
