import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/vyro_art.dart';
import '../../../../shared/widgets/vyro_focusable.dart';
import '../../../../shared/widgets/vyro_pulse.dart';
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
        context
            .read<MusicPlayerCubit>()
            .removeTrackFromLocalPlaylist(localPl.id, index);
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
      final canDownload = !_isLocal && track.shareableUrl != null;
      PopupMenuItem<String> item(String value, IconData icon, String label) {
        return PopupMenuItem<String>(
          value: value,
          child: Row(
            children: [
              Icon(icon, size: 20, color: tokens.textSecondary),
              const SizedBox(width: 12),
              Text(
                label,
                style: VyroTypography.label.copyWith(
                  color: tokens.textPrimary,
                ),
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
          item(
            'playlist',
            _isLocal
                ? Icons.remove_circle_outline_rounded
                : Icons.playlist_add_rounded,
            _isLocal ? 'Quitar de playlist' : 'Guardar en playlist',
          ),
          if (canDownload)
            item('download', Icons.download_rounded, 'Descargar canción'),
        ],
      );
      if (choice == null || !ctx.mounted) return;
      switch (choice) {
        case 'play':
          ctx.read<MusicPlayerCubit>().playTrack(track, queue: tracks);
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
                  tooltip: 'Volver (Esc)',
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
                  fallbackIcon:
                      isArtist ? Icons.person_rounded : Icons.album_rounded,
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
                    _ActionIcon(
                      icon: Icons.shuffle_rounded,
                      tooltip: 'Reproducir al azar',
                      color: tokens.textPrimary,
                      onTap: () => _playAll(tracks, shuffled: true),
                    ),
                    if (tracks.any((t) => t.shareableUrl != null))
                      _ActionIcon(
                        icon: Icons.download_for_offline_outlined,
                        tooltip: 'Descargar todo',
                        color: tokens.textPrimary,
                        onTap: () => _downloadAllTracks(tracks),
                      ),
                    if (!_isLocal)
                      _ActionIcon(
                        icon: Icons.playlist_add_rounded,
                        tooltip: 'Guardar como playlist',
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
                child: _DesktopTableHeader(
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
                    return _DesktopTrackRow(
                      track: track,
                      tokens: tokens,
                      index: index,
                      active: currentPath == track.path,
                      playing: playing,
                      showAlbum: showAlbum,
                      canDownload: !_isLocal && track.shareableUrl != null,
                      removable: _isLocal,
                      onTap: () => ctx
                          .read<MusicPlayerCubit>()
                          .playTrack(track, queue: tracks),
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
              _CarouselSliver(
                title: 'Álbumes',
                items: _detail!.albums,
                tokens: tokens,
                hPad: 20,
                desktop: true,
              ),
            if (_detail != null && _detail!.singles.isNotEmpty)
              _CarouselSliver(
                title: 'Singles y EPs',
                items: _detail!.singles,
                tokens: tokens,
                hPad: 20,
                desktop: true,
              ),
            if (_detail != null && _detail!.related.isNotEmpty)
              _CarouselSliver(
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

  Widget _stateView(VyroThemeTokens tokens, Widget child) {
    return Stack(
      children: [
        Center(child: child),
        const SafeArea(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: EdgeInsets.all(4),
              child: BackButton(),
            ),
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
                  style: VyroTypography.bodyMedium
                      .copyWith(color: tokens.textSecondary),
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
                    style: VyroTypography.bodyMedium
                        .copyWith(color: tokens.textSecondary),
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
                                      color:
                                          Colors.black.withValues(alpha: 0.35),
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
                                  onTap: artistBrowseId != null &&
                                          artistBrowseId.isNotEmpty
                                      ? () => VyroCollectionDetailScreen
                                          .openCollection(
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
                                          borderRadius:
                                              BorderRadius.circular(20),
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
                                    _ActionIcon(
                                      icon: Icons.shuffle_rounded,
                                      tooltip: 'Reproducir al azar',
                                      color: tokens.textPrimary,
                                      onTap: () =>
                                          _playAll(tracks, shuffled: true),
                                    ),
                                    if (tracks.any(
                                      (t) => t.shareableUrl != null,
                                    ))
                                      _ActionIcon(
                                        icon: Icons
                                            .download_for_offline_outlined,
                                        tooltip: 'Descargar todo',
                                        color: tokens.textPrimary,
                                        onTap: () =>
                                            _downloadAllTracks(tracks),
                                      ),
                                    if (!_isLocal)
                                      _ActionIcon(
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
                            return _TrackRow(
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

class _ActionIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _ActionIcon({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
      icon: Icon(icon, size: 26, color: color),
    );
  }
}

class _TrackRow extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final bool active;
  final bool playing;
  final bool canDownload;
  final bool removable;
  final VoidCallback onTap;
  final VoidCallback onDownload;
  final VoidCallback onTrailing;

  const _TrackRow({
    required this.track,
    required this.tokens,
    required this.active,
    required this.playing,
    required this.canDownload,
    required this.removable,
    required this.onTap,
    required this.onDownload,
    required this.onTrailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 0, 7),
          child: Row(
            children: [
              VyroArt(
                artworkPath: track.artworkPath,
                thumbnailUrl: track.thumbnailUrl,
                size: 52,
                radius: 16,
                fallbackIcon: Icons.music_note_rounded,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyroTypography.label.copyWith(
                        fontSize: 15,
                        color: active ? tokens.primary : tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (active) ...[
                          VyroPulseGlyph(
                            active: playing,
                            size: 14,
                            color: tokens.primary,
                          ),
                          const SizedBox(width: 6),
                        ],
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
              if (track.durationMs > 0)
                Text(
                  Formatters.formatDuration(track.duration),
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary.withValues(alpha: 0.75),
                    fontSize: 12,
                  ),
                ),
              if (canDownload)
                IconButton(
                  tooltip: 'Descargar canción',
                  onPressed: onDownload,
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: Icon(
                    Icons.download_rounded,
                    size: 22,
                    color: tokens.textSecondary,
                  ),
                ),
              IconButton(
                tooltip: removable ? 'Quitar de playlist' : 'Guardar en playlist',
                onPressed: onTrailing,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: Icon(
                  removable
                      ? Icons.remove_circle_outline_rounded
                      : Icons.playlist_add_rounded,
                  size: 22,
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopTableHeader extends StatelessWidget {
  final VyroThemeTokens tokens;
  final bool showAlbum;

  const _DesktopTableHeader({required this.tokens, required this.showAlbum});

  @override
  Widget build(BuildContext context) {
    final style = VyroTypography.bodySmall.copyWith(
      color: tokens.textSecondary.withValues(alpha: 0.7),
      fontSize: 12,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 40, 4),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text('#', textAlign: TextAlign.center, style: style),
          ),
          const SizedBox(width: 54),
          Expanded(flex: 5, child: Text('Título', style: style)),
          if (showAlbum) Expanded(flex: 3, child: Text('Álbum', style: style)),
          SizedBox(
            width: 64,
            child: Align(
              alignment: Alignment.centerRight,
              child: Icon(
                Icons.schedule_rounded,
                size: 15,
                color: tokens.textSecondary.withValues(alpha: 0.7),
              ),
            ),
          ),
          const SizedBox(width: 88),
        ],
      ),
    );
  }
}

class _DesktopTrackRow extends StatefulWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final int index;
  final bool active;
  final bool playing;
  final bool showAlbum;
  final bool canDownload;
  final bool removable;
  final VoidCallback onTap;
  final VoidCallback onDownload;
  final VoidCallback onTrailing;
  final ValueChanged<Offset> onContext;

  const _DesktopTrackRow({
    required this.track,
    required this.tokens,
    required this.index,
    required this.active,
    required this.playing,
    required this.showAlbum,
    required this.canDownload,
    required this.removable,
    required this.onTap,
    required this.onDownload,
    required this.onTrailing,
    required this.onContext,
  });

  @override
  State<_DesktopTrackRow> createState() => _DesktopTrackRowState();
}

class _DesktopTrackRowState extends State<_DesktopTrackRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final tokens = widget.tokens;
    final active = widget.active;
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    final album = track.album?.trim() ?? '';

    final Widget lead;
    if (active) {
      lead = VyroPulseGlyph(
        active: widget.playing,
        size: 16,
        color: tokens.primary,
      );
    } else if (_hover) {
      lead = Icon(
        Icons.play_arrow_rounded,
        size: 22,
        color: tokens.textPrimary,
      );
    } else {
      lead = Text(
        '${widget.index + 1}',
        style: VyroTypography.bodySmall.copyWith(
          color: tokens.textSecondary,
          fontSize: 13,
        ),
      );
    }

    final tv = VyroDevice.isTv;
    Widget row = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapDown: (d) => widget.onContext(d.globalPosition),
        child: Material(
          color: _hover
              ? tokens.surface
              : (active
                  ? tokens.primary.withValues(alpha: 0.06)
                  : Colors.transparent),
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            canRequestFocus: !tv,
            mouseCursor: SystemMouseCursors.click,
            hoverColor: Colors.transparent,
            focusColor: tokens.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 7, 0, 7),
              child: Row(
                children: [
                  SizedBox(width: 40, child: Center(child: lead)),
                  VyroArt(
                    artworkPath: track.artworkPath,
                    thumbnailUrl: track.thumbnailUrl,
                    size: 40,
                    radius: 12,
                    fallbackIcon: Icons.music_note_rounded,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.label.copyWith(
                            fontSize: 14,
                            color:
                                active ? tokens.primary : tokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.displayArtist,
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
                  if (widget.showAlbum)
                    Expanded(
                      flex: 3,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Text(
                          album,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  SizedBox(
                    width: 64,
                    child: Text(
                      track.durationMs > 0
                          ? Formatters.formatDuration(track.duration)
                          : '',
                      textAlign: TextAlign.right,
                      style: VyroTypography.bodySmall.copyWith(
                        color: tokens.textSecondary.withValues(alpha: 0.85),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 88,
                    child: AnimatedOpacity(
                      duration: dur,
                      opacity: (_hover || active || tv) ? 1 : 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (widget.canDownload)
                            IconButton(
                              tooltip: 'Descargar canción',
                              onPressed: widget.onDownload,
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              icon: Icon(
                                Icons.download_rounded,
                                size: 20,
                                color: tokens.textSecondary,
                              ),
                            ),
                          IconButton(
                            tooltip: widget.removable
                                ? 'Quitar de playlist'
                                : 'Guardar en playlist',
                            onPressed: widget.onTrailing,
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            icon: Icon(
                              widget.removable
                                  ? Icons.remove_circle_outline_rounded
                                  : Icons.playlist_add_rounded,
                              size: 20,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (tv) {
      row = VyroFocusable(
        onTap: widget.onTap,
        onLongPress: () {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null) return;
          widget.onContext(
            box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2)),
          );
        },
        borderRadius: 14,
        focusScale: 1.01,
        ringWidth: 2,
        child: row,
      );
    }
    return row;
  }
}

class _CarouselSliver extends StatelessWidget {
  final String title;
  final List<YtMusicCollectionItem> items;
  final VyroThemeTokens tokens;
  final double hPad;
  final bool desktop;

  const _CarouselSliver({
    required this.title,
    required this.items,
    required this.tokens,
    this.hPad = 20,
    this.desktop = false,
  });

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 12),
            child: Text(
              title,
              style: VyroTypography.headingSmall.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 20,
              ),
            ),
          ),
          _CarouselList(
            items: items,
            tokens: tokens,
            hPad: hPad,
            desktop: desktop,
          ),
        ],
      ),
    );
  }
}

class _CarouselList extends StatefulWidget {
  final List<YtMusicCollectionItem> items;
  final VyroThemeTokens tokens;
  final double hPad;
  final bool desktop;

  const _CarouselList({
    required this.items,
    required this.tokens,
    required this.hPad,
    required this.desktop,
  });

  @override
  State<_CarouselList> createState() => _CarouselListState();
}

class _CarouselListState extends State<_CarouselList> {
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
      duration:
          widget.tokens.reduceAnimations ? Duration.zero : VyroMotion.base,
      curve: VyroMotion.settle,
    );
  }

  Widget _arrow(IconData icon, String tooltip, VoidCallback onTap) {
    final tokens = widget.tokens;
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

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final desktop = widget.desktop;
    final canScroll = _controller.hasClients &&
        _controller.position.hasContentDimensions &&
        _controller.position.maxScrollExtent > 0;
    final showLeft = desktop && _hover && canScroll && _controller.offset > 4;
    final showRight = desktop &&
        _hover &&
        canScroll &&
        _controller.offset < _controller.position.maxScrollExtent - 4;
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;

    return MouseRegion(
      onEnter: desktop ? (_) => setState(() => _hover = true) : null,
      onExit: desktop ? (_) => setState(() => _hover = false) : null,
      child: SizedBox(
        height: 196,
        child: Stack(
          children: [
            ListView.separated(
              controller: _controller,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: widget.hPad),
              itemCount: widget.items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (ctx, i) {
                final item = widget.items[i];
                final isArtist = item.type == YtMusicCollectionType.artist;
                return _CarouselCard(
                  item: item,
                  tokens: tokens,
                  isArtist: isArtist,
                  dur: dur,
                );
              },
            ),
            if (showLeft)
              Positioned(
                left: 8,
                top: 46,
                child: _arrow(
                  Icons.chevron_left_rounded,
                  'Anterior',
                  () => _scrollBy(-420),
                ),
              ),
            if (showRight)
              Positioned(
                right: 8,
                top: 46,
                child: _arrow(
                  Icons.chevron_right_rounded,
                  'Siguiente',
                  () => _scrollBy(420),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CarouselCard extends StatefulWidget {
  final YtMusicCollectionItem item;
  final VyroThemeTokens tokens;
  final bool isArtist;
  final Duration dur;

  const _CarouselCard({
    required this.item,
    required this.tokens,
    required this.isArtist,
    required this.dur,
  });

  @override
  State<_CarouselCard> createState() => _CarouselCardState();
}

class _CarouselCardState extends State<_CarouselCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final tokens = widget.tokens;
    final isArtist = widget.isArtist;

    Widget card = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => VyroCollectionDetailScreen.openCollection(context, item),
        child: SizedBox(
          width: 136,
          child: Column(
            crossAxisAlignment:
                isArtist ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              AnimatedScale(
                scale: _hover ? 1.03 : 1,
                duration: widget.dur,
                curve: VyroMotion.settle,
                child: VyroArt(
                  thumbnailUrl: item.thumbnailUrl,
                  size: 136,
                  radius: 22,
                  circle: isArtist,
                  fallbackIcon:
                      isArtist ? Icons.person_rounded : Icons.album_rounded,
                ),
              ),
              const SizedBox(height: 8),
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
      ),
    );
    if (VyroDevice.isTv) {
      card = VyroFocusable(
        onTap: () => VyroCollectionDetailScreen.openCollection(context, item),
        borderRadius: 24,
        focusScale: 1.04,
        child: card,
      );
    }
    return card;
  }
}
