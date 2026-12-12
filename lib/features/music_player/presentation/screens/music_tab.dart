import 'dart:async';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_art.dart';
import '../../../../shared/widgets/vyro_editorial_tabs.dart';
import '../../../../shared/widgets/vyro_focusable.dart';
import '../../../../shared/widgets/vyro_pulse.dart';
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

/// Which half of the music experience a [MusicTab] shows.
enum VyroMusicSection {
  /// Search, shelves, results and categories.
  discover,

  /// Favorites, playlists and recents.
  collection,
}

enum _CollectionPane { favorites, playlists, recents }

/// Height of one track row. Also used as the grid extent on wide screens.
const double _kRowExtent = 68;

/// Space reserved at the end of every scroll for the floating dock.
const double _kDockSpace = 160;

/// Content width from which the desktop composition replaces the phone one.
const double _kDesktopBreakpoint = 700;

/// Content width from which track lists become a table (title / artist / album).
const double _kTableBreakpoint = 1000;

/// Height of one row of the desktop track table.
const double _kTableRowExtent = 60;

/// Horizontal page padding on desktop.
const double _kDesktopPad = 40;

/// Bottom space at the end of a scroll: the dock only exists below 840px.
double _dockSpace(BuildContext context) =>
    VyroDevice.isTv || MediaQuery.sizeOf(context).width >= 840
    ? 32
    : _kDockSpace;

/// Height of the horizontal chip rows (taller on TV for the focus ring).
double get _chipRowHeight => VyroDevice.isTv ? 56 : 40;

/// Mouse-drag scrolling and no overscroll glow for desktop carousels.
class _DesktopScrollBehavior extends MaterialScrollBehavior {
  const _DesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

/// VYRO music experience.
/// - [VyroMusicSection.discover]: editorial header, search with song
///   recognition, hero of the last track, mixed-shape shelves and results.
/// - [VyroMusicSection.collection]: favorites, playlists and recents.
class MusicTab extends StatefulWidget {
  final VoidCallback onGoToDownloads;
  final VoidCallback? onGoToLibrary;
  final VoidCallback onListenMusic;
  final VyroMusicSection section;

  const MusicTab({
    super.key,
    required this.onGoToDownloads,
    this.onGoToLibrary,
    required this.onListenMusic,
    this.section = VyroMusicSection.discover,
  });

  @override
  State<MusicTab> createState() => _MusicTabState();
}

class _MusicTabState extends State<MusicTab> {
  _CollectionPane _pane = _CollectionPane.favorites;
  final TextEditingController _onlineSearchController = TextEditingController();
  final TextEditingController _favSearchController = TextEditingController();
  Timer? _searchDebounce;
  String _favQuery = '';

  /// Width given to this tab by the last layout pass.
  double _layoutWidth = 0;
  bool get _isDesktop => VyroDevice.isTv || _layoutWidth >= _kDesktopBreakpoint;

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

  Duration _dur(VyroThemeTokens tokens, Duration d) =>
      tokens.reduceAnimations ? Duration.zero : d;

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

  void _downloadTrackPermanently(BuildContext context, VyroAudioTrack track) {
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
          style: VyroTypography.headingSmall.copyWith(
            color: tokens.textPrimary,
          ),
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
          style: VyroTypography.headingSmall.copyWith(
            color: tokens.textPrimary,
          ),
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
      constraints: _isDesktop ? const BoxConstraints(maxWidth: 520) : null,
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
                autofocus: VyroDevice.isTv,
                leading: Icon(Icons.radio_rounded, color: tokens.primary),
                title: Text(
                  'Iniciar radio similar',
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                  ),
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
                leading: Icon(
                  Icons.playlist_play_rounded,
                  color: tokens.primary,
                ),
                title: Text(
                  'Reproducir siguiente',
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  cubit.playNextInQueue(track);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.queue_music_rounded,
                  color: tokens.textPrimary,
                ),
                title: Text(
                  'Añadir a la cola',
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  cubit.addToQueue(track);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.playlist_add_rounded,
                  color: tokens.primary,
                ),
                title: Text(
                  'Guardar en playlist',
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                  ),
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
                    style: VyroTypography.label.copyWith(
                      color: tokens.textPrimary,
                    ),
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

  // ---------------------------------------------------------------------------
  // Shell
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return _tvScope(
      context,
      tokens,
      BlocListener<DownloadBloc, DownloadState>(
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
              prev.libraryTracks != curr.libraryTracks ||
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
            return LayoutBuilder(
              builder: (context, constraints) {
                _layoutWidth = constraints.hasBoundedWidth
                    ? constraints.maxWidth
                    : MediaQuery.sizeOf(context).width;
                final view = switch (widget.section) {
                  VyroMusicSection.discover => _buildDiscover(
                    context,
                    tokens,
                    playerState,
                  ),
                  VyroMusicSection.collection => _buildCollection(
                    context,
                    tokens,
                    playerState,
                  ),
                };
                if (!_isDesktop) return view;
                return ScrollConfiguration(
                  behavior: const _DesktopScrollBehavior(),
                  child: view,
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// TV only: ten-foot text (+15%), visible focus on icon buttons / inkwells.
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

  /// TV only: gives a custom tappable D-pad focus + ring. Passthrough elsewhere.
  Widget _tvFocusable({
    required Widget child,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    bool autofocus = false,
    double radius = 14,
    double scale = 1.03,
  }) {
    if (!VyroDevice.isTv) return child;
    return VyroFocusable(
      onTap: onTap,
      onLongPress: onLongPress,
      autofocus: autofocus,
      borderRadius: radius,
      focusScale: scale,
      child: child,
    );
  }

  Widget _buildErrorBanner(
    VyroThemeTokens tokens,
    MusicPlayerState state, {
    double horizontal = 20,
  }) {
    final msg = state.errorMessage;
    if (msg == null || msg.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.error.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 20, color: tokens.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                msg,
                style: VyroTypography.bodySmall.copyWith(color: tokens.error),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Soft tonal pill field. No border; the tone is the container.
  Widget _buildPill({
    required VyroThemeTokens tokens,
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
    required bool showClear,
    required VoidCallback onClear,
    ValueChanged<String>? onSubmitted,
    VoidCallback? onTap,
    Widget? trailing,
    IconData icon = Icons.search_rounded,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(20, 4, 20, 12),
  }) {
    Widget field = Container(
      height: 56,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          const SizedBox(width: 18),
          Icon(icon, size: 22, color: tokens.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              textInputAction: TextInputAction.search,
              onTap: onTap,
              onSubmitted: onSubmitted,
              onChanged: onChanged,
              cursorColor: tokens.primary,
              style: VyroTypography.bodyMedium.copyWith(
                color: tokens.textPrimary,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: VyroTypography.bodyMedium.copyWith(
                  color: tokens.textSecondary.withValues(alpha: 0.8),
                  fontSize: 15,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isCollapsed: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
          if (showClear)
            IconButton(
              onPressed: onClear,
              tooltip: 'Borrar',
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              padding: EdgeInsets.zero,
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: tokens.textSecondary,
              ),
            ),
          trailing ?? const SizedBox(width: 12),
        ],
      ),
    );
    if (VyroDevice.isTv) {
      field = _TvFocusRing(tokens: tokens, radius: 28, child: field);
    }
    return Padding(padding: padding, child: field);
  }

  Widget _buildListenButton(VyroThemeTokens tokens) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: 'Reconocer canción',
        child: Material(
          color: tokens.primary,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onListenMusic,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(Icons.mic_rounded, size: 22, color: tokens.onPrimary),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Discover
  // ---------------------------------------------------------------------------

  Widget _buildDiscover(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final hasSearchQuery =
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
    final hp = desktop ? _kDesktopPad : 20.0;

    void clearSearch() {
      _searchDebounce?.cancel();
      _onlineSearchController.clear();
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
      padding: const EdgeInsets.fromLTRB(_kDesktopPad, 32, _kDesktopPad, 18),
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
            height: _chipRowHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: hp),
              itemCount: YtMusicSearchFilter.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final filter = YtMusicSearchFilter.values[i];
                return _VyroChip(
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
          child: state.isSearchingOnline
              ? _PulseLoader(tokens: tokens, label: 'Buscando música')
              : (!hasSearchQuery)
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
        padding: EdgeInsets.fromLTRB(0, 2, 0, _dockSpace(context)),
        children: [
          // Moods: quiet tonal chips that start a search.
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: YtMusicService.quickCategories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, index) {
                final category = YtMusicService.quickCategories[index];
                return _VyroChip(
                  label: category.label,
                  active: false,
                  tokens: tokens,
                  onTap: () {
                    _searchDebounce?.cancel();
                    _onlineSearchController.text = category.searchQuery;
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
              height: _CoverCard.heightFor(84, hasSubtitle: false),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: discs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 16),
                itemBuilder: (_, i) {
                  final track = discs[i];
                  return _CoverCard(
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
              child: _PulseLoader(
                tokens: tokens,
                label: 'Preparando música para ti',
              ),
            )
          else if (state.discoveryShelves.isEmpty)
            _buildFeedEmpty(context, tokens, cubit)
          else
            ..._buildShelves(context, tokens, state),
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
      padding: EdgeInsets.fromLTRB(0, 0, 0, _dockSpace(context)),
      children: [
        SizedBox(
          height: _chipRowHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: _kDesktopPad),
            itemCount: YtMusicService.quickCategories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, index) {
              final category = YtMusicService.quickCategories[index];
              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: _VyroChip(
                  label: category.label,
                  active: false,
                  autofocus: VyroDevice.isTv && index == 0 && heroTrack == null,
                  tokens: tokens,
                  onTap: () {
                    _searchDebounce?.cancel();
                    _onlineSearchController.text = category.searchQuery;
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
            child: _PulseLoader(
              tokens: tokens,
              label: 'Preparando música para ti',
            ),
          )
        else if (state.discoveryShelves.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _buildFeedEmpty(context, tokens, cubit),
          )
        else
          ..._buildShelvesDesktop(context, tokens, state),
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

  /// Two columns: the hero (big art + controls) and a "Volver a escuchar" grid.
  Widget _buildHeroDesktop(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
    VyroAudioTrack track,
    List<VyroAudioTrack> recents,
    List<VyroAudioTrack> discs,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final isCurrent = state.currentTrack?.path == track.path;
    final playing = isCurrent && state.isPlaying;

    void onPlay() {
      if (isCurrent) {
        cubit.togglePlayPause();
      } else {
        cubit.playTrack(track, queue: recents);
      }
    }

    final caption = playing
        ? 'Sonando ahora'
        : (isCurrent ? 'En pausa' : 'Retoma donde lo dejaste');
    final action = playing ? 'Pausar' : (isCurrent ? 'Reanudar' : 'Escuchar');

    return VyroTint(
      artworkPath: track.artworkPath,
      thumbnailUrl: track.thumbnailUrl,
      builder: (context, tint) {
        final wash = tint == null
            ? tokens.surface
            : Color.lerp(tokens.surface, tint, 0.16)!;

        Widget info() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (isCurrent) ...[
                  VyroPulseGlyph(
                    active: playing,
                    size: 14,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.bodySmall.copyWith(
                      color: isCurrent ? tokens.primary : tokens.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              track.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.headingMedium.copyWith(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                height: 1.12,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              track.displayArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.bodySmall.copyWith(
                fontSize: 14,
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: 22),
            BlocSelector<MusicPlayerCubit, MusicPlayerState, double>(
              selector: (s) =>
                  s.currentTrack?.path == track.path ? s.progress : 0.0,
              builder: (context, progress) => VyroWaveform(
                seed: track.path,
                progress: progress,
                height: 40,
                barWidth: 3,
                gap: 3,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                _tvFocusable(
                  autofocus: true,
                  radius: playing ? 18 : 28,
                  scale: 1.08,
                  onTap: onPlay,
                  child: Semantics(
                    button: true,
                    label: action,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: onPlay,
                        child: AnimatedContainer(
                          duration: _dur(tokens, VyroMotion.base),
                          curve: VyroMotion.snap,
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: tokens.primary,
                            borderRadius: BorderRadius.circular(
                              playing ? 18 : 28,
                            ),
                          ),
                          child: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 30,
                            color: tokens.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    action,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () =>
                      _showTrackContextMenu(context, tokens, track),
                  tooltip: 'Más opciones',
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        );

        final left = AnimatedContainer(
          duration: _dur(tokens, VyroMotion.slow),
          curve: VyroMotion.settle,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: wash,
            borderRadius: BorderRadius.circular(28),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              final inner = c.maxWidth;
              final sideBySide = inner >= 560;
              final artSize = sideBySide || inner >= 280 ? 280.0 : inner;
              final art = _tvFocusable(
                radius: 24,
                scale: 1.03,
                onTap: onPlay,
                onLongPress: () =>
                    _showTrackContextMenu(context, tokens, track),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: onPlay,
                    onSecondaryTapDown: (_) =>
                        _showTrackContextMenu(context, tokens, track),
                    child: VyroArt(
                      artworkPath: track.artworkPath,
                      thumbnailUrl: track.thumbnailUrl,
                      size: artSize,
                      radius: 24,
                      fallbackIcon: Icons.music_note_rounded,
                    ),
                  ),
                ),
              );
              if (sideBySide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    art,
                    const SizedBox(width: 28),
                    Expanded(child: info()),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [art, const SizedBox(height: 22), info()],
              );
            },
          ),
        );

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: _kDesktopPad),
          child: discs.isEmpty
              ? left
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 32),
                    Expanded(
                      child: _buildRecentsGrid(
                        context,
                        tokens,
                        state,
                        discs,
                        recents,
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildRecentsGrid(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
    List<VyroAudioTrack> discs,
    List<VyroAudioTrack> recents,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Volver a escuchar',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: VyroTypography.headingMedium.copyWith(
            fontSize: 21,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: tokens.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 520 ? 3 : 2;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 8,
                mainAxisSpacing: 4,
                mainAxisExtent: _kRowExtent,
              ),
              itemCount: discs.length,
              itemBuilder: (_, i) {
                final t = discs[i];
                final active = state.currentTrack?.path == t.path;
                return _VyroTrackRow(
                  key: ValueKey('recent_${t.path}'),
                  track: t,
                  compact: true,
                  artSize: 56,
                  isActive: active,
                  isPlaying: active && state.isPlaying,
                  isFavorite: state.favoritePaths.contains(t.path),
                  tokens: tokens,
                  onTap: () => cubit.playTrack(t, queue: recents),
                  onFavoriteToggle: () => cubit.toggleFavorite(t.path),
                  onLongPress: () => _showTrackContextMenu(context, tokens, t),
                );
              },
            );
          },
        ),
      ],
    );
  }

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
      return _DesktopCarousel(
        tokens: tokens,
        height: _CoverCard.heightFor(size, hasSubtitle: true),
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
        _sectionTitle(tokens, shelf.title, top: 36, horizontal: _kDesktopPad),
      );

      if (shelf.collections.isNotEmpty) {
        final allArtists = shelf.collections.every(
          (c) => c.type == YtMusicCollectionType.artist,
        );
        final double size = isHeroShelf ? 200 : (allArtists ? 160 : 184);
        out.add(
          _DesktopCarousel(
            tokens: tokens,
            height: _CoverCard.heightFor(size, hasSubtitle: true),
            itemWidth: size,
            gap: 20,
            arrowTop: size / 2 - 20,
            itemCount: shelf.collections.length,
            itemBuilder: (_, i) {
              final col = shelf.collections[i];
              final isArtist = col.type == YtMusicCollectionType.artist;
              return _CoverCard(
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
            _DesktopCarousel(
              tokens: tokens,
              height: _kRowExtent * perStack,
              itemWidth: 340,
              gap: 16,
              arrowTop: _kRowExtent * perStack / 2 - 20,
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
                          height: _kRowExtent,
                          child: _VyroTrackRow(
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
              'Revisa tu conexión y reintenta. También puedes buscar una canción arriba o escuchar lo que ya guardaste.',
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
                _TonalAction(
                  tokens: tokens,
                  icon: Icons.refresh_rounded,
                  label: 'Reintentar',
                  filled: true,
                  autofocus: VyroDevice.isTv,
                  onTap: () => cubit.loadDiscoveryFeed(forceRefresh: true),
                ),
                if (widget.onGoToLibrary != null)
                  _TonalAction(
                    tokens: tokens,
                    icon: Icons.folder_outlined,
                    label: 'Abrir offline',
                    onTap: widget.onGoToLibrary!,
                  ),
                if (!VyroDevice.isTv)
                  _TonalAction(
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

  Widget _buildHero(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
    VyroAudioTrack track,
    List<VyroAudioTrack> recents,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final isCurrent = state.currentTrack?.path == track.path;
    final playing = isCurrent && state.isPlaying;

    void onPlay() {
      if (isCurrent) {
        cubit.togglePlayPause();
      } else {
        cubit.playTrack(track, queue: recents);
      }
    }

    final caption = playing
        ? 'Sonando ahora'
        : (isCurrent ? 'En pausa' : 'Retoma donde lo dejaste');
    final action = playing ? 'Pausar' : (isCurrent ? 'Reanudar' : 'Escuchar');

    return VyroTint(
      artworkPath: track.artworkPath,
      thumbnailUrl: track.thumbnailUrl,
      builder: (context, tint) {
        final wash = tint == null
            ? tokens.surface
            : Color.lerp(tokens.surface, tint, 0.16)!;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: AnimatedContainer(
            duration: _dur(tokens, VyroMotion.slow),
            curve: VyroMotion.settle,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: wash,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: onPlay,
                      child: VyroArt(
                        artworkPath: track.artworkPath,
                        thumbnailUrl: track.thumbnailUrl,
                        size: 116,
                        radius: 22,
                        fallbackIcon: Icons.music_note_rounded,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (isCurrent) ...[
                                  VyroPulseGlyph(
                                    active: playing,
                                    size: 14,
                                    color: tokens.primary,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child: Text(
                                    caption,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: VyroTypography.bodySmall.copyWith(
                                      color: isCurrent
                                          ? tokens.primary
                                          : tokens.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              track.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: VyroTypography.headingMedium.copyWith(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                                height: 1.15,
                                color: tokens.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              track.displayArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: VyroTypography.bodySmall.copyWith(
                                fontSize: 13,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                BlocSelector<MusicPlayerCubit, MusicPlayerState, double>(
                  selector: (s) =>
                      s.currentTrack?.path == track.path ? s.progress : 0.0,
                  builder: (context, progress) => VyroWaveform(
                    seed: track.path,
                    progress: progress,
                    height: 36,
                    barWidth: 3,
                    gap: 3,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Semantics(
                      button: true,
                      label: action,
                      child: GestureDetector(
                        onTap: onPlay,
                        child: AnimatedContainer(
                          duration: _dur(tokens, VyroMotion.base),
                          curve: VyroMotion.snap,
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: tokens.primary,
                            borderRadius: BorderRadius.circular(
                              playing ? 18 : 28,
                            ),
                          ),
                          child: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 30,
                            color: tokens.onPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        action,
                        style: VyroTypography.label.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          _showTrackContextMenu(context, tokens, track),
                      tooltip: 'Más opciones',
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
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
            height: _CoverCard.heightFor(size, hasSubtitle: true),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: shelf.collections.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (_, i) {
                final col = shelf.collections[i];
                final isArtist = col.type == YtMusicCollectionType.artist;
                return _CoverCard(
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
              height: _CoverCard.heightFor(168, hasSubtitle: true),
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
              height: _CoverCard.heightFor(132, hasSubtitle: true),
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
    return _CoverCard(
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
      height: _kRowExtent * perStack,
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
                    height: _kRowExtent,
                    child: _VyroTrackRow(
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

  Widget _buildSearchResultsList(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final cols = state.exploreCollections;
    final tracks = state.exploreTracks;

    if (cols.isEmpty && tracks.isEmpty) {
      return _EmptyNote(
        tokens: tokens,
        icon: Icons.search_off_rounded,
        title: 'Sin resultados para "${state.exploreQuery}"',
        body: 'Prueba con otra palabra o cambia el filtro.',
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
          final perRow = _isDesktop && _layoutWidth < _kTableBreakpoint
              ? (_layoutWidth / 356).floor().clamp(1, 8)
              : 1;
          final firstIdx = ((metrics.pixels / _kRowExtent).floor() * perRow)
              .clamp(0, tracks.length - 1);
          final endIdx = (firstIdx + 5).clamp(0, tracks.length);
          cubit.warmVisibleExploreTracks(tracks.sublist(firstIdx, endIdx));
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= _kDesktopBreakpoint;
          final hp = isWide ? _kDesktopPad : 12.0;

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

          Widget buildColRow(int idx) => _CollectionRowTile(
            item: cols[idx],
            tokens: tokens,
            onTap: () =>
                VyroCollectionDetailScreen.openCollection(context, cols[idx]),
          );

          const gridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 340,
            crossAxisSpacing: 16,
            mainAxisExtent: _kRowExtent,
          );

          return CustomScrollView(
            slivers: [
              if (cols.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hp, 0, hp, 8),
                  sliver: isWide
                      ? SliverGrid(
                          delegate: SliverChildBuilderDelegate(
                            (_, idx) => buildColRow(idx),
                            childCount: cols.length,
                          ),
                          gridDelegate: gridDelegate,
                        )
                      : SliverFixedExtentList(
                          itemExtent: _kRowExtent,
                          delegate: SliverChildBuilderDelegate(
                            (_, idx) => buildColRow(idx),
                            childCount: cols.length,
                          ),
                        ),
                ),
              if (tracks.isNotEmpty && isWide)
                ..._desktopTrackSlivers(
                  context: context,
                  tokens: tokens,
                  state: state,
                  tracks: tracks,
                  keyPrefix: 'ytm_',
                  width: constraints.maxWidth,
                  onPlay: (t) => cubit.playFromSearch(t, searchResults: tracks),
                  canDownload: (t) => t.shareableUrl != null,
                )
              else if (tracks.isNotEmpty)
                // Narrow only: the wide case is handled by the branch above.
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  sliver: SliverFixedExtentList(
                    itemExtent: _kRowExtent,
                    delegate: SliverChildBuilderDelegate(
                      (_, idx) => buildTrackRow(idx),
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
                            child: _TonalAction(
                              tokens: tokens,
                              icon: Icons.expand_more_rounded,
                              label: 'Cargar más',
                              onTap: cubit.loadMoreOnlineMusic,
                            ),
                          ),
                        ),
                ),
              SliverToBoxAdapter(child: SizedBox(height: _dockSpace(context))),
            ],
          );
        },
      ),
    );
  }

  /// Desktop track listing: a table (title / artist / album / duration) from
  /// 1000px, otherwise a multi-column grid of rows with 56px art.
  List<Widget> _desktopTrackSlivers({
    required BuildContext context,
    required VyroThemeTokens tokens,
    required MusicPlayerState state,
    required List<VyroAudioTrack> tracks,
    required String keyPrefix,
    required double width,
    required void Function(VyroAudioTrack track) onPlay,
    required bool Function(VyroAudioTrack track) canDownload,
    bool autofocusFirst = false,
  }) {
    final cubit = context.read<MusicPlayerCubit>();
    final table = width >= _kTableBreakpoint;

    Widget row(int i) {
      final track = tracks[i];
      final isActive = state.currentTrack?.path == track.path;
      final isPlaying = isActive && state.isPlaying;
      final isFav = state.favoritePaths.contains(track.path);
      void download() => _downloadTrackPermanently(context, track);
      void menu() => _showTrackContextMenu(context, tokens, track);
      final focusFirst = autofocusFirst && VyroDevice.isTv && i == 0;
      return RepaintBoundary(
        child: table
            ? _TrackTableRow(
                key: ValueKey('$keyPrefix${track.path}'),
                autofocus: focusFirst,
                track: track,
                isActive: isActive,
                isPlaying: isPlaying,
                isFavorite: isFav,
                tokens: tokens,
                onTap: () => onPlay(track),
                onFavoriteToggle: () => cubit.toggleFavorite(track.path),
                onDownloadTap: canDownload(track) ? download : null,
                onLongPress: menu,
              )
            : _VyroTrackRow(
                key: ValueKey('$keyPrefix${track.path}'),
                autofocus: focusFirst,
                track: track,
                artSize: 56,
                isActive: isActive,
                isPlaying: isPlaying,
                isFavorite: isFav,
                tokens: tokens,
                onTap: () => onPlay(track),
                onFavoriteToggle: () => cubit.toggleFavorite(track.path),
                onDownloadTap: canDownload(track) ? download : null,
                onLongPress: menu,
              ),
      );
    }

    if (table) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(_kDesktopPad, 4, _kDesktopPad, 4),
          sliver: SliverToBoxAdapter(child: _TrackTableHeader(tokens: tokens)),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(_kDesktopPad, 0, _kDesktopPad, 12),
          sliver: SliverFixedExtentList(
            itemExtent: _kTableRowExtent,
            delegate: SliverChildBuilderDelegate(
              (_, i) => row(i),
              childCount: tracks.length,
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(_kDesktopPad, 0, _kDesktopPad, 12),
        sliver: SliverGrid(
          delegate: SliverChildBuilderDelegate(
            (_, i) => row(i),
            childCount: tracks.length,
          ),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 340,
            crossAxisSpacing: 16,
            mainAxisExtent: _kRowExtent,
          ),
        ),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Collection
  // ---------------------------------------------------------------------------

  Widget _buildCollection(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    const panes = _CollectionPane.values;
    final content = switch (_pane) {
      _CollectionPane.favorites => _buildFavoritesTab(context, tokens, state),
      _CollectionPane.playlists => _buildPlaylistsTab(context, tokens, state),
      _CollectionPane.recents => _buildRecentsTab(context, tokens, state),
    };

    final desktop = _isDesktop;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        VyroEditorialTabs(
          labels: const ['Favoritos', 'Playlists', 'Recientes'],
          index: panes.indexOf(_pane),
          padding: desktop
              ? const EdgeInsets.fromLTRB(_kDesktopPad, 32, _kDesktopPad, 16)
              : const EdgeInsets.fromLTRB(20, 10, 20, 10),
          onChanged: (i) => setState(() => _pane = panes[i]),
        ),
        _buildErrorBanner(
          tokens,
          state,
          horizontal: desktop ? _kDesktopPad : 20,
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: _dur(tokens, VyroMotion.fast),
            switchInCurve: VyroMotion.settle,
            child: KeyedSubtree(key: ValueKey(_pane), child: content),
          ),
        ),
      ],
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

    final desktop = _isDesktop;
    void clearFavSearch() {
      _favSearchController.clear();
      setState(() => _favQuery = '');
    }

    return Column(
      children: [
        if (allFavs.isNotEmpty && desktop)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              _kDesktopPad,
              0,
              _kDesktopPad,
              16,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: _buildPill(
                  tokens: tokens,
                  controller: _favSearchController,
                  hint: 'Buscar en favoritos',
                  onChanged: (v) => setState(() => _favQuery = v),
                  showClear: _favQuery.isNotEmpty,
                  onClear: clearFavSearch,
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
          )
        else if (allFavs.isNotEmpty)
          _buildPill(
            tokens: tokens,
            controller: _favSearchController,
            hint: 'Buscar en favoritos',
            onChanged: (v) => setState(() => _favQuery = v),
            showClear: _favQuery.isNotEmpty,
            onClear: clearFavSearch,
          ),
        Expanded(
          child: filtered.isEmpty
              ? _EmptyNote(
                  tokens: tokens,
                  icon: Icons.favorite_border_rounded,
                  title: allFavs.isEmpty
                      ? 'Aún no tienes favoritos'
                      : 'Nada coincide con tu búsqueda',
                  body: allFavs.isEmpty
                      ? 'Toca el corazón de una canción y aparecerá aquí.'
                      : 'Prueba con otra palabra.',
                )
              : desktop
              ? CustomScrollView(
                  slivers: [
                    ..._desktopTrackSlivers(
                      context: context,
                      tokens: tokens,
                      state: state,
                      tracks: filtered,
                      keyPrefix: 'fav_',
                      autofocusFirst: true,
                      width: _layoutWidth,
                      onPlay: (t) => cubit.playTrack(t, queue: filtered),
                      canDownload: (t) =>
                          t.isStreamTrack && t.shareableUrl != null,
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(height: _dockSpace(context)),
                    ),
                  ],
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, _dockSpace(context)),
                  itemExtent: _kRowExtent,
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final track = filtered[index];
                    final isActive = state.currentTrack?.path == track.path;
                    return RepaintBoundary(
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
                            ? () => _downloadTrackPermanently(context, track)
                            : null,
                        onLongPress: () =>
                            _showTrackContextMenu(context, tokens, track),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRecentsTab(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final recents = state.recentTracks;

    if (recents.isEmpty) {
      return _EmptyNote(
        tokens: tokens,
        icon: Icons.history_rounded,
        title: 'Todavía no has escuchado nada',
        body: 'Lo que reproduzcas aparecerá aquí para retomarlo rápido.',
      );
    }

    if (_isDesktop) {
      return CustomScrollView(
        slivers: [
          ..._desktopTrackSlivers(
            context: context,
            tokens: tokens,
            state: state,
            tracks: recents,
            keyPrefix: 'rec_',
            autofocusFirst: true,
            width: _layoutWidth,
            onPlay: (t) => cubit.playTrack(t, queue: recents),
            canDownload: (t) => t.isStreamTrack && t.shareableUrl != null,
          ),
          SliverToBoxAdapter(child: SizedBox(height: _dockSpace(context))),
        ],
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(12, 0, 12, _dockSpace(context)),
      itemExtent: _kRowExtent,
      itemCount: recents.length,
      itemBuilder: (context, index) {
        final track = recents[index];
        final isActive = state.currentTrack?.path == track.path;
        return RepaintBoundary(
          child: _VyroTrackRow(
            key: ValueKey('rec_${track.path}'),
            track: track,
            isActive: isActive,
            isPlaying: isActive && state.isPlaying,
            isFavorite: state.favoritePaths.contains(track.path),
            tokens: tokens,
            onTap: () => cubit.playTrack(track, queue: recents),
            onFavoriteToggle: () => cubit.toggleFavorite(track.path),
            onDownloadTap: track.isStreamTrack && track.shareableUrl != null
                ? () => _downloadTrackPermanently(context, track)
                : null,
            onLongPress: () => _showTrackContextMenu(context, tokens, track),
          ),
        );
      },
    );
  }

  Future<void> _showPlaylistMenu(
    BuildContext context,
    VyroThemeTokens tokens,
    VyroLocalPlaylist pl,
    Offset position,
  ) async {
    final cubit = context.read<MusicPlayerCubit>();
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final value = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      color: tokens.elevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: [
        PopupMenuItem(
          value: 'rename',
          child: Text(
            'Renombrar',
            style: VyroTypography.bodyMedium.copyWith(
              color: tokens.textPrimary,
            ),
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            'Eliminar playlist',
            style: VyroTypography.bodyMedium.copyWith(color: tokens.error),
          ),
        ),
      ],
    );
    if (!context.mounted) return;
    if (value == 'rename') {
      await _promptRenamePlaylist(context, tokens, pl);
    } else if (value == 'delete') {
      await cubit.deleteLocalPlaylist(pl.id);
    }
  }

  /// Desktop playlists: grid of cover cards, "Nueva playlist" first.
  Widget _buildPlaylistsDesktop(
    BuildContext context,
    VyroThemeTokens tokens,
    List<VyroLocalPlaylist> playlists,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    const spacing = 20.0;
    const maxExtent = 200.0;

    return LayoutBuilder(
      builder: (context, c) {
        final avail = c.maxWidth - _kDesktopPad * 2;
        final count = (avail / (maxExtent + spacing)).ceil().clamp(1, 24);
        final cell = (avail - spacing * (count - 1)) / count;

        return GridView.builder(
          padding: EdgeInsets.fromLTRB(
            _kDesktopPad,
            4,
            _kDesktopPad,
            _dockSpace(context),
          ),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: maxExtent,
            crossAxisSpacing: spacing,
            mainAxisSpacing: 24,
            mainAxisExtent: cell + 58,
          ),
          itemCount: playlists.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _NewPlaylistTile(
                tokens: tokens,
                size: cell,
                hasPlaylists: playlists.isNotEmpty,
                autofocus: VyroDevice.isTv,
                onTap: () => _promptCreatePlaylist(context, tokens),
              );
            }
            final pl = playlists[index - 1];
            return _PlaylistCard(
              key: ValueKey('pl_${pl.id}'),
              tokens: tokens,
              playlist: pl,
              size: cell,
              onOpen: () =>
                  VyroCollectionDetailScreen.openLocalPlaylist(context, pl.id),
              onPlay: pl.tracks.isEmpty
                  ? null
                  : () => cubit.playTrack(pl.tracks.first, queue: pl.tracks),
              onMenu: (pos) => _showPlaylistMenu(context, tokens, pl, pos),
            );
          },
        );
      },
    );
  }

  Widget _buildPlaylistsTab(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final playlists = state.localPlaylists;

    if (_isDesktop) {
      return _buildPlaylistsDesktop(context, tokens, playlists);
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(12, 0, 12, _dockSpace(context)),
      itemCount: playlists.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _RowShell(
            tokens: tokens,
            onTap: () => _promptCreatePlaylist(context, tokens),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: tokens.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    color: tokens.primary,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nueva playlist', style: _rowTitle(tokens.primary)),
                      const SizedBox(height: 2),
                      Text(
                        playlists.isEmpty
                            ? 'Junta canciones de YouTube Music y de tu biblioteca'
                            : 'Crea otra lista y ponle nombre',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _rowMeta(tokens),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        final pl = playlists[index - 1];
        final count = pl.tracks.length;
        return _RowShell(
          tokens: tokens,
          onTap: () =>
              VyroCollectionDetailScreen.openLocalPlaylist(context, pl.id),
          child: Row(
            children: [
              VyroArt(
                artworkPath: pl.coverFilePath,
                thumbnailUrl: pl.coverUrl,
                size: 56,
                radius: 14,
                fallbackIcon: Icons.queue_music_rounded,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pl.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _rowTitle(tokens.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      count == 1 ? '1 canción' : '$count canciones',
                      style: _rowMeta(tokens),
                    ),
                  ],
                ),
              ),
              if (pl.tracks.isNotEmpty)
                IconButton(
                  tooltip: 'Reproducir playlist',
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: () =>
                      cubit.playTrack(pl.tracks.first, queue: pl.tracks),
                  icon: Icon(
                    Icons.play_circle_rounded,
                    color: tokens.primary,
                    size: 30,
                  ),
                ),
              PopupMenuButton<String>(
                tooltip: 'Más opciones',
                icon: Icon(
                  Icons.more_horiz_rounded,
                  color: tokens.textSecondary,
                  size: 22,
                ),
                color: tokens.elevated,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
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
                      style: VyroTypography.bodyMedium.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      'Eliminar playlist',
                      style: VyroTypography.bodyMedium.copyWith(
                        color: tokens.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Shared pieces
// -----------------------------------------------------------------------------

/// TV only: D-pad focus + ring around a custom tappable. Passthrough elsewhere.
Widget _tvWrap({
  required Widget child,
  required VoidCallback onTap,
  bool autofocus = false,
  double radius = 14,
}) {
  if (!VyroDevice.isTv) return child;
  return VyroFocusable(
    onTap: onTap,
    autofocus: autofocus,
    borderRadius: radius,
    focusScale: 1.03,
    child: child,
  );
}

/// Mint ring around a text field while it (or a descendant) has focus.
class _TvFocusRing extends StatefulWidget {
  final VyroThemeTokens tokens;
  final double radius;
  final Widget child;

  const _TvFocusRing({
    required this.tokens,
    required this.radius,
    required this.child,
  });

  @override
  State<_TvFocusRing> createState() => _TvFocusRingState();
}

class _TvFocusRingState extends State<_TvFocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (v) => setState(() => _focused = v),
      child: Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(
            color: _focused ? widget.tokens.primary : Colors.transparent,
            width: 3,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

TextStyle _rowTitle(Color color) => VyroTypography.label.copyWith(
  fontSize: 15,
  fontWeight: FontWeight.w600,
  color: color,
  height: 1.25,
);

TextStyle _rowMeta(VyroThemeTokens tokens) => VyroTypography.bodySmall.copyWith(
  fontSize: 12,
  color: tokens.textSecondary,
  height: 1.3,
);

/// Borderless row with a tonal press state.
class _RowShell extends StatelessWidget {
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final Widget child;

  const _RowShell({
    required this.tokens,
    required this.onTap,
    this.onLongPress,
    this.autofocus = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (VyroDevice.isTv) {
      return VyroFocusable(
        onTap: onTap,
        onLongPress: onLongPress,
        autofocus: autofocus,
        borderRadius: 18,
        focusScale: 1.02,
        ringWidth: 2,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: child,
        ),
      );
    }
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(18),
      onSecondaryTapDown: onLongPress == null ? null : (_) => onLongPress!(),
      highlightColor: tokens.surface,
      splashColor: tokens.primary.withValues(alpha: 0.08),
      hoverColor: tokens.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: child,
      ),
    );
  }
}

class _PulseLoader extends StatelessWidget {
  final VyroThemeTokens tokens;
  final String label;

  const _PulseLoader({required this.tokens, required this.label});

  @override
  Widget build(BuildContext context) {
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 168,
          height: 44,
          child: VyroWaveform(
            seed: 'vyro-loading',
            progress: 0,
            height: 44,
            loading: true,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          label,
          style: VyroTypography.bodySmall.copyWith(color: tokens.textSecondary),
        ),
      ],
    );
    return Center(child: body);
  }
}

class _EmptyNote extends StatelessWidget {
  final VyroThemeTokens tokens;
  final IconData icon;
  final String title;
  final String body;

  const _EmptyNote({
    required this.tokens,
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 80),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(icon, size: 28, color: tokens.textSecondary),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: VyroTypography.headingSmall.copyWith(
                fontSize: 18,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TonalAction extends StatelessWidget {
  final VyroThemeTokens tokens;
  final IconData icon;
  final String label;
  final bool filled;
  final bool autofocus;
  final VoidCallback onTap;

  const _TonalAction({
    required this.tokens,
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = filled ? tokens.primary : tokens.elevated;
    final fg = filled ? tokens.onPrimary : tokens.textPrimary;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        autofocus: autofocus,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: VyroDevice.isTv ? 56 : 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: VyroTypography.label.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w700,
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

/// Text chip: tonal, no border. Active chips morph from pill to squircle.
class _VyroChip extends StatelessWidget {
  final String label;
  final bool active;
  final bool autofocus;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _VyroChip({
    required this.label,
    required this.active,
    required this.tokens,
    required this.onTap,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.base;
    final tv = VyroDevice.isTv;
    final chip = Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedContainer(
            duration: dur,
            curve: VyroMotion.snap,
            height: tv ? 44 : 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active
                  ? tokens.primary.withValues(alpha: 0.18)
                  : tokens.surface,
              borderRadius: BorderRadius.circular(active ? 12 : 18),
            ),
            child: Text(
              label,
              style: VyroTypography.bodySmall.copyWith(
                fontSize: 13,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active ? tokens.primary : tokens.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
    if (!tv) return chip;
    return Center(
      child: VyroFocusable(
        onTap: onTap,
        autofocus: autofocus,
        borderRadius: 22,
        focusScale: 1.05,
        child: chip,
      ),
    );
  }
}

/// Cover with title (and optional subtitle) underneath. Artists/discs use
/// [circle]; everything else is a rounded cover.
class _CoverCard extends StatefulWidget {
  final VyroThemeTokens tokens;
  final String? artworkPath;
  final String? thumbnailUrl;
  final String title;
  final String? subtitle;
  final double size;
  final double radius;
  final bool circle;
  final bool active;

  /// Desktop: scale the art on hover/focus and reveal a mint play button.
  final bool hoverPlay;
  final IconData hoverIcon;
  final IconData fallbackIcon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _CoverCard({
    required this.tokens,
    this.artworkPath,
    this.thumbnailUrl,
    required this.title,
    this.subtitle,
    required this.size,
    this.radius = 20,
    this.circle = false,
    this.active = false,
    this.hoverPlay = false,
    this.hoverIcon = Icons.play_arrow_rounded,
    this.fallbackIcon = Icons.music_note_rounded,
    required this.onTap,
    this.onLongPress,
  });

  static double heightFor(double size, {required bool hasSubtitle}) =>
      size + 8 + 22 + (hasSubtitle ? 18 : 0) + 6;

  @override
  State<_CoverCard> createState() => _CoverCardState();
}

class _CoverCardState extends State<_CoverCard> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final size = widget.size;
    final circle = widget.circle;
    final align = circle ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    final textAlign = circle ? TextAlign.center : TextAlign.start;
    final hasSub = widget.subtitle != null && widget.subtitle!.isNotEmpty;
    final show = widget.hoverPlay && (_hover || _focus);
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    final tvRing = VyroDevice.isTv && _focus;

    final Widget art = Container(
      width: size,
      height: size,
      foregroundDecoration: tvRing
          ? BoxDecoration(
              shape: circle ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: circle
                  ? null
                  : BorderRadius.circular(widget.radius),
              border: Border.all(color: tokens.primary, width: 3),
            )
          : null,
      child: VyroArt(
        artworkPath: widget.artworkPath,
        thumbnailUrl: widget.thumbnailUrl,
        size: size,
        radius: widget.radius,
        circle: circle,
        fallbackIcon: widget.fallbackIcon,
      ),
    );

    final cover = widget.hoverPlay
        ? SizedBox(
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: AnimatedScale(
                    scale: show ? 1.03 : 1,
                    duration: dur,
                    curve: VyroMotion.settle,
                    child: art,
                  ),
                ),
                Positioned(
                  right: circle ? size * 0.12 : 10,
                  bottom: circle ? size * 0.12 : 10,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: show ? 1 : 0,
                      duration: dur,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: tokens.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.3),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Icon(
                          widget.hoverIcon,
                          size: 26,
                          color: tokens.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          )
        : art;

    return SizedBox(
      width: size,
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onSecondaryTapDown: widget.onLongPress == null
            ? null
            : (_) => widget.onLongPress!(),
        onHover: widget.hoverPlay ? (h) => setState(() => _hover = h) : null,
        onFocusChange: widget.hoverPlay || VyroDevice.isTv
            ? (f) => setState(() => _focus = f)
            : null,
        borderRadius: BorderRadius.circular(
          circle ? size / 2 : widget.radius + 4,
        ),
        highlightColor: tokens.surface,
        splashColor: tokens.primary.withValues(alpha: 0.08),
        hoverColor: widget.hoverPlay ? Colors.transparent : null,
        child: Column(
          crossAxisAlignment: align,
          children: [
            cover,
            const SizedBox(height: 8),
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: textAlign,
              style: VyroTypography.label.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.25,
                color: widget.active ? tokens.primary : tokens.textPrimary,
              ),
            ),
            if (hasSub)
              Text(
                widget.subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: textAlign,
                style: _rowMeta(tokens),
              ),
          ],
        ),
      ),
    );
  }
}

/// Horizontal shelf for desktop: mouse-draggable, with left/right arrow
/// buttons that appear on hover and scroll by about three cards.
class _DesktopCarousel extends StatefulWidget {
  final VyroThemeTokens tokens;
  final double height;
  final double itemWidth;
  final double gap;
  final double arrowTop;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const _DesktopCarousel({
    required this.tokens,
    required this.height,
    required this.itemWidth,
    required this.gap,
    required this.arrowTop,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  State<_DesktopCarousel> createState() => _DesktopCarouselState();
}

class _DesktopCarouselState extends State<_DesktopCarousel> {
  final ScrollController _controller = ScrollController();
  bool _hover = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _ready =>
      _controller.hasClients && _controller.position.hasContentDimensions;

  bool get _canBack => _ready && _controller.offset > 4;

  bool get _canForward =>
      !_ready ||
      _controller.position.pixels < _controller.position.maxScrollExtent - 4;

  void _scrollBy(int direction) {
    if (!_ready) return;
    final pos = _controller.position;
    final step = (widget.itemWidth + widget.gap) * 3 * direction;
    final target = (pos.pixels + step).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if (widget.tokens.reduceAnimations) {
      _controller.jumpTo(target);
    } else {
      _controller.animateTo(
        target,
        duration: VyroMotion.slow,
        curve: VyroMotion.settle,
      );
    }
  }

  Widget _arrow(bool forward) {
    final tokens = widget.tokens;
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final visible = _hover && (forward ? _canForward : _canBack);
        return IgnorePointer(
          ignoring: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.fast,
            child: Tooltip(
              message: forward ? 'Siguiente' : 'Anterior',
              child: Material(
                color: tokens.elevated,
                shape: const CircleBorder(),
                elevation: 3,
                shadowColor: Colors.black,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _scrollBy(forward ? 1 : -1),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      forward
                          ? Icons.chevron_right_rounded
                          : Icons.chevron_left_rounded,
                      size: 26,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            Positioned.fill(
              child: ListView.separated(
                controller: _controller,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.symmetric(horizontal: _kDesktopPad),
                itemCount: widget.itemCount,
                separatorBuilder: (_, _) => SizedBox(width: widget.gap),
                itemBuilder: widget.itemBuilder,
              ),
            ),
            // TV scrolls with the D-pad (focus follows); arrows are mouse UI.
            if (!VyroDevice.isTv) ...[
              Positioned(left: 8, top: widget.arrowTop, child: _arrow(false)),
              Positioned(right: 8, top: widget.arrowTop, child: _arrow(true)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Builds with the current mouse-hover state; shows the click cursor.
class _Hoverable extends StatefulWidget {
  final Widget Function(BuildContext context, bool hovered) builder;

  const _Hoverable({required this.builder});

  @override
  State<_Hoverable> createState() => _HoverableState();
}

class _HoverableState extends State<_Hoverable> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: widget.builder(context, _hovered),
    );
  }
}

class _NewPlaylistTile extends StatelessWidget {
  final VyroThemeTokens tokens;
  final double size;
  final bool hasPlaylists;
  final VoidCallback onTap;
  final bool autofocus;

  const _NewPlaylistTile({
    required this.tokens,
    required this.size,
    required this.hasPlaylists,
    required this.onTap,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.base;
    return _Hoverable(
      builder: (context, hovered) => _tvWrap(
        onTap: onTap,
        autofocus: autofocus,
        radius: 24,
        child: Semantics(
          button: true,
          label: 'Nueva playlist',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: dur,
                  curve: VyroMotion.snap,
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: tokens.primary.withValues(
                      alpha: hovered ? 0.22 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(hovered ? 28 : 22),
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    size: 44,
                    color: tokens.primary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Nueva playlist',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _rowTitle(tokens.primary),
                ),
                const SizedBox(height: 2),
                Text(
                  hasPlaylists ? 'Crea otra lista' : 'Empieza tu primera lista',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _rowMeta(tokens),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  final VyroThemeTokens tokens;
  final VyroLocalPlaylist playlist;
  final double size;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;
  final void Function(Offset globalPosition) onMenu;

  const _PlaylistCard({
    super.key,
    required this.tokens,
    required this.playlist,
    required this.size,
    required this.onOpen,
    required this.onPlay,
    required this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    final count = playlist.tracks.length;
    return _Hoverable(
      builder: (context, hoveredByMouse) {
        // TV has no hover: keep the play / options buttons visible.
        final hovered = hoveredByMouse || VyroDevice.isTv;
        return _tvWrap(
          onTap: onOpen,
          radius: 24,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpen,
            onSecondaryTapDown: (d) => onMenu(d.globalPosition),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: size,
                  height: size,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: AnimatedScale(
                          scale: hovered ? 1.03 : 1,
                          duration: dur,
                          curve: VyroMotion.settle,
                          child: VyroArt(
                            artworkPath: playlist.coverFilePath,
                            thumbnailUrl: playlist.coverUrl,
                            size: size,
                            radius: 22,
                            fallbackIcon: Icons.queue_music_rounded,
                          ),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: AnimatedOpacity(
                          opacity: hovered ? 1 : 0,
                          duration: dur,
                          child: Builder(
                            builder: (ctx) => Material(
                              color: Colors.black.withValues(alpha: 0.5),
                              shape: const CircleBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () {
                                  final box =
                                      ctx.findRenderObject()! as RenderBox;
                                  onMenu(
                                    box.localToGlobal(
                                      Offset(0, box.size.height),
                                    ),
                                  );
                                },
                                child: Tooltip(
                                  message: 'Más opciones',
                                  child: SizedBox(
                                    width: 36,
                                    height: 36,
                                    child: Icon(
                                      Icons.more_horiz_rounded,
                                      size: 20,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (onPlay != null)
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: AnimatedOpacity(
                            opacity: hovered ? 1 : 0,
                            duration: dur,
                            child: Tooltip(
                              message: 'Reproducir playlist',
                              child: Material(
                                color: tokens.primary,
                                shape: const CircleBorder(),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: onPlay,
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Icon(
                                      Icons.play_arrow_rounded,
                                      size: 26,
                                      color: tokens.onPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  playlist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _rowTitle(tokens.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  count == 1 ? '1 canción' : '$count canciones',
                  style: _rowMeta(tokens),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _formatDuration(Duration d) {
  if (d.inMilliseconds <= 0) return '';
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

class _TrackTableHeader extends StatelessWidget {
  final VyroThemeTokens tokens;

  const _TrackTableHeader({required this.tokens});

  @override
  Widget build(BuildContext context) {
    final style = VyroTypography.bodySmall.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: tokens.textSecondary,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          const SizedBox(width: 58),
          Expanded(flex: 5, child: Text('Título', style: style)),
          Expanded(flex: 3, child: Text('Artista', style: style)),
          Expanded(flex: 3, child: Text('Álbum', style: style)),
          SizedBox(
            width: 56,
            child: Text('Duración', textAlign: TextAlign.end, style: style),
          ),
          const SizedBox(width: 88),
        ],
      ),
    );
  }
}

/// One row of the desktop track table.
class _TrackTableRow extends StatelessWidget {
  final VyroAudioTrack track;
  final bool isActive;
  final bool isPlaying;
  final bool isFavorite;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback onFavoriteToggle;
  final VoidCallback? onDownloadTap;
  final VoidCallback? onLongPress;
  final bool autofocus;

  const _TrackTableRow({
    super.key,
    this.autofocus = false,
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
    return _RowShell(
      tokens: tokens,
      onTap: onTap,
      onLongPress: onLongPress,
      autofocus: autofocus,
      child: Row(
        children: [
          VyroArt(
            artworkPath: track.artworkPath,
            thumbnailUrl: track.thumbnailUrl,
            size: 44,
            radius: 12,
            fallbackIcon: Icons.music_note_rounded,
          ),
          const SizedBox(width: 14),
          Expanded(
            flex: 5,
            child: Row(
              children: [
                if (isActive) ...[
                  VyroPulseGlyph(
                    active: isPlaying,
                    size: 14,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _rowTitle(
                      isActive ? tokens.primary : tokens.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              track.displayArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _rowMeta(tokens),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              track.album ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _rowMeta(tokens),
            ),
          ),
          SizedBox(
            width: 56,
            child: Text(
              _formatDuration(track.duration),
              textAlign: TextAlign.end,
              style: _rowMeta(tokens),
            ),
          ),
          SizedBox(
            width: 44,
            child: onDownloadTap == null
                ? null
                : IconButton(
                    onPressed: onDownloadTap,
                    tooltip: 'Descargar',
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.download_rounded,
                      size: 20,
                      color: tokens.textSecondary,
                    ),
                  ),
          ),
          IconButton(
            onPressed: onFavoriteToggle,
            tooltip: isFavorite ? 'Quitar de favoritos' : 'Añadir a favoritos',
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            padding: EdgeInsets.zero,
            icon: Icon(
              isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              size: 20,
              color: isFavorite ? tokens.primary : tokens.textSecondary,
            ),
          ),
        ],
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

    return _RowShell(
      tokens: tokens,
      onTap: onTap,
      child: Row(
        children: [
          VyroArt(
            thumbnailUrl: item.thumbnailUrl,
            size: 54,
            radius: 14,
            circle: isArtist,
            fallbackIcon: isArtist ? Icons.person_rounded : Icons.album_rounded,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _rowTitle(tokens.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  item.subtitle.isNotEmpty ? item.subtitle : badge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _rowMeta(tokens),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: tokens.textSecondary.withValues(alpha: 0.7),
          ),
        ],
      ),
    );
  }
}

class _VyroTrackRow extends StatelessWidget {
  final VyroAudioTrack track;
  final bool isActive;
  final bool isPlaying;
  final bool isFavorite;
  final bool compact;
  final double artSize;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback onFavoriteToggle;
  final VoidCallback? onDownloadTap;
  final VoidCallback? onLongPress;
  final bool autofocus;

  const _VyroTrackRow({
    super.key,
    this.autofocus = false,
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.isFavorite,
    required this.tokens,
    required this.onTap,
    required this.onFavoriteToggle,
    this.artSize = 54,
    this.compact = false,
    this.onDownloadTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return _RowShell(
      tokens: tokens,
      onTap: onTap,
      onLongPress: onLongPress,
      autofocus: autofocus,
      child: Row(
        children: [
          VyroArt(
            artworkPath: track.artworkPath,
            thumbnailUrl: track.thumbnailUrl,
            size: artSize,
            radius: 14,
            fallbackIcon: Icons.music_note_rounded,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    if (isActive) ...[
                      VyroPulseGlyph(
                        active: isPlaying,
                        size: 14,
                        color: tokens.primary,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _rowTitle(
                          isActive ? tokens.primary : tokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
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
                        track.displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _rowMeta(tokens),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (!compact) ...[
            if (onDownloadTap != null)
              IconButton(
                onPressed: onDownloadTap,
                tooltip: 'Descargar',
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.download_rounded,
                  size: 20,
                  color: tokens.textSecondary,
                ),
              ),
            IconButton(
              onPressed: onFavoriteToggle,
              tooltip: isFavorite
                  ? 'Quitar de favoritos'
                  : 'Añadir a favoritos',
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              padding: EdgeInsets.zero,
              icon: Icon(
                isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 20,
                color: isFavorite ? tokens.primary : tokens.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
