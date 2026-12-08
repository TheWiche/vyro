import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/vyro_button.dart';
import '../../../downloader/data/models/download_task.dart';
import '../../../downloader/data/models/media_metadata.dart';
import '../../../downloader/presentation/bloc/download_bloc.dart';
import '../../../downloader/presentation/bloc/download_event.dart';
import '../../../downloader/presentation/bloc/download_state.dart';
import '../../data/datasources/yt_music_service.dart';
import '../../data/models/vyro_audio_track.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';
import '../widgets/vyro_equalizer_sheet.dart';
import '../widgets/vyro_playlist_picker_sheet.dart';
import 'vyro_collection_detail_screen.dart';

enum _MusicSubTab {
  discover,
  favorites,
  playlists,
}

/// VYRO Metrolist-style Multimedia Hub:
/// - Descubrir: Discovery feed (Trending, New Albums, Community Playlists),
///   Quick Picks / Recents strip, and live progressive search (Songs, Videos,
///   Albums, Artists, Playlists).
/// - Favoritos: Starred tracks across streams & local library.
/// - Playlists: Custom local playlists with batch play & download.
class MusicTab extends StatefulWidget {
  final VoidCallback onGoToDownloads;
  final VoidCallback? onGoToLibrary;
  final VoidCallback onListenMusic;

  const MusicTab({
    super.key,
    required this.onGoToDownloads,
    this.onGoToLibrary,
    required this.onListenMusic,
  });

  @override
  State<MusicTab> createState() => _MusicTabState();
}

class _MusicTabState extends State<MusicTab> {
  _MusicSubTab _subTab = _MusicSubTab.discover;
  final TextEditingController _onlineSearchController = TextEditingController();
  final TextEditingController _favSearchController = TextEditingController();
  Timer? _searchDebounce;
  String _favQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cubit = context.read<MusicPlayerCubit>();
      cubit.prewarmConnections();
      cubit.loadDiscoveryFeed();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _onlineSearchController.dispose();
    _favSearchController.dispose();
    super.dispose();
  }

  void _openEqualizer(BuildContext context) {
    final cubit = context.read<MusicPlayerCubit>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider<MusicPlayerCubit>.value(
        value: cubit,
        child: const VyroEqualizerSheet(),
      ),
    );
  }

  void _submitOnlineSearch([String? overrideQuery]) {
    _searchDebounce?.cancel();
    final q = (overrideQuery ?? _onlineSearchController.text).trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    context.read<MusicPlayerCubit>().searchOnlineMusic(q);
  }

  void _onOnlineSearchChanged(String rawText) {
    setState(() {});
    _searchDebounce?.cancel();
    final q = rawText.trim();
    final cubit = context.read<MusicPlayerCubit>();
    if (q.isEmpty) {
      cubit.searchOnlineMusic('');
      return;
    }
    if (q.length < 2) return;
    _searchDebounce = Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      final latest = _onlineSearchController.text.trim();
      if (latest.length >= 2 && latest != cubit.state.exploreQuery) {
        cubit.searchOnlineMusic(latest);
      }
    });
  }

  void _downloadTrackPermanently(
    BuildContext context,
    VyroAudioTrack track,
  ) {
    final url = track.shareableUrl;
    if (url == null) return;
    try {
      final downloadBloc = context.read<DownloadBloc>();
      final format = SettingsService.instance.getAudioFormat();
      downloadBloc.add(
        EnqueueDownloadEvent(
          url: url,
          mediaType: MediaType.audio,
          quality: VideoQuality.best,
          fileExtension: format.extensionName,
          metadata: MediaMetadata(
            url: url,
            title: track.title,
            author: track.displayArtist,
            thumbnailUrl: track.thumbnailUrl ?? '',
            duration: track.duration,
            platform: 'YouTube Music',
          ),
        ),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Descargando "${track.title}" (${format.shortLabel}) en Descargas',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Servicio de descargas no disponible'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _promptCreatePlaylist(
    BuildContext context,
    VyroThemeTokens tokens,
  ) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'Nueva playlist',
          style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: VyroTypography.bodyMedium.copyWith(color: tokens.textPrimary),
          decoration: const InputDecoration(
            hintText: 'Ej. Favoritas, Viaje, Cardio...',
          ),
          onSubmitted: (v) => Navigator.of(dialogCtx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(controller.text),
            child: const Text('Crear'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !context.mounted) return;
    await context.read<MusicPlayerCubit>().createLocalPlaylist(name);
  }

  Future<void> _promptRenamePlaylist(
    BuildContext context,
    VyroThemeTokens tokens,
    VyroLocalPlaylist pl,
  ) async {
    final controller = TextEditingController(text: pl.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'Renombrar playlist',
          style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: VyroTypography.bodyMedium.copyWith(color: tokens.textPrimary),
          onSubmitted: (v) => Navigator.of(dialogCtx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(controller.text),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !context.mounted) return;
    await context.read<MusicPlayerCubit>().renameLocalPlaylist(pl.id, name);
  }

  void _showTrackContextMenu(
    BuildContext context,
    VyroThemeTokens tokens,
    VyroAudioTrack track,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.headingSmall.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                track.displayArtist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: Icon(Icons.radio_rounded, color: tokens.primary),
                title: Text(
                  'Iniciar radio similar',
                  style: VyroTypography.label.copyWith(color: tokens.textPrimary),
                ),
                subtitle: Text(
                  'Reproducir esta canción y seguir con temas parecidos',
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  cubit.startSimilarRadio(track);
                },
              ),
              ListTile(
                leading: Icon(Icons.playlist_play_rounded, color: tokens.primary),
                title: Text(
                  'Reproducir siguiente',
                  style: VyroTypography.label.copyWith(color: tokens.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  cubit.playNextInQueue(track);
                },
              ),
              ListTile(
                leading: Icon(Icons.queue_music_rounded, color: tokens.textPrimary),
                title: Text(
                  'Añadir a la cola',
                  style: VyroTypography.label.copyWith(color: tokens.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  cubit.addToQueue(track);
                },
              ),
              ListTile(
                leading: Icon(Icons.playlist_add_rounded, color: tokens.primary),
                title: Text(
                  'Guardar en playlist',
                  style: VyroTypography.label.copyWith(color: tokens.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  VyroPlaylistPickerSheet.show(context, track);
                },
              ),
              if (track.isStreamTrack && track.shareableUrl != null)
                ListTile(
                  leading: Icon(Icons.download_rounded, color: tokens.primary),
                  title: Text(
                    'Descargar permanentemente',
                    style:
                        VyroTypography.label.copyWith(color: tokens.textPrimary),
                  ),
                  subtitle: Text(
                    'Guardar archivo permanente en Biblioteca',
                    style: VyroTypography.bodySmall.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _downloadTrackPermanently(context, track);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return BlocListener<DownloadBloc, DownloadState>(
      listenWhen: (prev, curr) =>
          prev.completedTasks.length != curr.completedTasks.length,
      listener: (context, state) {
        final completedAudio = state.completedTasks
            .where((t) => t.mediaType == MediaType.audio)
            .toList();
        context.read<MusicPlayerCubit>().refreshLibrary(
              completedAudioTasks: completedAudio,
            );
      },
      child: BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
        buildWhen: (prev, curr) =>
            prev.exploreTracks != curr.exploreTracks ||
            prev.exploreCollections != curr.exploreCollections ||
            prev.discoveryShelves != curr.discoveryShelves ||
            prev.isLoadingDiscoveryFeed != curr.isLoadingDiscoveryFeed ||
            prev.localPlaylists != curr.localPlaylists ||
            prev.exploreQuery != curr.exploreQuery ||
            prev.exploreFilter != curr.exploreFilter ||
            prev.exploreContinuationToken != curr.exploreContinuationToken ||
            prev.activeCategoryId != curr.activeCategoryId ||
            prev.isSearchingOnline != curr.isSearchingOnline ||
            prev.isLoadingMoreOnline != curr.isLoadingMoreOnline ||
            prev.currentIndex != curr.currentIndex ||
            prev.queue != curr.queue ||
            prev.isPlaying != curr.isPlaying ||
            prev.favoritePaths != curr.favoritePaths ||
            prev.recentPaths != curr.recentPaths ||
            prev.errorMessage != curr.errorMessage ||
            prev.equalizerEnabled != curr.equalizerEnabled,
        builder: (context, playerState) {
          return Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Música',
                        style: VyroTypography.headingLarge.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _openEqualizer(context),
                      tooltip: 'Ecualizador',
                      icon: Icon(
                        Icons.equalizer_rounded,
                        color: playerState.equalizerEnabled
                            ? tokens.primary
                            : tokens.textSecondary,
                        size: 22,
                      ),
                    ),
                  ],
                ),
              ),

              // 3 Clean Hub Sections (no duplicate Offline/Local list)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    _SubTabPill(
                      label: 'Descubrir',
                      active: _subTab == _MusicSubTab.discover,
                      tokens: tokens,
                      onTap: () =>
                          setState(() => _subTab = _MusicSubTab.discover),
                    ),
                    const SizedBox(width: 8),
                    _SubTabPill(
                      label: playerState.favoriteTracks.isEmpty
                          ? 'Favoritos'
                          : 'Favoritos (${playerState.favoriteTracks.length})',
                      active: _subTab == _MusicSubTab.favorites,
                      tokens: tokens,
                      onTap: () =>
                          setState(() => _subTab = _MusicSubTab.favorites),
                    ),
                    const SizedBox(width: 8),
                    _SubTabPill(
                      label: playerState.localPlaylists.isEmpty
                          ? 'Playlists'
                          : 'Playlists (${playerState.localPlaylists.length})',
                      active: _subTab == _MusicSubTab.playlists,
                      tokens: tokens,
                      onTap: () =>
                          setState(() => _subTab = _MusicSubTab.playlists),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (playerState.errorMessage != null &&
                  playerState.errorMessage!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.error.withValues(alpha: 0.14),
                      borderRadius: VyroDimensions.radiusSmall,
                    ),
                    child: Text(
                      playerState.errorMessage!,
                      style: VyroTypography.bodySmall.copyWith(
                        color: tokens.error,
                      ),
                    ),
                  ),
                ),

              Expanded(
                child: switch (_subTab) {
                  _MusicSubTab.discover =>
                    _buildDiscoverTab(context, tokens, playerState),
                  _MusicSubTab.favorites =>
                    _buildFavoritesTab(context, tokens, playerState),
                  _MusicSubTab.playlists =>
                    _buildPlaylistsTab(context, tokens, playerState),
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDiscoverTab(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final hasSearchQuery = state.exploreQuery.isNotEmpty ||
        state.exploreTracks.isNotEmpty ||
        state.exploreCollections.isNotEmpty;

    return Column(
      children: [
        // Live Progressive Search Box
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: TextField(
            controller: _onlineSearchController,
            textInputAction: TextInputAction.search,
            onTap: cubit.prewarmConnections,
            onSubmitted: _submitOnlineSearch,
            style: VyroTypography.bodyMedium.copyWith(color: tokens.textPrimary),
            decoration: InputDecoration(
              hintText: 'Buscar canciones, álbumes, artistas...',
              prefixIcon: Icon(
                Icons.search_rounded,
                color: tokens.primary,
                size: 20,
              ),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_onlineSearchController.text.isNotEmpty)
                    IconButton(
                      onPressed: () {
                        _searchDebounce?.cancel();
                        _onlineSearchController.clear();
                        cubit.searchOnlineMusic('');
                        setState(() {});
                      },
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                  IconButton(
                    onPressed: _submitOnlineSearch,
                    tooltip: 'Buscar',
                    icon: Icon(
                      Icons.arrow_forward_rounded,
                      size: 20,
                      color: tokens.primary,
                    ),
                  ),
                ],
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 11,
              ),
            ),
            onChanged: _onOnlineSearchChanged,
          ),
        ),

        // Search Type Filter Bar (when searching)
        if (hasSearchQuery)
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: YtMusicSearchFilter.values.map((filter) {
                  final active = state.exploreFilter == filter;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _SubTabPill(
                      label: filter.label,
                      active: active,
                      tokens: tokens,
                      onTap: () => cubit.setExploreFilter(filter),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

        if ((state.exploreTracks.isNotEmpty || state.exploreCollections.isNotEmpty) &&
            state.isLoadingMoreOnline)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: tokens.primary,
                backgroundColor: tokens.border.withValues(alpha: 0.35),
              ),
            ),
          ),

        Expanded(
          child: state.isSearchingOnline
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: tokens.primary),
                      const SizedBox(height: 12),
                      Text(
                        'Buscando en YouTube Music...',
                        style: VyroTypography.bodyMedium.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              : (!hasSearchQuery)
                  ? _buildDiscoveryFeedView(context, tokens, state)
                  : _buildSearchResultsList(context, tokens, state),
        ),
      ],
    );
  }

  Widget _buildDiscoveryFeedView(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final recents = state.recentTracks.take(10).toList();

    return RefreshIndicator(
      color: tokens.primary,
      onRefresh: () => cubit.loadDiscoveryFeed(forceRefresh: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 2, 0, 24),
        children: [
          // 1. Genre & Mood Quick Chips
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: YtMusicService.quickCategories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, index) {
                final category = YtMusicService.quickCategories[index];
                return ActionChip(
                  label: Text(category.label),
                  backgroundColor: tokens.surface,
                  side: BorderSide(color: tokens.border),
                  labelStyle: VyroTypography.bodySmall.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  onPressed: () {
                    _searchDebounce?.cancel();
                    _onlineSearchController.text = category.searchQuery;
                    cubit.loadExploreCategory(category);
                  },
                );
              },
            ),
          ),

          // 2. Quick Picks / Recientes strip (if user played anything before)
          if (recents.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
              child: Text(
                'Volver a escuchar',
                style: VyroTypography.headingSmall.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
            ),
            SizedBox(
              height: 158,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: recents.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) {
                  final track = recents[i];
                  return _SquareTrackCard(
                    track: track,
                    tokens: tokens,
                    onTap: () => cubit.playTrack(track, queue: recents),
                    onLongPress: () =>
                        _showTrackContextMenu(context, tokens, track),
                  );
                },
              ),
            ),
          ],

          // 3. Metrolist Live Feed Shelves (Tendencias, Álbumes nuevos, Playlists populares)
          if (state.isLoadingDiscoveryFeed && state.discoveryShelves.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Column(
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: tokens.primary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Cargando tendencias y lanzamientos...',
                      style: VyroTypography.bodySmall.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (state.discoveryShelves.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: VyroDimensions.radiusLarge,
                  border: Border.all(color: tokens.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Explora o escucha sin internet',
                      style: VyroTypography.headingSmall.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Busca cualquier canción, álbum o artista arriba, o escucha tus archivos guardados en Biblioteca.',
                      style: VyroTypography.bodySmall.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (widget.onGoToLibrary != null)
                          VyroButton(
                            label: 'Ir a Biblioteca',
                            icon: Icons.folder_outlined,
                            variant: VyroButtonVariant.secondary,
                            height: 38,
                            onPressed: widget.onGoToLibrary,
                          ),
                        VyroButton(
                          label: 'Reconocer canción',
                          icon: Icons.graphic_eq_rounded,
                          variant: VyroButtonVariant.secondary,
                          height: 38,
                          onPressed: widget.onListenMusic,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else
            for (final shelf in state.discoveryShelves) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                child: Text(
                  shelf.title,
                  style: VyroTypography.headingSmall.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              if (shelf.collections.isNotEmpty)
                SizedBox(
                  height: 180,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: shelf.collections.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) {
                      final col = shelf.collections[i];
                      return _CollectionCard(
                        item: col,
                        tokens: tokens,
                        onTap: () =>
                            VyroCollectionDetailScreen.openCollection(context, col),
                      );
                    },
                  ),
                ),
              if (shelf.tracks.isNotEmpty)
                SizedBox(
                  height: 158,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: shelf.tracks.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) {
                      final track = shelf.tracks[i];
                      return _SquareTrackCard(
                        track: track,
                        tokens: tokens,
                        onTap: () =>
                            cubit.playTrack(track, queue: shelf.tracks),
                        onLongPress: () =>
                            _showTrackContextMenu(context, tokens, track),
                      );
                    },
                  ),
                ),
            ],
        ],
      ),
    );
  }

  Widget _buildSearchResultsList(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final cols = state.exploreCollections;
    final tracks = state.exploreTracks;

    if (cols.isEmpty && tracks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Sin resultados para "${state.exploreQuery}". Prueba con otro término o filtro.',
            textAlign: TextAlign.center,
            style: VyroTypography.bodyMedium.copyWith(
              color: tokens.textSecondary,
            ),
          ),
        ),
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
        if (notification is ScrollEndNotification && tracks.isNotEmpty) {
          final firstIdx = (metrics.pixels / 70.0)
              .floor()
              .clamp(0, tracks.length - 1);
          final endIdx = (firstIdx + 5).clamp(0, tracks.length);
          cubit.warmVisibleExploreTracks(tracks.sublist(firstIdx, endIdx));
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 820;

          Widget buildTrackRow(int trackIdx) {
            final track = tracks[trackIdx];
            final isActive = state.currentTrack?.path == track.path;
            return RepaintBoundary(
              child: _VyroTrackRow(
                key: ValueKey('ytm_${track.path}'),
                track: track,
                isActive: isActive,
                isPlaying: isActive && state.isPlaying,
                isFavorite: state.favoritePaths.contains(track.path),
                tokens: tokens,
                onTap: () => cubit.playFromSearch(track, searchResults: tracks),
                onFavoriteToggle: () => cubit.toggleFavorite(track.path),
                onDownloadTap: track.shareableUrl != null
                    ? () => _downloadTrackPermanently(context, track)
                    : null,
                onLongPress: () =>
                    _showTrackContextMenu(context, tokens, track),
              ),
            );
          }

          return CustomScrollView(
            slivers: [
              if (cols.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  sliver: isWide
                      ? SliverGrid(
                          delegate: SliverChildBuilderDelegate(
                            (context, idx) => _CollectionRowTile(
                              item: cols[idx],
                              tokens: tokens,
                              onTap: () =>
                                  VyroCollectionDetailScreen.openCollection(
                                context,
                                cols[idx],
                              ),
                            ),
                            childCount: cols.length,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 8,
                            mainAxisExtent: 74,
                          ),
                        )
                      : SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, idx) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _CollectionRowTile(
                                item: cols[idx],
                                tokens: tokens,
                                onTap: () =>
                                    VyroCollectionDetailScreen.openCollection(
                                  context,
                                  cols[idx],
                                ),
                              ),
                            ),
                            childCount: cols.length,
                          ),
                        ),
                ),
              if (tracks.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  sliver: isWide
                      ? SliverGrid(
                          delegate: SliverChildBuilderDelegate(
                            (_, idx) => buildTrackRow(idx),
                            childCount: tracks.length,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 8,
                            mainAxisExtent: 76,
                          ),
                        )
                      : SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (_, idx) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: buildTrackRow(idx),
                            ),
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
                            child: TextButton.icon(
                              onPressed: cubit.loadMoreOnlineMusic,
                              icon: Icon(
                                Icons.expand_more_rounded,
                                color: tokens.primary,
                              ),
                              label: Text(
                                'Cargar más resultados',
                                style: VyroTypography.label.copyWith(
                                  color: tokens.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
            ],
          );
        },
      ),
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

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: TextField(
            controller: _favSearchController,
            onChanged: (v) => setState(() => _favQuery = v),
            style: VyroTypography.bodyMedium.copyWith(color: tokens.textPrimary),
            decoration: InputDecoration(
              hintText: 'Buscar en tus favoritos...',
              prefixIcon: Icon(
                Icons.search_rounded,
                color: tokens.textSecondary,
                size: 20,
              ),
              suffixIcon: _favQuery.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _favSearchController.clear();
                        setState(() => _favQuery = '');
                      },
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    )
                  : null,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.favorite_border_rounded,
                          size: 42,
                          color: tokens.textSecondary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Aún no has marcado canciones como favoritas',
                          textAlign: TextAlign.center,
                          style: VyroTypography.bodyMedium.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  itemExtent: 76,
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final track = filtered[index];
                    final isActive = state.currentTrack?.path == track.path;
                    return RepaintBoundary(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _VyroTrackRow(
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
                              track.isStreamTrack && track.shareableUrl != null
                                  ? () =>
                                      _downloadTrackPermanently(context, track)
                                  : null,
                          onLongPress: () =>
                              _showTrackContextMenu(context, tokens, track),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildPlaylistsTab(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final playlists = state.localPlaylists;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: SizedBox(
            width: double.infinity,
            height: 44,
            child: VyroButton(
              label: 'Crear nueva playlist',
              icon: Icons.playlist_add_rounded,
              variant: VyroButtonVariant.secondary,
              onPressed: () => _promptCreatePlaylist(context, tokens),
            ),
          ),
        ),
        Expanded(
          child: playlists.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.queue_music_rounded,
                          size: 44,
                          color: tokens.textSecondary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Crea playlists combinando música de YT Music y descargas locales',
                          textAlign: TextAlign.center,
                          style: VyroTypography.bodyMedium.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  itemCount: playlists.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, index) {
                    final pl = playlists[index];
                    return InkWell(
                      onTap: () =>
                          VyroCollectionDetailScreen.openLocalPlaylist(
                        context,
                        pl.id,
                      ),
                      borderRadius: VyroDimensions.radiusMedium,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: tokens.surface,
                          borderRadius: VyroDimensions.radiusMedium,
                          border: Border.all(color: tokens.border),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: VyroDimensions.radiusSmall,
                              child: Container(
                                width: 50,
                                height: 50,
                                color: tokens.elevated,
                                child: _buildPlaylistThumb(pl, tokens),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    pl.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: VyroTypography.label.copyWith(
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${pl.tracks.length} canciones',
                                    style: VyroTypography.bodySmall.copyWith(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (pl.tracks.isNotEmpty)
                              IconButton(
                                tooltip: 'Reproducir playlist',
                                onPressed: () => cubit.playTrack(
                                  pl.tracks.first,
                                  queue: pl.tracks,
                                ),
                                icon: Icon(
                                  Icons.play_circle_fill_rounded,
                                  color: tokens.primary,
                                  size: 28,
                                ),
                              ),
                            PopupMenuButton<String>(
                              icon: Icon(
                                Icons.more_vert_rounded,
                                color: tokens.textSecondary,
                                size: 20,
                              ),
                              color: tokens.surface,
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
                                    style: VyroTypography.bodyMedium
                                        .copyWith(color: tokens.textPrimary),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text(
                                    'Eliminar playlist',
                                    style: VyroTypography.bodyMedium
                                        .copyWith(color: tokens.error),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildPlaylistThumb(VyroLocalPlaylist pl, VyroThemeTokens tokens) {
    final file = pl.coverFilePath;
    if (file != null && file.isNotEmpty) {
      return Image.file(
        File(file),
        fit: BoxFit.cover,
        cacheWidth: 100,
        cacheHeight: 100,
        errorBuilder: (_, _, _) => Icon(
          Icons.queue_music_rounded,
          color: tokens.primary,
          size: 24,
        ),
      );
    }
    final url = pl.coverUrl;
    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        cacheWidth: 100,
        cacheHeight: 100,
        errorBuilder: (_, _, _) => Icon(
          Icons.queue_music_rounded,
          color: tokens.primary,
          size: 24,
        ),
      );
    }
    return Icon(
      Icons.queue_music_rounded,
      color: tokens.primary,
      size: 24,
    );
  }
}

class _SquareTrackCard extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _SquareTrackCard({
    required this.track,
    required this.tokens,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 118,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: VyroDimensions.radiusMedium,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 118,
              height: 118,
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: VyroDimensions.radiusMedium,
                border: Border.all(color: tokens.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: _buildImg(),
            ),
            const SizedBox(height: 6),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.label.copyWith(
                color: tokens.textPrimary,
                fontSize: 12.5,
              ),
            ),
            Text(
              track.displayArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImg() {
    if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
      return Image.file(
        File(track.artworkPath!),
        fit: BoxFit.cover,
        cacheWidth: 236,
        cacheHeight: 236,
        errorBuilder: (_, _, _) => _fallback(),
      );
    }
    if (track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty) {
      return Image.network(
        track.thumbnailUrl!,
        fit: BoxFit.cover,
        cacheWidth: 236,
        cacheHeight: 236,
        errorBuilder: (_, _, _) => _fallback(),
      );
    }
    return _fallback();
  }

  Widget _fallback() => Container(
        color: tokens.elevated,
        child: Icon(Icons.music_note_rounded, color: tokens.primary, size: 32),
      );
}

class _CollectionCard extends StatelessWidget {
  final YtMusicCollectionItem item;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _CollectionCard({
    required this.item,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isArtist = item.type == YtMusicCollectionType.artist;
    return SizedBox(
      width: 128,
      child: InkWell(
        onTap: onTap,
        borderRadius: VyroDimensions.radiusMedium,
        child: Column(
          crossAxisAlignment:
              isArtist ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            Container(
              width: 128,
              height: 128,
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: isArtist
                    ? BorderRadius.circular(64)
                    : VyroDimensions.radiusMedium,
                border: Border.all(color: tokens.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: item.thumbnailUrl != null && item.thumbnailUrl!.isNotEmpty
                  ? Image.network(
                      item.thumbnailUrl!,
                      fit: BoxFit.cover,
                      cacheWidth: 256,
                      cacheHeight: 256,
                      errorBuilder: (_, _, _) => Icon(
                        isArtist ? Icons.person_rounded : Icons.album_rounded,
                        color: tokens.primary,
                        size: 36,
                      ),
                    )
                  : Icon(
                      isArtist ? Icons.person_rounded : Icons.album_rounded,
                      color: tokens.primary,
                      size: 36,
                    ),
            ),
            const SizedBox(height: 6),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: isArtist ? TextAlign.center : TextAlign.start,
              style: VyroTypography.label.copyWith(
                color: tokens.textPrimary,
                fontSize: 13,
              ),
            ),
            if (item.subtitle.isNotEmpty)
              Text(
                item.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: isArtist ? TextAlign.center : TextAlign.start,
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 11,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CollectionRowTile extends StatelessWidget {
  final YtMusicCollectionItem item;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _CollectionRowTile({
    required this.item,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isArtist = item.type == YtMusicCollectionType.artist;
    final badge = switch (item.type) {
      YtMusicCollectionType.album => 'Álbum',
      YtMusicCollectionType.artist => 'Artista',
      YtMusicCollectionType.playlist => 'Playlist',
    };

    return InkWell(
      onTap: onTap,
      borderRadius: VyroDimensions.radiusMedium,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: VyroDimensions.radiusMedium,
          border: Border.all(color: tokens.border),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: isArtist
                  ? BorderRadius.circular(23)
                  : VyroDimensions.radiusSmall,
              child: Container(
                width: 46,
                height: 46,
                color: tokens.elevated,
                child:
                    item.thumbnailUrl != null && item.thumbnailUrl!.isNotEmpty
                        ? Image.network(
                            item.thumbnailUrl!,
                            fit: BoxFit.cover,
                            cacheWidth: 96,
                            cacheHeight: 96,
                            errorBuilder: (_, _, _) => Icon(
                              isArtist
                                  ? Icons.person_rounded
                                  : Icons.album_rounded,
                              color: tokens.primary,
                              size: 22,
                            ),
                          )
                        : Icon(
                            isArtist
                                ? Icons.person_rounded
                                : Icons.album_rounded,
                            color: tokens.primary,
                            size: 22,
                          ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle.isNotEmpty
                        ? '$badge · ${item.subtitle}'
                        : badge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.bodySmall.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: tokens.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _SubTabPill extends StatelessWidget {
  final String label;
  final bool active;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _SubTabPill({
    required this.label,
    required this.active,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? tokens.primary : tokens.surface,
          borderRadius: VyroDimensions.radiusFull,
          border: Border.all(
            color: active ? tokens.primary : tokens.border,
          ),
        ),
        child: Text(
          label,
          style: VyroTypography.bodySmall.copyWith(
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? tokens.onPrimary : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _VyroTrackRow extends StatelessWidget {
  final VyroAudioTrack track;
  final bool isActive;
  final bool isPlaying;
  final bool isFavorite;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback onFavoriteToggle;
  final VoidCallback? onDownloadTap;
  final VoidCallback? onLongPress;

  const _VyroTrackRow({
    super.key,
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.isFavorite,
    required this.tokens,
    required this.onTap,
    required this.onFavoriteToggle,
    this.onDownloadTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    Widget? thumb;
    if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
      thumb = Image.file(
        File(track.artworkPath!),
        fit: BoxFit.cover,
        cacheWidth: 96,
        cacheHeight: 96,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => Icon(
          isPlaying ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
          color: isActive ? tokens.primary : tokens.textSecondary,
          size: 20,
        ),
      );
    } else if (track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty) {
      thumb = Image.network(
        track.thumbnailUrl!,
        fit: BoxFit.cover,
        cacheWidth: 96,
        cacheHeight: 96,
        errorBuilder: (_, _, _) => Icon(
          isPlaying ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
          color: isActive ? tokens.primary : tokens.textSecondary,
          size: 20,
        ),
      );
    }

    final durationText = track.durationMs > 0
        ? ' · ${Formatters.formatDuration(track.duration)}'
        : '';

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: VyroDimensions.radiusMedium,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: isActive ? tokens.elevated : tokens.surface,
          borderRadius: VyroDimensions.radiusMedium,
          border: Border.all(
            color: isActive
                ? tokens.primary.withValues(alpha: 0.55)
                : tokens.border,
          ),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: VyroDimensions.radiusSmall,
              child: Container(
                width: 44,
                height: 44,
                color: tokens.elevated,
                child: thumb ??
                    Icon(
                      isPlaying
                          ? Icons.graphic_eq_rounded
                          : Icons.music_note_rounded,
                      color: isActive ? tokens.primary : tokens.textSecondary,
                      size: 20,
                    ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      color: isActive ? tokens.primary : tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (track.isCachedOffline) ...[
                        Icon(
                          Icons.offline_pin_rounded,
                          size: 12,
                          color: tokens.primary,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          '${track.displayArtist}$durationText',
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
            if (onDownloadTap != null)
              IconButton(
                onPressed: onDownloadTap,
                tooltip: 'Descargar permanente',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.download_rounded,
                  size: 20,
                  color: tokens.textSecondary,
                ),
              ),
            IconButton(
              onPressed: onFavoriteToggle,
              tooltip:
                  isFavorite ? 'Quitar de favoritos' : 'Añadir a favoritos',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 19,
                color: isFavorite ? tokens.primary : tokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
