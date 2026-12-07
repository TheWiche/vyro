import 'dart:io';
import 'dart:math';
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
import '../../data/datasources/yt_music_service.dart';
import '../../data/models/vyro_audio_track.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';
import '../widgets/vyro_mini_player.dart';
import '../widgets/vyro_playlist_picker_sheet.dart';
import 'vyro_now_playing_screen.dart';

/// Unified Metrolist-style Collection screen for YT Music Albums, Artists,
/// Playlists, and VYRO Local Playlists with batch play & batch download.
class VyroCollectionDetailScreen extends StatefulWidget {
  final YtMusicCollectionItem? collection;
  final String? localPlaylistId;

  const VyroCollectionDetailScreen({
    super.key,
    this.collection,
    this.localPlaylistId,
  });

  static Future<void> openCollection(
    BuildContext context,
    YtMusicCollectionItem item,
  ) {
    final playerCubit = context.read<MusicPlayerCubit>();
    DownloadBloc? downloadBloc;
    try {
      downloadBloc = context.read<DownloadBloc>();
    } catch (_) {}

    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) {
          Widget child = VyroCollectionDetailScreen(collection: item);
          if (downloadBloc != null) {
            child = MultiBlocProvider(
              providers: [
                BlocProvider<MusicPlayerCubit>.value(value: playerCubit),
                BlocProvider<DownloadBloc>.value(value: downloadBloc),
              ],
              child: child,
            );
          } else {
            child = BlocProvider<MusicPlayerCubit>.value(
              value: playerCubit,
              child: child,
            );
          }
          return child;
        },
      ),
    );
  }

  static Future<void> openLocalPlaylist(
    BuildContext context,
    String playlistId,
  ) {
    final playerCubit = context.read<MusicPlayerCubit>();
    DownloadBloc? downloadBloc;
    try {
      downloadBloc = context.read<DownloadBloc>();
    } catch (_) {}

    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) {
          Widget child =
              VyroCollectionDetailScreen(localPlaylistId: playlistId);
          if (downloadBloc != null) {
            child = MultiBlocProvider(
              providers: [
                BlocProvider<MusicPlayerCubit>.value(value: playerCubit),
                BlocProvider<DownloadBloc>.value(value: downloadBloc),
              ],
              child: child,
            );
          } else {
            child = BlocProvider<MusicPlayerCubit>.value(
              value: playerCubit,
              child: child,
            );
          }
          return child;
        },
      ),
    );
  }

  @override
  State<VyroCollectionDetailScreen> createState() =>
      _VyroCollectionDetailScreenState();
}

class _VyroCollectionDetailScreenState
    extends State<VyroCollectionDetailScreen> {
  YtMusicCollectionDetail? _detail;
  bool _loading = false;
  String? _error;

  bool get _isLocal => widget.localPlaylistId != null;

  @override
  void initState() {
    super.initState();
    if (!_isLocal && widget.collection != null) {
      _loadRemoteDetail();
    }
  }

  Future<void> _loadRemoteDetail() async {
    final item = widget.collection;
    if (item == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res =
          await context.read<MusicPlayerCubit>().fetchCollectionDetail(
                item.browseId,
              );
      if (!mounted) return;
      setState(() {
        _detail = res;
        _loading = false;
        if (res == null) {
          _error = 'No se pudo cargar el contenido.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Error al cargar: $e';
      });
    }
  }

  void _playAll(List<VyroAudioTrack> tracks, {bool shuffled = false}) {
    if (tracks.isEmpty) return;
    final list = List<VyroAudioTrack>.from(tracks);
    if (shuffled && list.length > 1) {
      list.shuffle(Random());
    }
    context.read<MusicPlayerCubit>().playTrack(list.first, queue: list);
  }

  void _downloadAllTracks(List<VyroAudioTrack> tracks) {
    final streamable =
        tracks.where((t) => t.shareableUrl != null).toList();
    if (streamable.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Todas estas canciones ya están guardadas localmente.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      final downloadBloc = context.read<DownloadBloc>();
      final format = SettingsService.instance.getAudioFormat();
      for (final track in streamable) {
        final url = track.shareableUrl!;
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
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${streamable.length} canciones enviadas a Descargas (${format.shortLabel})',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo conectar con la cola de descargas.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _downloadSingleTrack(VyroAudioTrack track) {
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
            'Descargando "${track.title}" (${format.shortLabel})',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {}
  }

  Future<void> _saveRemoteAsLocalPlaylist(
    String name,
    List<VyroAudioTrack> tracks,
  ) async {
    if (tracks.isEmpty) return;
    final pl = await context.read<MusicPlayerCubit>().createLocalPlaylist(
          name,
          initialTracks: tracks,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Guardada playlist "${pl.name}" (${tracks.length} pistas)'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        title: Text(
          _isLocal
              ? 'Playlist'
              : switch (widget.collection?.type) {
                  YtMusicCollectionType.album => 'Álbum',
                  YtMusicCollectionType.artist => 'Artista',
                  _ => 'Playlist',
                },
          style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
        ),
      ),
      body: BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
        builder: (context, playerState) {
          VyroLocalPlaylist? localPl;
          if (_isLocal) {
            for (final p in playerState.localPlaylists) {
              if (p.id == widget.localPlaylistId) {
                localPl = p;
                break;
              }
            }
            if (localPl == null) {
              return Center(
                child: Text(
                  'Esta playlist fue eliminada.',
                  style: VyroTypography.bodyMedium
                      .copyWith(color: tokens.textSecondary),
                ),
              );
            }
          }

          if (_loading) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: tokens.primary),
                  const SizedBox(height: 12),
                  Text(
                    'Cargando contenido...',
                    style: VyroTypography.bodyMedium
                        .copyWith(color: tokens.textSecondary),
                  ),
                ],
              ),
            );
          }

          if (!_isLocal && _error != null && _detail == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.wifi_off_rounded,
                      color: tokens.textSecondary,
                      size: 36,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: VyroTypography.bodyMedium
                          .copyWith(color: tokens.textSecondary),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.tonal(
                      onPressed: _loadRemoteDetail,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            );
          }

          final title = localPl?.name ??
              _detail?.title ??
              widget.collection?.title ??
              'Colección';
          final subtitle = localPl != null
              ? '${localPl.tracks.length} canciones en VYRO'
              : (_detail?.subtitle.isNotEmpty == true
                  ? _detail!.subtitle
                  : (widget.collection?.subtitle ?? ''));
          final artistName = _detail?.artistName;
          final artistBrowseId = _detail?.artistBrowseId;
          final thumbUrl = localPl?.coverUrl ??
              _detail?.thumbnailUrl ??
              widget.collection?.thumbnailUrl;
          final localArtworkPath = localPl?.coverFilePath;
          final tracks = localPl?.tracks ?? _detail?.tracks ?? const [];
          final isArtist =
              !_isLocal && widget.collection?.type == YtMusicCollectionType.artist;

          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Column(
                    children: [
                      // Hero Cover
                      Container(
                        width: 176,
                        height: 176,
                        decoration: BoxDecoration(
                          color: tokens.surface,
                          borderRadius: isArtist
                              ? BorderRadius.circular(88)
                              : VyroDimensions.radiusLarge,
                          border: Border.all(color: tokens.border),
                          boxShadow: [
                            BoxShadow(
                              color: tokens.primary.withValues(alpha: 0.14),
                              blurRadius: 28,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: _buildCover(
                          localArtworkPath: localArtworkPath,
                          thumbUrl: thumbUrl,
                          tokens: tokens,
                          isArtist: isArtist,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.headingMedium.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      if (artistName != null && artistName.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: artistBrowseId != null &&
                                  artistBrowseId.isNotEmpty
                              ? () => VyroCollectionDetailScreen.openCollection(
                                    context,
                                    YtMusicCollectionItem(
                                      browseId: artistBrowseId,
                                      title: artistName,
                                      type: YtMusicCollectionType.artist,
                                    ),
                                  )
                              : null,
                          borderRadius: VyroDimensions.radiusSmall,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            child: Text(
                              artistName,
                              style: VyroTypography.label.copyWith(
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
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (tracks.isNotEmpty) ...[
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 46,
                                child: VyroButton(
                                  label: 'Reproducir',
                                  icon: Icons.play_arrow_rounded,
                                  onPressed: () => _playAll(tracks),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SizedBox(
                                height: 46,
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      _playAll(tracks, shuffled: true),
                                  icon: Icon(
                                    Icons.shuffle_rounded,
                                    color: tokens.primary,
                                    size: 19,
                                  ),
                                  label: Text(
                                    'Aleatorio',
                                    style: VyroTypography.label.copyWith(
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (tracks.any((t) => t.shareableUrl != null))
                              TextButton.icon(
                                onPressed: () => _downloadAllTracks(tracks),
                                icon: Icon(
                                  Icons.download_for_offline_outlined,
                                  size: 18,
                                  color: tokens.primary,
                                ),
                                label: Text(
                                  'Descargar todo',
                                  style: VyroTypography.label.copyWith(
                                    color: tokens.primary,
                                  ),
                                ),
                              ),
                            if (!_isLocal && tracks.isNotEmpty)
                              TextButton.icon(
                                onPressed: () =>
                                    _saveRemoteAsLocalPlaylist(title, tracks),
                                icon: Icon(
                                  Icons.playlist_add_rounded,
                                  size: 19,
                                  color: tokens.textPrimary,
                                ),
                                label: Text(
                                  'Guardar playlist',
                                  style: VyroTypography.label.copyWith(
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              if (tracks.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text(
                      isArtist ? 'Canciones populares' : 'Canciones (${tracks.length})',
                      style: VyroTypography.headingSmall.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: tracks.length,
                  itemBuilder: (ctx, index) {
                    final track = tracks[index];
                    final isActive =
                        playerState.currentTrack?.path == track.path;
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      child: Material(
                        color: isActive
                            ? tokens.primary.withValues(alpha: 0.1)
                            : tokens.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: VyroDimensions.radiusMedium,
                          side: BorderSide(
                            color: isActive
                                ? tokens.primary.withValues(alpha: 0.45)
                                : tokens.border,
                          ),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 2,
                          ),
                          leading: SizedBox(
                            width: 44,
                            height: 44,
                            child: ClipRRect(
                              borderRadius: VyroDimensions.radiusSmall,
                              child: _buildTrackThumb(track, tokens),
                            ),
                          ),
                          title: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VyroTypography.label.copyWith(
                              color: isActive
                                  ? tokens.primary
                                  : tokens.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            track.durationMs > 0
                                ? '${track.displayArtist} · ${Formatters.formatDuration(track.duration)}'
                                : track.displayArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VyroTypography.bodySmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!_isLocal && track.shareableUrl != null)
                                IconButton(
                                  tooltip: 'Descargar canción',
                                  onPressed: () => _downloadSingleTrack(track),
                                  icon: Icon(
                                    Icons.download_rounded,
                                    size: 20,
                                    color: tokens.primary,
                                  ),
                                ),
                              IconButton(
                                tooltip: _isLocal
                                    ? 'Quitar de playlist'
                                    : 'Guardar en playlist',
                                onPressed: () {
                                  if (_isLocal && localPl != null) {
                                    context
                                        .read<MusicPlayerCubit>()
                                        .removeTrackFromLocalPlaylist(
                                          localPl.id,
                                          index,
                                        );
                                  } else {
                                    VyroPlaylistPickerSheet.show(ctx, track);
                                  }
                                },
                                icon: Icon(
                                  _isLocal
                                      ? Icons.remove_circle_outline_rounded
                                      : Icons.playlist_add_rounded,
                                  size: 20,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          onTap: () => context
                              .read<MusicPlayerCubit>()
                              .playTrack(track, queue: tracks),
                        ),
                      ),
                    );
                  },
                ),
              ],

              if (_detail != null && _detail!.albums.isNotEmpty)
                _CarouselSliver(
                  title: 'Álbumes',
                  items: _detail!.albums,
                  tokens: tokens,
                ),
              if (_detail != null && _detail!.singles.isNotEmpty)
                _CarouselSliver(
                  title: 'Singles y EPs',
                  items: _detail!.singles,
                  tokens: tokens,
                ),
              if (_detail != null && _detail!.related.isNotEmpty)
                _CarouselSliver(
                  title: 'Relacionados',
                  items: _detail!.related,
                  tokens: tokens,
                ),

              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: VyroMiniPlayer(
          onOpenFullPlayer: () => VyroNowPlayingScreen.open(context),
        ),
      ),
    );
  }

  Widget _buildCover({
    required String? localArtworkPath,
    required String? thumbUrl,
    required VyroThemeTokens tokens,
    required bool isArtist,
  }) {
    if (localArtworkPath != null && localArtworkPath.isNotEmpty) {
      return Image.file(
        File(localArtworkPath),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallbackCover(tokens, isArtist),
      );
    }
    if (thumbUrl != null && thumbUrl.isNotEmpty) {
      return Image.network(
        thumbUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallbackCover(tokens, isArtist),
      );
    }
    return _fallbackCover(tokens, isArtist);
  }

  Widget _fallbackCover(VyroThemeTokens tokens, bool isArtist) {
    return Container(
      color: tokens.elevated,
      child: Center(
        child: Icon(
          isArtist ? Icons.person_rounded : Icons.album_rounded,
          size: 54,
          color: tokens.primary,
        ),
      ),
    );
  }

  Widget _buildTrackThumb(VyroAudioTrack track, VyroThemeTokens tokens) {
    if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
      return Image.file(
        File(track.artworkPath!),
        fit: BoxFit.cover,
        cacheWidth: 112,
        cacheHeight: 112,
        errorBuilder: (_, _, _) => _miniFallback(tokens),
      );
    }
    if (track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty) {
      return Image.network(
        track.thumbnailUrl!,
        fit: BoxFit.cover,
        cacheWidth: 112,
        cacheHeight: 112,
        errorBuilder: (_, _, _) => _miniFallback(tokens),
      );
    }
    return _miniFallback(tokens);
  }

  Widget _miniFallback(VyroThemeTokens tokens) {
    return Container(
      color: tokens.elevated,
      child: Icon(Icons.music_note_rounded, color: tokens.primary, size: 20),
    );
  }
}

class _CarouselSliver extends StatelessWidget {
  final String title;
  final List<YtMusicCollectionItem> items;
  final VyroThemeTokens tokens;

  const _CarouselSliver({
    required this.title,
    required this.items,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
            child: Text(
              title,
              style: VyroTypography.headingSmall.copyWith(
                color: tokens.textPrimary,
              ),
            ),
          ),
          SizedBox(
            height: 184,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (ctx, i) {
                final item = items[i];
                final isArtist = item.type == YtMusicCollectionType.artist;
                return SizedBox(
                  width: 128,
                  child: InkWell(
                    onTap: () =>
                        VyroCollectionDetailScreen.openCollection(ctx, item),
                    borderRadius: VyroDimensions.radiusMedium,
                    child: Column(
                      crossAxisAlignment: isArtist
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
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
                          child: item.thumbnailUrl != null &&
                                  item.thumbnailUrl!.isNotEmpty
                              ? Image.network(
                                  item.thumbnailUrl!,
                                  fit: BoxFit.cover,
                                  cacheWidth: 256,
                                  cacheHeight: 256,
                                  errorBuilder: (_, _, _) => Icon(
                                    isArtist
                                        ? Icons.person_rounded
                                        : Icons.album_rounded,
                                    color: tokens.primary,
                                    size: 36,
                                  ),
                                )
                              : Icon(
                                  isArtist
                                      ? Icons.person_rounded
                                      : Icons.album_rounded,
                                  color: tokens.primary,
                                  size: 36,
                                ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign:
                              isArtist ? TextAlign.center : TextAlign.start,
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
                            textAlign:
                                isArtist ? TextAlign.center : TextAlign.start,
                            style: VyroTypography.bodySmall.copyWith(
                              color: tokens.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
