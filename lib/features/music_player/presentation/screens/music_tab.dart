import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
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
import '../../../../shared/widgets/vyro_tv_search_field.dart';
import '../../../../shared/widgets/vyro_track_waveform.dart';
import '../../../downloader/data/models/download_task.dart';
import '../../../downloader/data/models/media_metadata.dart';
import '../../../downloader/presentation/bloc/download_bloc.dart';
import '../../../downloader/presentation/bloc/download_event.dart';
import '../../../downloader/presentation/bloc/download_state.dart';
import '../../data/datasources/yt_music_service.dart';
import '../../data/models/vyro_audio_track.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';
import '../../domain/unified_search.dart';
import '../widgets/vyro_equalizer_sheet.dart';
import '../widgets/vyro_playlist_picker_sheet.dart';
import 'vyro_collection_detail_screen.dart';
import 'vyro_now_playing_screen.dart';
import 'music_tab/music_tab_constants.dart';
import 'music_tab/music_tab_saved_hint.dart';
import 'music_tab/music_tab_shared_widgets.dart';
import 'music_tab/vyro_cover_card.dart';
import 'music_tab/vyro_desktop_carousel.dart';
import 'music_tab/vyro_playlist_cards.dart';
import 'music_tab/vyro_track_rows.dart';

part 'music_tab/music_tab_actions.dart';
part 'music_tab/music_tab_collection.dart';
part 'music_tab/music_tab_discover.dart';
part 'music_tab/music_tab_hero.dart';
part 'music_tab/music_tab_local_search.dart';
part 'music_tab/music_tab_search.dart';
part 'music_tab/music_tab_shelves.dart';

/// Which half of the music experience a [MusicTab] shows.
enum VyroMusicSection {
  /// Search, shelves, results and categories.
  discover,

  /// Favorites, playlists and recents.
  collection,
}

enum _CollectionPane { favorites, playlists, recents }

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

  // Unified search: instant local matches (debounced 150 ms, no network).
  Timer? _localDebounce;
  String _localQuery = '';
  bool _localExpanded = false;
  final UnifiedSearchCache _localSearchCache = UnifiedSearchCache();

  /// Width given to this tab by the last layout pass.
  double _layoutWidth = 0;
  bool get _isDesktop =>
      VyroDevice.isTv || _layoutWidth >= kMusicDesktopBreakpoint;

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
    _localDebounce?.cancel();
    _onlineSearchController.dispose();
    _favSearchController.dispose();
    super.dispose();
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
              prev.discoveryFeedOffline != curr.discoveryFeedOffline ||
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
                  behavior: const MusicDesktopScrollBehavior(),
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
              // The ring comes from VyroTvFocusLayer (double ice/obsidian).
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
    String? semanticLabel,
  }) {
    if (!VyroDevice.isTv) return child;
    return VyroFocusable(
      semanticLabel: semanticLabel,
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
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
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
    final input = _buildPillInput(
      tokens: tokens,
      hint: hint,
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      onTap: onTap,
    );
    Widget pillBody(Widget editor) => Container(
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
          Expanded(child: editor),
          if (showClear && !VyroDevice.isTv)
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

    Widget field;
    if (VyroDevice.isTv) {
      // TV: a focusable button that opens the field on Select (see
      // VyroTvSearchField); the clear action is its own D-pad target.
      field = Row(
        children: [
          Expanded(
            child: VyroTvSearchField(
              semanticLabel: hint,
              builder: (context, node, leave) => pillBody(
                input(
                  node,
                  onSubmitted == null
                      ? (_) => leave()
                      : (v) {
                          onSubmitted(v);
                          leave();
                        },
                ),
              ),
            ),
          ),
          if (showClear) ...[
            const SizedBox(width: 8),
            VyroFocusable(
              onTap: onClear,
              borderRadius: 28,
              semanticLabel: 'Borrar búsqueda',
              child: SizedBox(
                width: 56,
                height: 56,
                child: Icon(
                  Icons.close_rounded,
                  size: 24,
                  color: tokens.textSecondary,
                ),
              ),
            ),
          ],
        ],
      );
    } else {
      field = pillBody(input(null, onSubmitted));
    }
    return Padding(padding: padding, child: field);
  }

  /// The text field of the search pill. [FocusNode] is only given on TV.
  Widget Function(FocusNode?, ValueChanged<String>?) _buildPillInput({
    required VyroThemeTokens tokens,
    required String hint,
    required TextEditingController controller,
    required ValueChanged<String> onChanged,
    ValueChanged<String>? onSubmitted,
    VoidCallback? onTap,
  }) {
    return (focusNode, submit) => TextField(
      controller: controller,
      focusNode: focusNode,
      textInputAction: TextInputAction.search,
      onTap: onTap,
      onSubmitted: submit,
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
    );
  }

  Widget _buildListenButton(VyroThemeTokens tokens) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: 'Reconocer canción',
        // 48dp hit area around the 44dp visual button.
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onListenMusic,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.primary,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.mic_rounded,
                      size: 22,
                      color: tokens.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Shared pieces
// -----------------------------------------------------------------------------
