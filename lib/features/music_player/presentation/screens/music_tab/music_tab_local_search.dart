part of '../music_tab.dart';

// ignore_for_file: invalid_use_of_protected_member

/// Local ("En tu dispositivo" / "En la cola") sections of the unified search
/// and the small status rows of the online section.
extension _MusicTabLocalSearch on _MusicTabState {
  Widget _searchSectionHeader(
    VyroThemeTokens tokens,
    String text, {
    required double hp,
    double top = 6,
  }) {
    return SliverToBoxAdapter(
      child: Semantics(
        header: true,
        child: _sectionTitle(tokens, text, top: top, horizontal: hp),
      ),
    );
  }

  /// Slivers for the local matches. Empty when there is nothing to show.
  List<Widget> _localSearchSlivers({
    required BuildContext context,
    required VyroThemeTokens tokens,
    required MusicPlayerState state,
    required UnifiedLocalResults local,
    required bool isWide,
    required double hp,
  }) {
    if (local.isEmpty) return const [];
    final cubit = context.read<MusicPlayerCubit>();
    final cap = kLocalSectionCap;
    final canExpand = local.library.length > cap || local.queue.length > cap;

    List<VyroAudioTrack> visible(List<VyroAudioTrack> all) =>
        _localExpanded || all.length <= cap ? all : all.sublist(0, cap);

    Widget row(
      VyroAudioTrack track,
      String prefix,
      String origin,
      void Function() onPlay,
    ) {
      final isActive = state.currentTrack?.path == track.path;
      return RepaintBoundary(
        child: Semantics(
          label: '$origin: ${track.title}, ${track.displayArtist}',
          child: VyroTrackRow(
            key: ValueKey('$prefix${track.path}'),
            track: track,
            isActive: isActive,
            isPlaying: isActive && state.isPlaying,
            isFavorite: state.favoritePaths.contains(track.path),
            tokens: tokens,
            onTap: onPlay,
            onFavoriteToggle: () => cubit.toggleFavorite(track.path),
            // Local rows never offer downloads (already on the device, and
            // TV is music-only).
            onDownloadTap: null,
            onLongPress: () => _showTrackContextMenu(context, tokens, track),
          ),
        ),
      );
    }

    Widget list(List<VyroAudioTrack> items, IndexedWidgetBuilder builder) {
      final delegate = SliverChildBuilderDelegate(
        builder,
        childCount: items.length,
      );
      return SliverPadding(
        padding: EdgeInsets.fromLTRB(isWide ? hp : 12, 0, isWide ? hp : 12, 8),
        sliver: isWide
            ? SliverGrid(
                delegate: delegate,
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 340,
                  crossAxisSpacing: 16,
                  mainAxisExtent: kMusicRowExtent,
                ),
              )
            : SliverFixedExtentList(
                itemExtent: kMusicRowExtent,
                delegate: delegate,
              ),
      );
    }

    final lib = visible(local.library);
    final queue = visible(local.queue);
    return [
      if (lib.isNotEmpty) ...[
        _searchSectionHeader(tokens, 'En tu dispositivo', hp: hp),
        list(
          lib,
          (_, i) => row(lib[i], 'loc_', 'En tu dispositivo', () {
            unawaited(cubit.playTrack(lib[i], queue: local.library));
            _openNowPlayingOnTv(context);
          }),
        ),
      ],
      if (queue.isNotEmpty) ...[
        _searchSectionHeader(tokens, 'En la cola', hp: hp),
        list(
          queue,
          (_, i) => row(queue[i], 'que_', 'En la cola', () {
            unawaited(cubit.playTrack(queue[i], queue: state.queue));
            _openNowPlayingOnTv(context);
          }),
        ),
      ],
      if (canExpand)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(hp, 0, hp, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                button: true,
                label: _localExpanded
                    ? 'Ver menos resultados de tu dispositivo'
                    : 'Ver todos los resultados de tu dispositivo, '
                          '${local.total} en total',
                excludeSemantics: true,
                child: VyroTonalAction(
                  tokens: tokens,
                  icon: _localExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  label: _localExpanded
                      ? 'Ver menos'
                      : 'Ver todo (${local.total})',
                  onTap: () => setState(() => _localExpanded = !_localExpanded),
                ),
              ),
            ),
          ),
        ),
    ];
  }

  /// One-line status inside the online section (searching / unavailable).
  Widget _onlineStatusSliver(
    VyroThemeTokens tokens, {
    required double hp,
    required String text,
    bool loading = false,
    IconData icon = Icons.cloud_off_rounded,
  }) {
    return SliverToBoxAdapter(
      child: Semantics(
        liveRegion: true,
        label: text,
        excludeSemantics: true,
        child: Padding(
          padding: EdgeInsets.fromLTRB(hp, 4, hp, 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                if (loading)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tokens.primary,
                    ),
                  )
                else
                  Icon(icon, size: 18, color: tokens.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: VyroTypography.bodySmall.copyWith(
                      color: tokens.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
