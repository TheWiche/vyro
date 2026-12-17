import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/media_opener_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/vyro_editorial_tabs.dart';
import '../../../music_player/data/models/vyro_audio_track.dart';
import '../../../music_player/presentation/bloc/music_player_cubit.dart';
import '../../../music_player/presentation/bloc/music_player_state.dart';
import '../../../music_player/presentation/widgets/vyro_playlist_picker_sheet.dart';
import '../../data/models/download_task.dart';
import '../bloc/download_bloc.dart';
import '../bloc/download_event.dart';
import '../bloc/download_state.dart';
import '../widgets/vyro_tv_focus_ring.dart';
import 'library_tab/library_menus.dart';
import 'library_tab/library_models.dart';
import 'library_tab/library_recent.dart';
import 'library_tab/library_rows.dart';
import 'library_tab/library_video.dart';

/// VYRO Offline tab — downloaded audio and video plus cached streams, set as
/// an editorial list with a recent strip, quick playback and file management.
///
/// On TV it is a music-only surface: audio and cached streams, no video,
/// no search typing and no sharing.
class LibraryTab extends StatefulWidget {
  final VoidCallback onPlayAudioInPlayer;

  const LibraryTab({super.key, required this.onPlayAudioInPlayer});

  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab> {
  LibraryFilter _filter = LibraryFilter.all;
  LibrarySort _sort = LibrarySort.recent;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openEntry(
    BuildContext context,
    LibraryEntry entry,
    List<VyroAudioTrack> allAudioTracks,
  ) async {
    if (entry.path.isEmpty) return;

    if (entry.mediaType == MediaType.audio) {
      final track = VyroAudioTrack(
        path: entry.path,
        title: entry.title,
        artist: entry.subtitle,
        durationMs: entry.duration?.inMilliseconds ?? 0,
        sizeBytes: entry.sizeBytes,
        modifiedMs: entry.timestampMs,
        artworkPath: entry.artworkPath,
        thumbnailUrl: entry.thumbnailUrl,
      );
      await context.read<MusicPlayerCubit>().playTrack(
        track,
        queue: allAudioTracks.isNotEmpty ? allAudioTracks : [track],
      );
      widget.onPlayAudioInPlayer();
    } else {
      await MediaOpenerService.openFile(entry.path, mediaType: MediaType.video);
    }
  }

  /// Filter chips offered on this device. TV has no video.
  List<LibraryFilter> get _filters => VyroDevice.isTv
      ? const [LibraryFilter.all, LibraryFilter.audio, LibraryFilter.cached]
      : LibraryFilter.values;

  static String _filterLabel(LibraryFilter f) => switch (f) {
    LibraryFilter.all => 'Todo',
    LibraryFilter.audio => 'Audio',
    LibraryFilter.video => 'Video',
    LibraryFilter.cached => 'Automáticas',
  };

  int get _filterIndex {
    final i = _filters.indexOf(_filter);
    return i < 0 ? 0 : i;
  }

  VoidCallback? _addFor(BuildContext context, LibraryEntry e) {
    if (e.mediaType != MediaType.audio) return null;
    return () => VyroPlaylistPickerSheet.show(context, e.toTrack());
  }

  Future<void> _shareEntry(LibraryEntry e) async {
    if (e.path.isEmpty) return;
    await SharePlus.instance.share(
      ShareParams(files: [XFile(e.path)], title: e.title),
    );
  }

  VoidCallback? _deleteFor(BuildContext context, LibraryEntry e) {
    // TV never deletes files: it only plays what is already on the device.
    if (VyroDevice.isTv) return null;
    final task = e.task;
    if (task == null) return null;
    return () {
      context.read<DownloadBloc>().add(
        RemoveTaskEvent(task.id, deletePhysicalFile: true),
      );
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return BlocBuilder<DownloadBloc, DownloadState>(
      builder: (context, downloadState) {
        return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
          buildWhen: (prev, curr) =>
              prev.libraryTracks != curr.libraryTracks ||
              prev.cacheSizeBytes != curr.cacheSizeBytes ||
              prev.cacheLimitMb != curr.cacheLimitMb ||
              prev.cachedTrackCount != curr.cachedTrackCount ||
              prev.isScanning != curr.isScanning ||
              prev.isPlaying != curr.isPlaying ||
              prev.currentTrack?.path != curr.currentTrack?.path,
          builder: (context, playerState) {
            final cubit = context.read<MusicPlayerCubit>();
            final tv = VyroDevice.isTv;
            final filterLabels = [for (final f in _filters) _filterLabel(f)];
            // TV is a music player: no video entries anywhere in this tab.
            final allEntries = buildLibraryEntries(
              downloadState.completedTasks,
              playerState.localSavedTracks,
            ).where((e) => !tv || e.mediaType == MediaType.audio).toList();
            final cachedStreams = playerState.cachedOfflineTracks;
            final q = _query.trim().toLowerCase();
            final currentPath = playerState.currentTrack?.path;
            final isPlaying = playerState.isPlaying;
            final isCachedView = _filter == LibraryFilter.cached;

            final filteredCached = cachedStreams.where((track) {
              if (q.isEmpty) return true;
              return track.title.toLowerCase().contains(q) ||
                  track.displayArtist.toLowerCase().contains(q);
            }).toList();

            final filtered = sortLibraryEntries(
              allEntries.where((entry) {
                if (_filter == LibraryFilter.audio &&
                    entry.mediaType != MediaType.audio) {
                  return false;
                }
                if (_filter == LibraryFilter.video &&
                    entry.mediaType != MediaType.video) {
                  return false;
                }
                if (q.isNotEmpty) {
                  return entry.title.toLowerCase().contains(q) ||
                      entry.subtitle.toLowerCase().contains(q);
                }
                return true;
              }).toList(),
              _sort,
            );

            final showRecent =
                !isCachedView &&
                q.isEmpty &&
                _sort == LibrarySort.recent &&
                filtered.length >= 4;
            final recent = showRecent
                ? filtered.take(8).toList()
                : const <LibraryEntry>[];

            Future<void> playCached(VyroAudioTrack track) async {
              await cubit.playTrack(track, queue: filteredCached);
              widget.onPlayAudioInPlayer();
            }

            void refresh() => cubit.refreshLibrary(
              completedAudioTasks: downloadState.completedTasks
                  .where((t) => t.mediaType == MediaType.audio)
                  .toList(),
            );

            final refreshButton = Padding(
              padding: const EdgeInsets.only(left: 4),
              child: VyroTvFocusRing(
                radius: 28,
                child: IconButton(
                  onPressed: playerState.isScanning ? null : refresh,
                  tooltip: 'Actualizar biblioteca',
                  constraints: BoxConstraints(
                    minWidth: vyroTvMinTarget(44),
                    minHeight: vyroTvMinTarget(44),
                  ),
                  icon: playerState.isScanning
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: tokens.primary,
                          ),
                        )
                      : Icon(
                          Icons.refresh_rounded,
                          size: 22,
                          color: tokens.textSecondary,
                        ),
                ),
              ),
            );

            return LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final desktop = width >= 700 || tv;
                final wide = width >= 1000;
                final hPad = desktop ? 40.0 : 20.0;
                final bottomPad = desktop ? 32.0 : 160.0;

                void menuAt(LibraryEntry e, Offset pos) =>
                    showLibraryEntryContextMenu(
                      context,
                      pos,
                      tokens,
                      onAddToPlaylist: _addFor(context, e),
                      onShare: tv ? null : () => _shareEntry(e),
                      onDelete: _deleteFor(context, e),
                    );

                Widget emptyView() {
                  if (isCachedView) {
                    return LibraryEmptyState(
                      tokens: tokens,
                      hPad: hPad,
                      title: q.isNotEmpty
                          ? 'Nada coincide con tu búsqueda'
                          : 'Aún no hay canciones guardadas',
                      body: q.isNotEmpty
                          ? 'Prueba con otro título o artista.'
                          : 'Las canciones que escuches completas se guardan aquí para sonar sin internet.',
                      actionLabel: q.isNotEmpty
                          ? 'Limpiar búsqueda'
                          : 'Ver todo',
                      onAction: () {
                        if (q.isNotEmpty) {
                          _searchController.clear();
                          setState(() => _query = '');
                        } else {
                          setState(() => _filter = LibraryFilter.all);
                        }
                      },
                    );
                  }
                  if (q.isNotEmpty) {
                    return LibraryEmptyState(
                      tokens: tokens,
                      hPad: hPad,
                      title: 'Nada coincide con tu búsqueda',
                      body: 'Prueba con otro título o artista.',
                      actionLabel: 'Limpiar búsqueda',
                      onAction: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    );
                  }
                  return LibraryEmptyState(
                    tokens: tokens,
                    hPad: hPad,
                    title: 'Aún no tienes música guardada',
                    body: tv
                        ? 'Aquí aparece la música guardada en este dispositivo.'
                        : 'Lo que descargues aparecerá aquí, listo para reproducir sin conexión.',
                    actionLabel: 'Actualizar biblioteca',
                    onAction: playerState.isScanning ? null : refresh,
                  );
                }

                final isEmpty = isCachedView
                    ? filteredCached.isEmpty
                    : filtered.isEmpty;

                final Widget? searchField = tv
                    ? null
                    : VyroTvFocusRing(
                        radius: 18,
                        child: TextField(
                          controller: _searchController,
                          onChanged: (v) => setState(() => _query = v),
                          style: VyroTypography.bodyMedium.copyWith(
                            color: tokens.textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Buscar en tu música',
                            filled: true,
                            fillColor: tokens.surface,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 14,
                            ),
                            border: libraryNoBorder,
                            enabledBorder: libraryNoBorder,
                            focusedBorder: libraryNoBorder,
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              color: tokens.textSecondary,
                              size: 20,
                            ),
                            suffixIcon: _query.isNotEmpty
                                ? IconButton(
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _query = '');
                                    },
                                    tooltip: 'Limpiar búsqueda',
                                    icon: Icon(
                                      Icons.close_rounded,
                                      color: tokens.textSecondary,
                                      size: 18,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      );

                final sortButton = LibrarySortButton(
                  tokens: tokens,
                  value: _sort,
                  onChanged: (v) => setState(() => _sort = v),
                );

                final Widget header;
                if (width >= 940) {
                  header = Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 20, hPad, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: VyroEditorialTabs(
                            labels: filterLabels,
                            index: _filterIndex,
                            padding: EdgeInsets.zero,
                            onChanged: (i) =>
                                setState(() => _filter = _filters[i]),
                          ),
                        ),
                        if (searchField != null) ...[
                          const SizedBox(width: 16),
                          SizedBox(width: wide ? 300 : 210, child: searchField),
                        ],
                        if (!isCachedView) ...[
                          const SizedBox(width: 8),
                          sortButton,
                        ],
                        refreshButton,
                      ],
                    ),
                  );
                } else {
                  header = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      VyroEditorialTabs(
                        labels: filterLabels,
                        index: _filterIndex,
                        padding: EdgeInsets.fromLTRB(hPad, 4, hPad - 8, 4),
                        onChanged: (i) => setState(() => _filter = _filters[i]),
                        trailing: refreshButton,
                      ),
                      if (searchField != null)
                        Padding(
                          padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 6),
                          child: Row(
                            children: [
                              Expanded(child: searchField),
                              if (!isCachedView) ...[
                                const SizedBox(width: 8),
                                sortButton,
                              ],
                            ],
                          ),
                        ),
                    ],
                  );
                }

                Widget audioRow(
                  LibraryEntry entry, {
                  required bool table,
                  bool autofocus = false,
                }) {
                  return RepaintBoundary(
                    child: LibraryAudioRow(
                      autofocus: autofocus,
                      entry: entry,
                      tokens: tokens,
                      current: entry.path == currentPath,
                      playing: isPlaying,
                      table: table,
                      onTap: () => _openEntry(
                        context,
                        entry,
                        playerState.localSavedTracks,
                      ),
                      onAddToPlaylist: _addFor(context, entry),
                      onShare: () => _shareEntry(entry),
                      onDelete: _deleteFor(context, entry),
                      onContext: desktop ? (pos) => menuAt(entry, pos) : null,
                    ),
                  );
                }

                final audioEntries = desktop
                    ? filtered
                          .where((e) => e.mediaType == MediaType.audio)
                          .toList()
                    : const <LibraryEntry>[];
                final videoEntries = desktop
                    ? filtered
                          .where((e) => e.mediaType == MediaType.video)
                          .toList()
                    : const <LibraryEntry>[];
                final splitHeaders =
                    audioEntries.isNotEmpty && videoEntries.isNotEmpty;

                Widget groupHeader(String label) => SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 18, hPad, 8),
                    child: Text(
                      label,
                      style: VyroTypography.label.copyWith(
                        color: tokens.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ),
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    header,
                    Expanded(
                      child: isEmpty
                          ? emptyView()
                          : CustomScrollView(
                              physics: desktop
                                  ? const ClampingScrollPhysics()
                                  : const BouncingScrollPhysics(),
                              slivers: [
                                if (isCachedView)
                                  SliverToBoxAdapter(
                                    child: Padding(
                                      padding: EdgeInsets.fromLTRB(
                                        hPad,
                                        8,
                                        hPad,
                                        4,
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.offline_pin_rounded,
                                            size: 16,
                                            color: tokens.primary,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              '${playerState.cachedTrackCount} canciones, ${Formatters.formatBytes(playerState.cacheSizeBytes)} de ${playerState.cacheLimitMb} MB',
                                              style: VyroTypography.bodySmall
                                                  .copyWith(
                                                    color: tokens.textSecondary,
                                                  ),
                                            ),
                                          ),
                                          // TV clears the cache from Ajustes only.
                                          if (!tv &&
                                              playerState.cacheSizeBytes > 0)
                                            VyroTvFocusRing(
                                              radius: 28,
                                              child: TextButton(
                                                onPressed: () =>
                                                    cubit.clearMusicCache(),
                                                style: TextButton.styleFrom(
                                                  minimumSize: Size(
                                                    44,
                                                    vyroTvMinTarget(44),
                                                  ),
                                                ),
                                                child: Text(
                                                  'Vaciar',
                                                  style: VyroTypography.label
                                                      .copyWith(
                                                        color: tokens.error,
                                                        fontSize: 13,
                                                      ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (showRecent)
                                  SliverToBoxAdapter(
                                    child: LibraryRecentStrip(
                                      autofocusFirst: tv,
                                      entries: recent,
                                      tokens: tokens,
                                      hPad: hPad,
                                      desktop: desktop,
                                      onTap: (e) => _openEntry(
                                        context,
                                        e,
                                        playerState.localSavedTracks,
                                      ),
                                      onContext: desktop ? menuAt : null,
                                    ),
                                  ),
                                if (isCachedView)
                                  SliverPadding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: hPad - 12,
                                    ),
                                    sliver: SliverList.builder(
                                      itemCount: filteredCached.length,
                                      itemBuilder: (context, index) {
                                        final track = filteredCached[index];
                                        void add() =>
                                            VyroPlaylistPickerSheet.show(
                                              context,
                                              track,
                                            );
                                        return RepaintBoundary(
                                          child: LibraryCachedStreamTile(
                                            autofocus: tv && index == 0,
                                            track: track,
                                            tokens: tokens,
                                            current: track.path == currentPath,
                                            playing: isPlaying,
                                            onTap: () => playCached(track),
                                            onAddToPlaylist: add,
                                            onContext: desktop
                                                ? (pos) =>
                                                      showLibraryEntryContextMenu(
                                                        context,
                                                        pos,
                                                        tokens,
                                                        onAddToPlaylist: add,
                                                      )
                                                : null,
                                          ),
                                        );
                                      },
                                    ),
                                  )
                                else ...[
                                  if (showRecent)
                                    SliverToBoxAdapter(
                                      child: Padding(
                                        padding: EdgeInsets.fromLTRB(
                                          hPad,
                                          22,
                                          hPad,
                                          6,
                                        ),
                                        child: Text(
                                          'Tu biblioteca',
                                          style: VyroTypography.headingSmall
                                              .copyWith(
                                                color: tokens.textPrimary,
                                                fontWeight: FontWeight.w800,
                                              ),
                                        ),
                                      ),
                                    ),
                                  if (!desktop)
                                    SliverPadding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: hPad - 12,
                                      ),
                                      sliver: SliverList.builder(
                                        itemCount: filtered.length,
                                        itemBuilder: (context, index) {
                                          final entry = filtered[index];
                                          final isAudio =
                                              entry.mediaType ==
                                              MediaType.audio;
                                          return RepaintBoundary(
                                            child: isAudio
                                                ? audioRow(entry, table: false)
                                                : LibraryVideoRow(
                                                    entry: entry,
                                                    tokens: tokens,
                                                    onTap: () => _openEntry(
                                                      context,
                                                      entry,
                                                      playerState
                                                          .localSavedTracks,
                                                    ),
                                                    onShare: () =>
                                                        _shareEntry(entry),
                                                    onDelete: _deleteFor(
                                                      context,
                                                      entry,
                                                    ),
                                                  ),
                                          );
                                        },
                                      ),
                                    )
                                  else ...[
                                    if (audioEntries.isNotEmpty) ...[
                                      if (splitHeaders) groupHeader('Audio'),
                                      if (wide)
                                        SliverToBoxAdapter(
                                          child: LibraryTableHeader(
                                            tokens: tokens,
                                            hPad: hPad,
                                          ),
                                        ),
                                      SliverPadding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: hPad - 12,
                                        ),
                                        sliver: SliverList.builder(
                                          itemCount: audioEntries.length,
                                          itemBuilder: (context, index) =>
                                              audioRow(
                                                audioEntries[index],
                                                table: wide,
                                                autofocus:
                                                    tv &&
                                                    !showRecent &&
                                                    index == 0,
                                              ),
                                        ),
                                      ),
                                    ],
                                    if (videoEntries.isNotEmpty) ...[
                                      if (splitHeaders) groupHeader('Video'),
                                      SliverPadding(
                                        padding: EdgeInsets.fromLTRB(
                                          hPad,
                                          splitHeaders ? 0 : 8,
                                          hPad,
                                          0,
                                        ),
                                        sliver: SliverGrid.builder(
                                          gridDelegate:
                                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                                maxCrossAxisExtent: 300,
                                                mainAxisSpacing: 16,
                                                crossAxisSpacing: 20,
                                                childAspectRatio: 1.3,
                                              ),
                                          itemCount: videoEntries.length,
                                          itemBuilder: (context, index) {
                                            final entry = videoEntries[index];
                                            return RepaintBoundary(
                                              child: LibraryVideoTile(
                                                autofocus:
                                                    tv &&
                                                    !showRecent &&
                                                    audioEntries.isEmpty &&
                                                    index == 0,
                                                entry: entry,
                                                tokens: tokens,
                                                onTap: () => _openEntry(
                                                  context,
                                                  entry,
                                                  playerState.localSavedTracks,
                                                ),
                                                onShare: () =>
                                                    _shareEntry(entry),
                                                onDelete: _deleteFor(
                                                  context,
                                                  entry,
                                                ),
                                                onContext: (pos) =>
                                                    menuAt(entry, pos),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ],
                                ],
                                SliverToBoxAdapter(
                                  child: SizedBox(height: bottomPad),
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}
