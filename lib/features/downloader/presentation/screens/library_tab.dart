import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/media_opener_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/vyro_art.dart';
import '../../../../shared/widgets/vyro_editorial_tabs.dart';
import '../../../../shared/widgets/vyro_focusable.dart';
import '../../../../shared/widgets/vyro_pulse.dart';
import '../../../music_player/data/models/vyro_audio_track.dart';
import '../../../music_player/presentation/bloc/music_player_cubit.dart';
import '../../../music_player/presentation/bloc/music_player_state.dart';
import '../../../music_player/presentation/widgets/vyro_playlist_picker_sheet.dart';
import '../../data/models/download_task.dart';
import '../bloc/download_bloc.dart';
import '../bloc/download_event.dart';
import '../bloc/download_state.dart';
import '../widgets/vyro_tv_focus_ring.dart';

enum _LibraryFilter {
  all,
  audio,
  video,
  cached,
}

enum _LibrarySort { recent, name, size }

class _LibraryEntry {
  final String id;
  final String title;
  final String subtitle;
  final MediaType mediaType;
  final String fileExtension;
  final String path;
  final int sizeBytes;
  final Duration? duration;
  final String? thumbnailUrl;
  final String? artworkPath;
  final int timestampMs;
  final DownloadTask? task;

  const _LibraryEntry({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.mediaType,
    required this.fileExtension,
    required this.path,
    required this.sizeBytes,
    this.duration,
    this.thumbnailUrl,
    this.artworkPath,
    required this.timestampMs,
    this.task,
  });
}

/// VYRO Offline tab — downloaded audio and video plus cached streams, set as
/// an editorial list with a recent strip, quick playback and file management.
class LibraryTab extends StatefulWidget {
  final VoidCallback onPlayAudioInPlayer;

  const LibraryTab({
    super.key,
    required this.onPlayAudioInPlayer,
  });

  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab> {
  _LibraryFilter _filter = _LibraryFilter.all;
  _LibrarySort _sort = _LibrarySort.recent;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_LibraryEntry> _buildEntries(
    List<DownloadTask> completedTasks,
    List<VyroAudioTrack> scannedTracks,
  ) {
    final byPath = <String, _LibraryEntry>{};
    final seenFileSignatures = <String>{};

    for (final task in completedTasks) {
      final path = task.savedPath ?? '';
      if (path.startsWith('ytm://')) continue;
      final size = task.totalBytes > 0 ? task.totalBytes : task.downloadedBytes;
      if (size <= 0) continue;

      final key = path.isNotEmpty ? path : task.id;
      if (path.isNotEmpty) {
        final base = path.split(RegExp(r'[\\/]')).last.toLowerCase();
        seenFileSignatures.add('${base}_$size');
      }
      byPath[key] = _LibraryEntry(
        id: task.id,
        title: task.title,
        subtitle: (task.author != null && task.author!.isNotEmpty)
            ? task.author!
            : 'VYRO',
        mediaType: task.mediaType,
        fileExtension: task.fileExtension,
        path: path,
        sizeBytes: size,
        thumbnailUrl: task.thumbnailUrl,
        timestampMs: (task.completedAt ?? task.createdAt).millisecondsSinceEpoch,
        task: task,
      );
    }

    for (final track in scannedTracks) {
      if (track.isStreamTrack || track.path.startsWith('ytm://')) continue;
      if (track.sizeBytes <= 0) continue;

      final existing = byPath[track.path];
      if (existing != null) {
        byPath[track.path] = _LibraryEntry(
          id: existing.id,
          title: existing.title,
          subtitle: existing.subtitle,
          mediaType: existing.mediaType,
          fileExtension: existing.fileExtension,
          path: track.path,
          sizeBytes: existing.sizeBytes > 0 ? existing.sizeBytes : track.sizeBytes,
          duration: existing.duration ??
              (track.durationMs > 0 ? track.duration : null),
          thumbnailUrl: existing.thumbnailUrl ?? track.thumbnailUrl,
          artworkPath: track.artworkPath,
          timestampMs: existing.timestampMs,
          task: existing.task,
        );
      } else {
        final base = track.path.split(RegExp(r'[\\/]')).last.toLowerCase();
        final sig = '${base}_${track.sizeBytes}';
        if (!seenFileSignatures.add(sig)) {
          continue;
        }
        final ext = track.path.contains('.')
            ? track.path.split('.').last.toLowerCase()
            : 'm4a';
        byPath[track.path] = _LibraryEntry(
          id: track.path,
          title: track.title,
          subtitle: track.displayArtist,
          mediaType: MediaType.audio,
          fileExtension: ext,
          path: track.path,
          sizeBytes: track.sizeBytes,
          duration: track.durationMs > 0 ? track.duration : null,
          thumbnailUrl: track.thumbnailUrl,
          artworkPath: track.artworkPath,
          timestampMs: track.modifiedMs,
        );
      }
    }

    final list = byPath.values.toList()
      ..sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
    return list;
  }

  Future<void> _openEntry(
    BuildContext context,
    _LibraryEntry entry,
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
      await MediaOpenerService.openFile(
        entry.path,
        mediaType: MediaType.video,
      );
    }
  }

  static const _filterLabels = ['Todo', 'Audio', 'Video', 'Caché'];

  int get _filterIndex => _filter.index;

  List<_LibraryEntry> _sorted(List<_LibraryEntry> list) {
    final out = List<_LibraryEntry>.from(list);
    switch (_sort) {
      case _LibrarySort.recent:
        out.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
      case _LibrarySort.name:
        out.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case _LibrarySort.size:
        out.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
    }
    return out;
  }

  VyroAudioTrack _trackOf(_LibraryEntry entry) => VyroAudioTrack(
        path: entry.path,
        title: entry.title,
        artist: entry.subtitle,
        durationMs: entry.duration?.inMilliseconds ?? 0,
        sizeBytes: entry.sizeBytes,
        modifiedMs: entry.timestampMs,
        artworkPath: entry.artworkPath,
        thumbnailUrl: entry.thumbnailUrl,
      );

  VoidCallback? _addFor(BuildContext context, _LibraryEntry e) {
    if (e.mediaType != MediaType.audio) return null;
    return () => VyroPlaylistPickerSheet.show(context, _trackOf(e));
  }

  Future<void> _shareEntry(_LibraryEntry e) async {
    if (e.path.isEmpty) return;
    await SharePlus.instance.share(
      ShareParams(files: [XFile(e.path)], title: e.title),
    );
  }

  VoidCallback? _deleteFor(BuildContext context, _LibraryEntry e) {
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
            final allEntries = _buildEntries(
              downloadState.completedTasks,
              playerState.localSavedTracks,
            );
            final cachedStreams = playerState.cachedOfflineTracks;
            final q = _query.trim().toLowerCase();
            final currentPath = playerState.currentTrack?.path;
            final isPlaying = playerState.isPlaying;
            final isCachedView = _filter == _LibraryFilter.cached;

            final filteredCached = cachedStreams.where((track) {
              if (q.isEmpty) return true;
              return track.title.toLowerCase().contains(q) ||
                  track.displayArtist.toLowerCase().contains(q);
            }).toList();

            final filtered = _sorted(
              allEntries.where((entry) {
                if (_filter == _LibraryFilter.audio &&
                    entry.mediaType != MediaType.audio) {
                  return false;
                }
                if (_filter == _LibraryFilter.video &&
                    entry.mediaType != MediaType.video) {
                  return false;
                }
                if (q.isNotEmpty) {
                  return entry.title.toLowerCase().contains(q) ||
                      entry.subtitle.toLowerCase().contains(q);
                }
                return true;
              }).toList(),
            );

            final showRecent = !isCachedView &&
                q.isEmpty &&
                _sort == _LibrarySort.recent &&
                filtered.length >= 4;
            final recent = showRecent
                ? filtered.take(8).toList()
                : const <_LibraryEntry>[];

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
                final tv = VyroDevice.isTv;
                final desktop = width >= 700 || tv;
                final wide = width >= 1000;
                final hPad = desktop ? 40.0 : 20.0;
                final bottomPad = desktop ? 32.0 : 160.0;

                void menuAt(_LibraryEntry e, Offset pos) =>
                    _showEntryContextMenu(
                      context,
                      pos,
                      tokens,
                      onAddToPlaylist: _addFor(context, e),
                      onShare: () => _shareEntry(e),
                      onDelete: _deleteFor(context, e),
                    );

                Widget emptyView() {
                  if (isCachedView) {
                    return _EmptyState(
                      tokens: tokens,
                      hPad: hPad,
                      title: q.isNotEmpty
                          ? 'Nada coincide con tu búsqueda'
                          : 'Aún no hay canciones en caché',
                      body: q.isNotEmpty
                          ? 'Prueba con otro título o artista.'
                          : 'Las canciones que escuches completas se guardan aquí para sonar sin internet.',
                      actionLabel: q.isNotEmpty ? 'Limpiar búsqueda' : 'Ver todo',
                      onAction: () {
                        if (q.isNotEmpty) {
                          _searchController.clear();
                          setState(() => _query = '');
                        } else {
                          setState(() => _filter = _LibraryFilter.all);
                        }
                      },
                    );
                  }
                  if (q.isNotEmpty) {
                    return _EmptyState(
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
                  return _EmptyState(
                    tokens: tokens,
                    hPad: hPad,
                    title: 'Aún no tienes nada offline',
                    body:
                        'Lo que descargues aparecerá aquí, listo para reproducir sin conexión.',
                    actionLabel: 'Actualizar biblioteca',
                    onAction: playerState.isScanning ? null : refresh,
                  );
                }

                final isEmpty =
                    isCachedView ? filteredCached.isEmpty : filtered.isEmpty;

                final searchField = VyroTvFocusRing(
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
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: _noBorder,
                    enabledBorder: _noBorder,
                    focusedBorder: _noBorder,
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

                final sortButton = _SortButton(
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
                            labels: _filterLabels,
                            index: _filterIndex,
                            padding: EdgeInsets.zero,
                            onChanged: (i) => setState(
                              () => _filter = _LibraryFilter.values[i],
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        SizedBox(
                          width: wide ? 300 : 210,
                          child: searchField,
                        ),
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
                        labels: _filterLabels,
                        index: _filterIndex,
                        padding: EdgeInsets.fromLTRB(hPad, 4, hPad - 8, 4),
                        onChanged: (i) => setState(
                          () => _filter = _LibraryFilter.values[i],
                        ),
                        trailing: refreshButton,
                      ),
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
                  _LibraryEntry entry, {
                  required bool table,
                  bool autofocus = false,
                }) {
                  return RepaintBoundary(
                    child: _AudioRow(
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
                    : const <_LibraryEntry>[];
                final videoEntries = desktop
                    ? filtered
                        .where((e) => e.mediaType == MediaType.video)
                        .toList()
                    : const <_LibraryEntry>[];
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
                                          hPad, 8, hPad, 4),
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
                                          if (playerState.cacheSizeBytes > 0)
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
                                    child: _RecentStrip(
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
                                        horizontal: hPad - 12),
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
                                          child: _CachedStreamTile(
                                            autofocus: tv && index == 0,
                                            track: track,
                                            tokens: tokens,
                                            current: track.path == currentPath,
                                            playing: isPlaying,
                                            onTap: () => playCached(track),
                                            onAddToPlaylist: add,
                                            onContext: desktop
                                                ? (pos) =>
                                                    _showEntryContextMenu(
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
                                            hPad, 22, hPad, 6),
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
                                          horizontal: hPad - 12),
                                      sliver: SliverList.builder(
                                        itemCount: filtered.length,
                                        itemBuilder: (context, index) {
                                          final entry = filtered[index];
                                          final isAudio = entry.mediaType ==
                                              MediaType.audio;
                                          return RepaintBoundary(
                                            child: isAudio
                                                ? audioRow(entry, table: false)
                                                : _VideoRow(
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
                                                        context, entry),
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
                                          child: _TableHeader(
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
                                                tv && !showRecent && index == 0,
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
                                              child: _VideoTile(
                                                autofocus: tv &&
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
                                                    context, entry),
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

const _noBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(18)),
  borderSide: BorderSide.none,
);

const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

String _formatDate(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

List<PopupMenuEntry<String>> _menuItems(
  VyroThemeTokens tokens, {
  required bool playlist,
  required bool share,
  required bool delete,
}) {
  PopupMenuItem<String> item(
    String value,
    IconData icon,
    String label, {
    Color? color,
  }) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color ?? tokens.textSecondary),
          const SizedBox(width: 12),
          Text(
            label,
            style: VyroTypography.label.copyWith(
              color: color ?? tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  return [
    if (playlist)
      item('playlist', Icons.playlist_add_rounded, 'Añadir a playlist'),
    if (share) item('share', Icons.ios_share_rounded, 'Compartir'),
    if (delete)
      item(
        'delete',
        Icons.delete_outline_rounded,
        'Eliminar',
        color: tokens.error,
      ),
  ];
}

/// Right-click menu: same actions as the "Más acciones" button.
Future<void> _showEntryContextMenu(
  BuildContext context,
  Offset globalPosition,
  VyroThemeTokens tokens, {
  VoidCallback? onAddToPlaylist,
  VoidCallback? onShare,
  VoidCallback? onDelete,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final choice = await showMenu<String>(
    context: context,
    color: tokens.elevated,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    position: RelativeRect.fromRect(
      globalPosition & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: _menuItems(
      tokens,
      playlist: onAddToPlaylist != null,
      share: onShare != null,
      delete: onDelete != null,
    ),
  );
  switch (choice) {
    case 'playlist':
      onAddToPlaylist?.call();
    case 'share':
      onShare?.call();
    case 'delete':
      onDelete?.call();
  }
}

class _EmptyState extends StatelessWidget {
  final VyroThemeTokens tokens;
  final double hPad;
  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback? onAction;

  const _EmptyState({
    required this.tokens,
    this.hPad = 24,
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(hPad == 20 ? 24 : hPad, 48, 24, 160),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: VyroTypography.headingMedium.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                body,
                style: VyroTypography.bodyMedium.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            VyroTvFocusRing(
              radius: 28,
              child: TextButton(
                autofocus: VyroDevice.isTv,
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: tokens.primary,
                  minimumSize: Size(44, vyroTvMinTarget(44)),
                  padding: VyroDevice.isTv
                      ? const EdgeInsets.symmetric(horizontal: 16)
                      : EdgeInsets.zero,
                ),
                child: Text(
                  actionLabel,
                  style: VyroTypography.label.copyWith(color: tokens.primary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SortButton extends StatelessWidget {
  final VyroThemeTokens tokens;
  final _LibrarySort value;
  final ValueChanged<_LibrarySort> onChanged;

  const _SortButton({
    required this.tokens,
    required this.value,
    required this.onChanged,
  });

  static String _label(_LibrarySort s) => switch (s) {
        _LibrarySort.recent => 'Recientes',
        _LibrarySort.name => 'Nombre',
        _LibrarySort.size => 'Tamaño',
      };

  @override
  Widget build(BuildContext context) {
    final size = vyroTvMinTarget(48);
    return VyroTvFocusRing(
      radius: 18,
      child: PopupMenuButton<_LibrarySort>(
      tooltip: 'Ordenar: ${_label(value)}',
      initialValue: value,
      onSelected: onChanged,
      color: tokens.elevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      itemBuilder: (_) => [
        for (final s in _LibrarySort.values)
          PopupMenuItem(
            value: s,
            child: Text(
              _label(s),
              style: VyroTypography.label.copyWith(
                color: s == value ? tokens.primary : tokens.textPrimary,
              ),
            ),
          ),
      ],
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(
            Icons.swap_vert_rounded,
            size: 22,
            color: tokens.textSecondary,
          ),
        ),
      ),
      ),
    );
  }
}

class _RecentStrip extends StatefulWidget {
  final List<_LibraryEntry> entries;
  final VyroThemeTokens tokens;
  final double hPad;
  final bool desktop;
  final ValueChanged<_LibraryEntry> onTap;
  final void Function(_LibraryEntry entry, Offset globalPosition)? onContext;
  final bool autofocusFirst;

  const _RecentStrip({
    this.autofocusFirst = false,
    required this.entries,
    required this.tokens,
    required this.hPad,
    required this.onTap,
    this.desktop = false,
    this.onContext,
  });

  @override
  State<_RecentStrip> createState() => _RecentStripState();
}

class _RecentStripState extends State<_RecentStrip> {
  final ScrollController _controller = ScrollController();
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_hover && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final target = (_controller.offset + delta).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: widget.tokens.reduceAnimations
          ? Duration.zero
          : VyroMotion.base,
      curve: VyroMotion.settle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final desktop = widget.desktop;
    final bigSide = desktop ? 196.0 : 172.0;
    final smallSide = desktop ? 156.0 : 132.0;
    final canScroll = _controller.hasClients &&
        _controller.position.hasContentDimensions &&
        _controller.position.maxScrollExtent > 0;
    final showLeft = _hover && canScroll && _controller.offset > 4;
    final showRight = _hover &&
        canScroll &&
        _controller.offset < _controller.position.maxScrollExtent - 4;
    final arrowTop = (smallSide - 44) / 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(widget.hPad, 14, widget.hPad, 10),
          child: Text(
            'Recientes',
            style: VyroTypography.headingSmall.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        MouseRegion(
          onEnter: desktop ? (_) => setState(() => _hover = true) : null,
          onExit: desktop ? (_) => setState(() => _hover = false) : null,
          child: SizedBox(
            height: bigSide + 46,
            child: Stack(
              children: [
                ListView.separated(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: widget.hPad),
                  itemCount: widget.entries.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (context, i) {
                    final e = widget.entries[i];
                    return _RecentCard(
                      autofocus: widget.autofocusFirst && i == 0,
                      entry: e,
                      tokens: tokens,
                      side: i == 0 ? bigSide : smallSide,
                      big: i == 0,
                      onTap: () => widget.onTap(e),
                      onContext: widget.onContext == null
                          ? null
                          : (pos) => widget.onContext!(e, pos),
                    );
                  },
                ),
                if (showLeft)
                  Positioned(
                    left: 8,
                    top: arrowTop,
                    child: _CarouselArrow(
                      tokens: tokens,
                      icon: Icons.chevron_left_rounded,
                      tooltip: 'Anterior',
                      onTap: () => _scrollBy(-420),
                    ),
                  ),
                if (showRight)
                  Positioned(
                    right: 8,
                    top: arrowTop,
                    child: _CarouselArrow(
                      tokens: tokens,
                      icon: Icons.chevron_right_rounded,
                      tooltip: 'Siguiente',
                      onTap: () => _scrollBy(420),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CarouselArrow extends StatelessWidget {
  final VyroThemeTokens tokens;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CarouselArrow({
    required this.tokens,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: tokens.elevated,
        shape: const CircleBorder(),
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          mouseCursor: SystemMouseCursors.click,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 26, color: tokens.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _RecentCard extends StatefulWidget {
  final _LibraryEntry entry;
  final VyroThemeTokens tokens;
  final double side;
  final bool big;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onContext;
  final bool autofocus;

  const _RecentCard({
    this.autofocus = false,
    required this.entry,
    required this.tokens,
    required this.side,
    required this.big,
    required this.onTap,
    this.onContext,
  });

  @override
  State<_RecentCard> createState() => _RecentCardState();
}

class _RecentCardState extends State<_RecentCard> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final tokens = widget.tokens;
    final side = widget.side;
    final big = widget.big;
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    final isVideo = e.mediaType == MediaType.video;
    final active = _hover || _focused;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: widget.onContext == null
            ? null
            : (d) => widget.onContext!(d.globalPosition),
        child: Builder(
          builder: (ctx) => VyroFocusable(
          autofocus: widget.autofocus,
          borderRadius: 22,
          focusScale: 1.0,
          onTap: widget.onTap,
          onLongPress: widget.onContext == null
              ? null
              : () => widget.onContext!(_centerOf(ctx)),
          onFocusChange: (f) {
            if (mounted) setState(() => _focused = f);
          },
          child: Semantics(
          button: true,
          label: 'Reproducir ${e.title}',
          child: SizedBox(
            width: side,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    AnimatedScale(
                      scale: active ? 1.03 : 1,
                      duration: dur,
                      curve: VyroMotion.settle,
                      child: VyroArt(
                        artworkPath: e.artworkPath,
                        thumbnailUrl: e.thumbnailUrl,
                        size: side,
                        radius: 22,
                        fallbackIcon: isVideo
                            ? Icons.videocam_outlined
                            : Icons.graphic_eq_rounded,
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: AnimatedOpacity(
                        duration: dur,
                        opacity: (isVideo || active) ? 1 : 0,
                        child: Container(
                          width: active ? 36 : 28,
                          height: active ? 36 : 28,
                          decoration: BoxDecoration(
                            color: active
                                ? tokens.primary
                                : Colors.black.withValues(alpha: 0.55),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            size: active ? 24 : 18,
                            color: active ? tokens.onPrimary : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  e.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                    fontSize: big ? 14 : 13,
                  ),
                ),
                Text(
                  e.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
        ),
      ),
    );
  }
}

/// Global center of the widget behind [context], used to anchor menus opened
/// from the keyboard / remote instead of a pointer position.
Offset _centerOf(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return Offset.zero;
  return box.localToGlobal(box.size.center(Offset.zero));
}

class _EntryMenu extends StatelessWidget {
  final VyroThemeTokens tokens;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback onShare;
  final VoidCallback? onDelete;

  const _EntryMenu({
    required this.tokens,
    required this.onAddToPlaylist,
    required this.onShare,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return VyroTvFocusRing(
      radius: 28,
      child: PopupMenuButton<String>(
      tooltip: 'Más acciones',
      padding: EdgeInsets.all(VyroDevice.isTv ? 17 : 10),
      color: tokens.elevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      icon: Icon(
        Icons.more_vert_rounded,
        size: 22,
        color: tokens.textSecondary,
      ),
      onSelected: (v) {
        switch (v) {
          case 'playlist':
            onAddToPlaylist?.call();
          case 'share':
            onShare();
          case 'delete':
            onDelete?.call();
        }
      },
      itemBuilder: (_) => _menuItems(
        tokens,
        playlist: onAddToPlaylist != null,
        share: true,
        delete: onDelete != null,
      ),
      ),
    );
  }
}

/// Quiet column captions above the audio table (desktop, >= 1000px).
class _TableHeader extends StatelessWidget {
  final VyroThemeTokens tokens;
  final double hPad;

  const _TableHeader({required this.tokens, required this.hPad});

  @override
  Widget build(BuildContext context) {
    final style = VyroTypography.bodySmall.copyWith(
      color: tokens.textSecondary.withValues(alpha: 0.7),
      fontSize: 12,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 4),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Expanded(flex: 5, child: Text('Título', style: style)),
          Expanded(flex: 3, child: Text('Artista', style: style)),
          SizedBox(
            width: 90,
            child: Text('Tamaño', textAlign: TextAlign.right, style: style),
          ),
          SizedBox(
            width: 130,
            child: Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Text('Fecha', style: style),
            ),
          ),
          const SizedBox(width: 44),
        ],
      ),
    );
  }
}

class _AudioRow extends StatefulWidget {
  final _LibraryEntry entry;
  final VyroThemeTokens tokens;
  final bool current;
  final bool playing;
  final bool table;
  final VoidCallback onTap;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback onShare;
  final VoidCallback? onDelete;
  final ValueChanged<Offset>? onContext;
  final bool autofocus;

  const _AudioRow({
    this.autofocus = false,
    required this.entry,
    required this.tokens,
    required this.current,
    required this.playing,
    required this.onTap,
    required this.onAddToPlaylist,
    required this.onShare,
    required this.onDelete,
    this.table = false,
    this.onContext,
  });

  @override
  State<_AudioRow> createState() => _AudioRowState();
}

class _AudioRowState extends State<_AudioRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final tokens = widget.tokens;
    final current = widget.current;
    final table = widget.table;

    final menu = _EntryMenu(
      tokens: tokens,
      onAddToPlaylist: widget.onAddToPlaylist,
      onShare: widget.onShare,
      onDelete: widget.onDelete,
    );

    final Widget content;
    if (table) {
      content = Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Row(
                children: [
                  VyroArt(
                    artworkPath: entry.artworkPath,
                    thumbnailUrl: entry.thumbnailUrl,
                    size: 44,
                    radius: 12,
                  ),
                  const SizedBox(width: 14),
                  if (current) ...[
                    VyroPulseGlyph(
                      active: widget.playing,
                      size: 14,
                      color: tokens.primary,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyroTypography.label.copyWith(
                        color: current ? tokens.primary : tokens.textPrimary,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                entry.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
            SizedBox(
              width: 90,
              child: Text(
                Formatters.formatBytes(entry.sizeBytes),
                textAlign: TextAlign.right,
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            SizedBox(
              width: 130,
              child: Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Text(
                  _formatDate(entry.timestampMs),
                  maxLines: 1,
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            menu,
          ],
        ),
      );
    } else {
      content = Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
        child: Row(
          children: [
            VyroArt(
              artworkPath: entry.artworkPath,
              thumbnailUrl: entry.thumbnailUrl,
              size: 56,
              radius: 16,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      color: current ? tokens.primary : tokens.textPrimary,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (current) ...[
                        VyroPulseGlyph(
                          active: widget.playing,
                          size: 14,
                          color: tokens.primary,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          entry.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Text(
              Formatters.formatBytes(entry.sizeBytes),
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary.withValues(alpha: 0.75),
                fontSize: 11,
              ),
            ),
            menu,
          ],
        ),
      );
    }

    final radius = BorderRadius.circular(table ? 14 : 20);
    final inkWell = InkWell(
      autofocus: widget.autofocus,
      // In the table a single click only focuses; double-click or Enter plays.
      // On TV there is no double-click, so Select always plays.
      onTap: (table && !VyroDevice.isTv) ? () {} : widget.onTap,
      onDoubleTap: table ? widget.onTap : null,
      borderRadius: radius,
      mouseCursor: SystemMouseCursors.click,
      hoverColor: Colors.transparent,
      focusColor: tokens.primary.withValues(alpha: 0.10),
      child: content,
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapDown: widget.onContext == null
            ? null
            : (d) => widget.onContext!(d.globalPosition),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter): widget.onTap,
            const SingleActivator(LogicalKeyboardKey.numpadEnter):
                widget.onTap,
          },
          child: Material(
            color: _hover
                ? tokens.surface
                : (current && table
                    ? tokens.primary.withValues(alpha: 0.06)
                    : Colors.transparent),
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: VyroTvFocusRing(
              radius: table ? 14 : 20,
              child: inkWell,
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoRow extends StatelessWidget {
  final _LibraryEntry entry;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback onShare;
  final VoidCallback? onDelete;

  const _VideoRow({
    required this.entry,
    required this.tokens,
    required this.onTap,
    required this.onShare,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    VyroArt(
                      artworkPath: entry.artworkPath,
                      thumbnailUrl: entry.thumbnailUrl,
                      radius: 20,
                      fallbackIcon: Icons.videocam_outlined,
                    ),
                    Positioned(
                      left: 12,
                      bottom: 12,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          size: 24,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.label.copyWith(
                            color: tokens.textPrimary,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          entry.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Text(
                  Formatters.formatBytes(entry.sizeBytes),
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary.withValues(alpha: 0.75),
                    fontSize: 11,
                  ),
                ),
                _EntryMenu(
                  tokens: tokens,
                  onAddToPlaylist: null,
                  onShare: onShare,
                  onDelete: onDelete,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Desktop video poster: 16:9 art, hover scales it and reveals a play badge.
class _VideoTile extends StatefulWidget {
  final _LibraryEntry entry;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback onShare;
  final VoidCallback? onDelete;
  final ValueChanged<Offset> onContext;
  final bool autofocus;

  const _VideoTile({
    this.autofocus = false,
    required this.entry,
    required this.tokens,
    required this.onTap,
    required this.onShare,
    required this.onDelete,
    required this.onContext,
  });

  @override
  State<_VideoTile> createState() => _VideoTileState();
}

class _VideoTileState extends State<_VideoTile> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final tokens = widget.tokens;
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (d) => widget.onContext(d.globalPosition),
        child: Builder(
          builder: (ctx) => VyroFocusable(
          autofocus: widget.autofocus,
          borderRadius: 20,
          focusScale: 1.0,
          onTap: widget.onTap,
          onLongPress: () => widget.onContext(_centerOf(ctx)),
          onFocusChange: (f) {
            if (mounted) setState(() => _focused = f);
          },
          child: Semantics(
          button: true,
          label: 'Reproducir ${entry.title}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedScale(
                        scale: (_hover || _focused) ? 1.03 : 1,
                        duration: dur,
                        curve: VyroMotion.settle,
                        child: VyroArt(
                          artworkPath: entry.artworkPath,
                          thumbnailUrl: entry.thumbnailUrl,
                          radius: 0,
                          fallbackIcon: Icons.videocam_outlined,
                        ),
                      ),
                      Center(
                        child: AnimatedOpacity(
                          duration: dur,
                          opacity: (_hover || _focused) ? 1 : 0,
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: tokens.primary,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Icon(
                              Icons.play_arrow_rounded,
                              size: 32,
                              color: tokens.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VyroTypography.label.copyWith(
                              color: tokens.textPrimary,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            Formatters.formatBytes(entry.sizeBytes),
                            maxLines: 1,
                            style: VyroTypography.bodySmall.copyWith(
                              color: tokens.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _EntryMenu(
                      tokens: tokens,
                      onAddToPlaylist: null,
                      onShare: widget.onShare,
                      onDelete: widget.onDelete,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        ),
        ),
      ),
    );
  }
}

class _CachedStreamTile extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final bool current;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback onAddToPlaylist;
  final ValueChanged<Offset>? onContext;
  final bool autofocus;

  const _CachedStreamTile({
    this.autofocus = false,
    required this.track,
    required this.tokens,
    required this.current,
    required this.playing,
    required this.onTap,
    required this.onAddToPlaylist,
    this.onContext,
  });

  @override
  Widget build(BuildContext context) {
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapDown: onContext == null
          ? null
          : (d) => onContext!(d.globalPosition),
      child: VyroTvFocusRing(
        radius: 20,
        child: InkWell(
        autofocus: autofocus,
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        mouseCursor: SystemMouseCursors.click,
        hoverColor: tokens.surface,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
          child: Row(
            children: [
              VyroArt(
                artworkPath: track.artworkPath,
                thumbnailUrl: track.thumbnailUrl,
                size: 56,
                radius: 16,
                fallbackIcon: Icons.offline_pin_rounded,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: dur,
                      style: VyroTypography.label.copyWith(
                        color: current ? tokens.primary : tokens.textPrimary,
                        fontSize: 15,
                      ),
                      child: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (current)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: VyroPulseGlyph(
                              active: playing,
                              size: 14,
                              color: tokens.primary,
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Icon(
                              Icons.offline_pin_rounded,
                              size: 14,
                              color: tokens.primary,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            track.displayArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VyroTypography.bodySmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              VyroTvFocusRing(
                radius: 28,
                child: IconButton(
                  onPressed: onAddToPlaylist,
                  tooltip: 'Añadir a playlist',
                  constraints: BoxConstraints(
                    minWidth: vyroTvMinTarget(44),
                    minHeight: vyroTvMinTarget(44),
                  ),
                  icon: Icon(
                    Icons.playlist_add_rounded,
                    color: tokens.textSecondary,
                    size: 22,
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
