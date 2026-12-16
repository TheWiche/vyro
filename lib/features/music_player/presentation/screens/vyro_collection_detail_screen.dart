import '../../../../core/utils/friendly_error.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_art.dart';
import '../../../../shared/widgets/vyro_focusable.dart';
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
import 'collection_detail/collection_carousel.dart';
import 'collection_detail/collection_track_rows.dart';

part 'collection_detail/collection_detail_actions.dart';
part 'collection_detail/collection_detail_desktop.dart';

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
          Widget child = VyroCollectionDetailScreen(
            localPlaylistId: playlistId,
          );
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
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<bool> _collapsed = ValueNotifier<bool>(false);

  bool get _isLocal => widget.localPlaylistId != null;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final c = _scroll.hasClients && _scroll.offset > 250;
      if (c != _collapsed.value) _collapsed.value = c;
    });
    if (!_isLocal && widget.collection != null) {
      _loadRemoteDetail();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  Future<void> _loadRemoteDetail() async {
    final item = widget.collection;
    if (item == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await context.read<MusicPlayerCubit>().fetchCollectionDetail(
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
        _error = friendlyError(e, fallback: 'No se pudo cargar.');
      });
    }
  }

  Widget _stateView(VyroThemeTokens tokens, Widget child) {
    return Stack(
      children: [
        Center(child: child),
        const SafeArea(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(padding: EdgeInsets.all(4), child: BackButton()),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final washDur = tokens.reduceAnimations ? Duration.zero : VyroMotion.slow;

    return Scaffold(
      backgroundColor: tokens.background,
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
              return _stateView(
                tokens,
                Text(
                  'Esta playlist fue eliminada.',
                  style: VyroTypography.bodyMedium.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              );
            }
          }

          if (_loading) {
            return _stateView(
              tokens,
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: tokens.primary),
                  const SizedBox(height: 12),
                  Text(
                    'Cargando contenido...',
                    style: VyroTypography.bodyMedium.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            );
          }

          if (!_isLocal && _error != null && _detail == null) {
            return _stateView(
              tokens,
              Padding(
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
                      style: VyroTypography.bodyMedium.copyWith(
                        color: tokens.textSecondary,
                      ),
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

          final title =
              localPl?.name ??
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
          final thumbUrl =
              localPl?.coverUrl ??
              _detail?.thumbnailUrl ??
              widget.collection?.thumbnailUrl;
          final localArtworkPath = localPl?.coverFilePath;
          final tracks = localPl?.tracks ?? _detail?.tracks ?? const [];
          final isArtist =
              !_isLocal &&
              widget.collection?.type == YtMusicCollectionType.artist;
          final currentPath = playerState.currentTrack?.path;
          final coverSize = min(MediaQuery.sizeOf(context).width - 40, 240.0);

          return VyroTint(
            artworkPath: localArtworkPath,
            thumbnailUrl: thumbUrl,
            builder: (context, tint) {
              final washTop = tint == null
                  ? tokens.background
                  : Color.lerp(tokens.background, tint, 0.18)!;
              Widget phoneLayout() => Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 460,
                    child: AnimatedContainer(
                      duration: washDur,
                      curve: VyroMotion.settle,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [washTop, tokens.background],
                        ),
                      ),
                    ),
                  ),
                  CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      ValueListenableBuilder<bool>(
                        valueListenable: _collapsed,
                        builder: (context, collapsed, _) {
                          return SliverAppBar(
                            pinned: true,
                            elevation: 0,
                            scrolledUnderElevation: 0,
                            backgroundColor: Colors.transparent,
                            surfaceTintColor: Colors.transparent,
                            flexibleSpace: AnimatedOpacity(
                              duration: washDur == Duration.zero
                                  ? Duration.zero
                                  : VyroMotion.base,
                              opacity: collapsed ? 1 : 0,
                              child: ColoredBox(
                                color: Color.lerp(
                                  tokens.background,
                                  tint ?? tokens.background,
                                  0.1,
                                )!,
                              ),
                            ),
                            title: AnimatedOpacity(
                              duration: washDur == Duration.zero
                                  ? Duration.zero
                                  : VyroMotion.base,
                              opacity: collapsed ? 1 : 0,
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: VyroTypography.headingSmall.copyWith(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 17,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: isArtist
                                      ? BorderRadius.circular(coverSize)
                                      : BorderRadius.circular(28),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.35,
                                      ),
                                      blurRadius: 40,
                                      offset: const Offset(0, 18),
                                    ),
                                  ],
                                ),
                                child: VyroArt(
                                  artworkPath: localArtworkPath,
                                  thumbnailUrl: thumbUrl,
                                  size: coverSize,
                                  radius: 28,
                                  circle: isArtist,
                                  fallbackIcon: isArtist
                                      ? Icons.person_rounded
                                      : Icons.album_rounded,
                                ),
                              ),
                              const SizedBox(height: 22),
                              Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: VyroTypography.headingLarge.copyWith(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.8,
                                  height: 1.1,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              if (artistName != null &&
                                  artistName.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                InkWell(
                                  onTap:
                                      artistBrowseId != null &&
                                          artistBrowseId.isNotEmpty
                                      ? () =>
                                            VyroCollectionDetailScreen.openCollection(
                                              context,
                                              YtMusicCollectionItem(
                                                browseId: artistBrowseId,
                                                title: artistName,
                                                type: YtMusicCollectionType
                                                    .artist,
                                              ),
                                            )
                                      : null,
                                  borderRadius: BorderRadius.circular(12),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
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
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: VyroTypography.bodySmall.copyWith(
                                    color: tokens.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              if (tracks.isNotEmpty) ...[
                                const SizedBox(height: 18),
                                Row(
                                  children: [
                                    Semantics(
                                      button: true,
                                      label: 'Reproducir',
                                      child: Tooltip(
                                        message: 'Reproducir',
                                        child: Material(
                                          color: tokens.primary,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: InkWell(
                                            onTap: () => _playAll(tracks),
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
                                    const SizedBox(width: 6),
                                    VyroCollectionActionIcon(
                                      icon: Icons.shuffle_rounded,
                                      tooltip: 'Reproducir al azar',
                                      color: tokens.textPrimary,
                                      onTap: () =>
                                          _playAll(tracks, shuffled: true),
                                    ),
                                    if (tracks.any(
                                      (t) => t.shareableUrl != null,
                                    ))
                                      VyroCollectionActionIcon(
                                        icon:
                                            Icons.download_for_offline_outlined,
                                        tooltip: 'Descargar todo',
                                        color: tokens.textPrimary,
                                        onTap: () => _downloadAllTracks(tracks),
                                      ),
                                    if (!_isLocal)
                                      VyroCollectionActionIcon(
                                        icon: Icons.playlist_add_rounded,
                                        tooltip: 'Guardar como playlist',
                                        color: tokens.textPrimary,
                                        onTap: () => _saveRemoteAsLocalPlaylist(
                                          title,
                                          tracks,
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
                            padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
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
                        SliverList.builder(
                          itemCount: tracks.length,
                          itemBuilder: (ctx, index) {
                            final track = tracks[index];
                            final isActive = currentPath == track.path;
                            return VyroCollectionTrackRow(
                              track: track,
                              tokens: tokens,
                              active: isActive,
                              playing: playerState.isPlaying,
                              canDownload:
                                  !_isLocal && track.shareableUrl != null,
                              removable: _isLocal,
                              onTap: () => context
                                  .read<MusicPlayerCubit>()
                                  .playTrack(track, queue: tracks),
                              onDownload: () => _downloadSingleTrack(track),
                              onTrailing: () {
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
                            );
                          },
                        ),
                      ],
                      if (_detail != null && _detail!.albums.isNotEmpty)
                        VyroCollectionCarouselSliver(
                          title: 'Álbumes',
                          items: _detail!.albums,
                          tokens: tokens,
                        ),
                      if (_detail != null && _detail!.singles.isNotEmpty)
                        VyroCollectionCarouselSliver(
                          title: 'Singles y EPs',
                          items: _detail!.singles,
                          tokens: tokens,
                        ),
                      if (_detail != null && _detail!.related.isNotEmpty)
                        VyroCollectionCarouselSliver(
                          title: 'Relacionados',
                          items: _detail!.related,
                          tokens: tokens,
                        ),
                      const SliverToBoxAdapter(child: SizedBox(height: 32)),
                    ],
                  ),
                ],
              );

              return LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 900 || VyroDevice.isTv) {
                    return _tvScope(
                      context,
                      tokens,
                      _buildDesktop(
                        context,
                        tokens: tokens,
                        tint: tint,
                        playerState: playerState,
                        localPl: localPl,
                        title: title,
                        subtitle: subtitle,
                        artistName: artistName,
                        artistBrowseId: artistBrowseId,
                        thumbUrl: thumbUrl,
                        localArtworkPath: localArtworkPath,
                        tracks: tracks,
                        isArtist: isArtist,
                      ),
                    );
                  }
                  return phoneLayout();
                },
              );
            },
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
}
