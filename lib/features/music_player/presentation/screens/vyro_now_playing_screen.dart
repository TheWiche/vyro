import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/vyro_art.dart';
import '../../../../shared/widgets/vyro_editorial_tabs.dart';
import '../../../../shared/widgets/vyro_focusable.dart';
import '../../../../shared/widgets/vyro_pulse.dart';
import '../../../downloader/data/models/download_task.dart';
import '../../../downloader/data/models/media_metadata.dart';
import '../../../downloader/presentation/bloc/download_bloc.dart';
import '../../../downloader/presentation/bloc/download_event.dart';
import '../../data/models/vyro_audio_track.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';
import '../widgets/vyro_equalizer_sheet.dart';
import '../widgets/vyro_playlist_picker_sheet.dart';
import '../widgets/vyro_timeline_bar.dart';

Duration _motion(VyroThemeTokens tokens, Duration d) =>
    tokens.reduceAnimations ? Duration.zero : d;

/// Focus ring + tint for Material icon buttons on TV (D-pad navigation).
ButtonStyle? _tvIconStyle(VyroThemeTokens tokens) {
  if (!VyroDevice.isTv) return null;
  return ButtonStyle(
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
  );
}

const _sheetShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
);

/// Standalone immersive full-screen VYRO music player detached from navigation tabs.
/// Artwork-tinted ambient wash, swipe the cover to skip, waveform scrubber,
/// reorderable queue, playlists, equalizer, sleep timer and speed.
class VyroNowPlayingScreen extends StatefulWidget {
  const VyroNowPlayingScreen({super.key});

  static Future<void> open(BuildContext context) {
    final playerCubit = context.read<MusicPlayerCubit>();
    DownloadBloc? downloadBloc;
    try {
      downloadBloc = context.read<DownloadBloc>();
    } catch (_) {
      downloadBloc = null;
    }

    return Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) {
          Widget child = const VyroNowPlayingScreen();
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
        transitionsBuilder: (_, animation, _, child) {
          final slide = Tween<Offset>(
            begin: const Offset(0, 0.14),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          );
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(position: slide, child: child),
          );
        },
      ),
    );
  }

  static void openEqualizerSheet(BuildContext context) {
    final cubit = context.read<MusicPlayerCubit>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => BlocProvider<MusicPlayerCubit>.value(
        value: cubit,
        child: const VyroEqualizerSheet(),
      ),
    );
  }

  static void openQueueSheet(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    _showQueueSheetStatic(context, tokens, state);
  }

  static void _showQueueSheetStatic(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.surface,
      constraints: const BoxConstraints(maxWidth: 680),
      shape: _sheetShape,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.62,
          maxChildSize: 0.9,
          minChildSize: 0.35,
          expand: false,
          builder: (_, scrollController) {
            return BlocProvider<MusicPlayerCubit>.value(
              value: cubit,
              child: BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
                builder: (_, liveState) {
                  return Column(
                    children: [
                      const _SheetHandle(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 18, 16, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'A continuación',
                                    style: _sheetTitle(tokens),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${liveState.queue.length} canciones en la cola',
                                    style: VyroTypography.bodyMedium.copyWith(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _ChoicePill(
                              tokens: tokens,
                              label: 'Radio similar',
                              icon: Icons.radio_rounded,
                              selected: liveState.autoRadioEnabled,
                              onTap: cubit.toggleAutoRadio,
                            ),
                          ],
                        ),
                      ),
                      if (liveState.isLoadingRadio)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: tokens.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Buscando canciones similares...',
                                style: VyroTypography.bodySmall.copyWith(
                                  color: tokens.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: liveState.queue.isEmpty
                            ? Center(
                                child: Text(
                                  'La cola está vacía',
                                  style: VyroTypography.bodyMedium.copyWith(
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              )
                            : ReorderableListView.builder(
                                scrollController: scrollController,
                                buildDefaultDragHandles: false,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                itemCount: liveState.queue.length,
                                onReorderItem: cubit.reorderQueue,
                                itemBuilder: (_, index) {
                                  final item = liveState.queue[index];
                                  final isCurrent =
                                      index == liveState.currentIndex;
                                  return Padding(
                                    key: ValueKey('q_${index}_${item.path}'),
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Material(
                                      color: isCurrent
                                          ? tokens.primary
                                              .withValues(alpha: 0.12)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(20),
                                      clipBehavior: Clip.antiAlias,
                                      child: ListTile(
                                        autofocus:
                                            VyroDevice.isTv && isCurrent,
                                        focusColor: tokens.primary
                                            .withValues(alpha: 0.22),
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        leading: ReorderableDragStartListener(
                                          index: index,
                                          enabled: !VyroDevice.isTv,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (!VyroDevice.isTv)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.all(8),
                                                  child: Icon(
                                                    Icons
                                                        .drag_indicator_rounded,
                                                    size: 20,
                                                    color: tokens.textSecondary,
                                                  ),
                                                ),
                                              VyroArt(
                                                artworkPath: item.artworkPath,
                                                thumbnailUrl: item.thumbnailUrl,
                                                size: 46,
                                                radius: 14,
                                                fallbackIcon:
                                                    Icons.music_note_rounded,
                                              ),
                                            ],
                                          ),
                                        ),
                                        title: Text(
                                          item.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: VyroTypography.label.copyWith(
                                            fontSize: 15,
                                            color: isCurrent
                                                ? tokens.primary
                                                : tokens.textPrimary,
                                          ),
                                        ),
                                        subtitle: Text(
                                          item.displayArtist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style:
                                              VyroTypography.bodySmall.copyWith(
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (isCurrent)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  right: 6,
                                                ),
                                                child: VyroPulseGlyph(
                                                  active: liveState.isPlaying,
                                                  size: 16,
                                                  color: tokens.primary,
                                                ),
                                              ),
                                            if (item.isCachedOffline)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  right: 2,
                                                ),
                                                child: Icon(
                                                  Icons.offline_pin_rounded,
                                                  size: 16,
                                                  color: tokens.primary,
                                                ),
                                              ),
                                            IconButton(
                                              onPressed: () =>
                                                  cubit.removeFromQueue(index),
                                              tooltip: 'Quitar de la cola',
                                              icon: Icon(
                                                Icons.close_rounded,
                                                size: 20,
                                                color: tokens.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                        onTap: () {
                                          cubit.playQueueIndex(index);
                                          Navigator.of(ctx).pop();
                                        },
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                      if (liveState.queue.any((t) => t.isStreamTrack))
                        SafeArea(
                          top: false,
                          child: Container(
                            margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                            padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                            decoration: BoxDecoration(
                              color: tokens.elevated,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    liveState.autoRadioEnabled
                                        ? 'Añade canciones similares al terminar'
                                        : 'Radio automática desactivada',
                                    style: VyroTypography.bodySmall.copyWith(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: liveState.isLoadingRadio
                                      ? null
                                      : cubit.loadMoreRadioTracks,
                                  icon: Icon(
                                    Icons.add_rounded,
                                    size: 18,
                                    color: tokens.primary,
                                  ),
                                  label: Text(
                                    'Similares',
                                    style: VyroTypography.label.copyWith(
                                      color: tokens.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  @override
  State<VyroNowPlayingScreen> createState() => _VyroNowPlayingScreenState();
}

TextStyle _sheetTitle(VyroThemeTokens tokens) =>
    VyroTypography.headingLarge.copyWith(
      fontSize: 26,
      fontWeight: FontWeight.w800,
      color: tokens.textPrimary,
    );

class _VyroNowPlayingScreenState extends State<VyroNowPlayingScreen> {
  double _swipeDragDx = 0.0;
  int _desktopTab = 0;

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return Scaffold(
      backgroundColor: tokens.background,
      body: BlocConsumer<MusicPlayerCubit, MusicPlayerState>(
        listenWhen: (prev, curr) =>
            prev.errorMessage != curr.errorMessage && curr.errorMessage != null,
        listener: (context, state) {
          final msg = state.errorMessage;
          if (msg != null && msg.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(msg),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        },
        buildWhen: (prev, curr) =>
            prev.currentIndex != curr.currentIndex ||
            prev.queue != curr.queue ||
            prev.isPlaying != curr.isPlaying ||
            prev.isBuffering != curr.isBuffering ||
            prev.shuffleEnabled != curr.shuffleEnabled ||
            prev.repeatMode != curr.repeatMode ||
            prev.favoritePaths != curr.favoritePaths ||
            prev.playbackSpeed != curr.playbackSpeed ||
            prev.sleepTimerRemainingSeconds !=
                curr.sleepTimerRemainingSeconds ||
            prev.sleepAfterCurrentTrack != curr.sleepAfterCurrentTrack ||
            prev.equalizerEnabled != curr.equalizerEnabled,
        builder: (context, state) {
          final track = state.currentTrack;
          if (track == null) {
            return SafeArea(child: _EmptyNowPlaying(tokens: tokens));
          }

          return VyroTint(
            artworkPath: track.artworkPath,
            thumbnailUrl: track.thumbnailUrl,
            builder: (context, tint) {
              final accent = tint ?? tokens.primary;

              return LayoutBuilder(
                builder: (context, outer) {
                  final desktop = outer.maxWidth >= 820 || VyroDevice.isTv;
                  final wash = tint == null
                      ? tokens.background
                      : Color.lerp(tokens.background, tint, desktop ? 0.24 : 0.18)!;

                  if (desktop) {
                    return _buildDesktop(
                      context,
                      outer,
                      state,
                      track,
                      tokens,
                      accent,
                      wash,
                    );
                  }

                  return AnimatedContainer(
                    duration: _motion(tokens, VyroMotion.slow),
                    curve: VyroMotion.settle,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [wash, tokens.background],
                        stops: const [0.0, 0.85],
                      ),
                    ),
                    child: SafeArea(
                      child: Column(
                        children: [
                          _TopBar(track: track, state: state, tokens: tokens),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, constraints) => _buildBody(
                                context,
                                constraints,
                                state,
                                track,
                                tokens,
                                accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  /// Immersive desktop "listening room": giant artwork on the left, track
  /// details, waveform scrubber, transport and queue/info tabs on the right.
  Widget _buildDesktop(
    BuildContext context,
    BoxConstraints constraints,
    MusicPlayerState state,
    VyroAudioTrack track,
    VyroThemeTokens tokens,
    Color accent,
    Color wash,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final compact = constraints.maxHeight < 760;
    final tv = VyroDevice.isTv;
    final tvInsets = VyroDevice.tvSafeInsets(context);
    final usableHeight = constraints.maxHeight - tvInsets.vertical;
    final leftWidth = (constraints.maxWidth - tvInsets.horizontal) *
        (tv ? 0.42 : 0.55);
    final artSize = math
        .min(
          math.min(
            leftWidth - (tv ? 48 : 112),
            usableHeight - (compact ? 100 : 160),
          ),
          560.0,
        )
        .clamp(220.0, 560.0);
    final isFav = state.favoritePaths.contains(track.path);
    final speedActive = (state.playbackSpeed - 1.0).abs() > 0.01;

    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DesktopTopRow(track: track, state: state, tokens: tokens),
        SizedBox(height: compact ? 10 : 24),
        Text(
          track.title,
          maxLines: compact ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: VyroTypography.headingLarge.copyWith(
            fontSize: (compact ? 34 : 40) * (tv ? 1.1 : 1.0),
            fontWeight: FontWeight.w800,
            letterSpacing: -1.2,
            height: 1.08,
            color: tokens.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          track.displayArtist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: VyroTypography.bodyLarge.copyWith(
            fontSize: tv ? 21 : 18,
            color: tokens.textSecondary,
          ),
        ),
        SizedBox(height: compact ? 12 : 22),
        VyroTimelineBar(tokens: tokens, waveHeight: compact ? 56 : 72),
        SizedBox(height: compact ? 6 : 14),
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _QuietIcon(
                tokens: tokens,
                icon: Icons.shuffle_rounded,
                active: state.shuffleEnabled,
                tooltip: 'Aleatorio',
                onTap: cubit.toggleShuffle,
              ),
              const SizedBox(width: 6),
              _QuietIcon(
                tokens: tokens,
                icon: Icons.skip_previous_rounded,
                active: false,
                size: 38,
                plain: true,
                tooltip: 'Anterior (P)',
                onTap: cubit.previousTrack,
              ),
              const SizedBox(width: 6),
              _PlayMorphButton(
                tokens: tokens,
                isPlaying: state.isPlaying,
                onTap: cubit.togglePlayPause,
                size: compact ? 72 : 84,
                autofocus: tv,
                tooltip: state.isPlaying
                    ? 'Pausar (Espacio)'
                    : 'Reproducir (Espacio)',
              ),
              const SizedBox(width: 6),
              _QuietIcon(
                tokens: tokens,
                icon: Icons.skip_next_rounded,
                active: false,
                size: 38,
                plain: true,
                tooltip: 'Siguiente (N)',
                onTap: cubit.nextTrack,
              ),
              const SizedBox(width: 6),
              _QuietIcon(
                tokens: tokens,
                icon: state.repeatMode == VyroRepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                active: state.repeatMode != VyroRepeatMode.off,
                tooltip: 'Repetir',
                onTap: cubit.cycleRepeatMode,
              ),
            ],
          ),
        ),
        SizedBox(height: compact ? 4 : 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _QuietIcon(
              tokens: tokens,
              icon: isFav
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              active: isFav,
              size: 22,
              tooltip: isFav ? 'Quitar de favoritos' : 'Añadir a favoritos',
              onTap: () => cubit.toggleFavorite(track.path),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.equalizer_rounded,
              active: state.equalizerEnabled,
              size: 22,
              tooltip: 'Ecualizador',
              onTap: () => VyroNowPlayingScreen.openEqualizerSheet(context),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.speed_rounded,
              active: speedActive,
              size: 22,
              tooltip: 'Velocidad ${_speedLabel(state)}',
              onTap: () => _showSpeedSheet(context, tokens, state),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.bedtime_outlined,
              active: state.hasSleepTimerActive,
              size: 22,
              tooltip: _sleepLabel(state),
              onTap: () => _showSleepTimerSheet(context, tokens, state),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.library_add_outlined,
              active: false,
              size: 22,
              tooltip: 'Guardar en playlist',
              onTap: () => VyroPlaylistPickerSheet.show(context, track),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.share_outlined,
              active: false,
              size: 22,
              tooltip: 'Compartir',
              onTap: () => _shareTrack(track),
            ),
            if (track.isStreamTrack && track.shareableUrl != null)
              _QuietIcon(
                tokens: tokens,
                icon: Icons.download_rounded,
                active: false,
                size: 22,
                tooltip: 'Guardar en el dispositivo',
                onTap: () => _downloadTrackPermanently(context, track, tokens),
              ),
          ],
        ),
        SizedBox(height: compact ? 6 : 14),
        VyroEditorialTabs(
          labels: const ['A continuación', 'Información'],
          index: _desktopTab,
          onChanged: (i) => setState(() => _desktopTab = i),
          padding: EdgeInsets.zero,
          activeSize: compact ? 24 : 28,
          idleSize: 16,
        ),
        const SizedBox(height: 6),
        Expanded(
          child: AnimatedSwitcher(
            duration: _motion(tokens, VyroMotion.base),
            switchInCurve: VyroMotion.settle,
            child: _desktopTab == 0
                ? _DesktopQueue(key: const ValueKey('dq'), tokens: tokens)
                : _DesktopInfoPanel(
                    key: const ValueKey('di'),
                    track: track,
                    tokens: tokens,
                  ),
          ),
        ),
      ],
    );

    return _DesktopKeys(
      onClose: () => Navigator.of(context).maybePop(),
      child: AnimatedContainer(
        duration: _motion(tokens, VyroMotion.slow),
        curve: VyroMotion.settle,
        decoration: BoxDecoration(
          color: tokens.background,
          gradient: RadialGradient(
            center: const Alignment(-0.45, -0.1),
            radius: 1.15,
            colors: [wash, tokens.background],
            stops: const [0.0, 0.92],
          ),
        ),
        child: SafeArea(
          minimum: tvInsets,
          child: Row(
            children: [
              Expanded(
                flex: tv ? 42 : 55,
                child: Center(
                  child: _buildArtwork(
                    context,
                    state,
                    track,
                    tokens,
                    accent,
                    artSize,
                    radius: 32,
                    pausedScale: 0.96,
                  ),
                ),
              ),
              Expanded(
                flex: tv ? 58 : 45,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    8,
                    compact ? 10 : 20,
                    tv ? 8 : 40,
                    compact ? 14 : 28,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: LayoutBuilder(
                        builder: (context, rc) {
                          final minH = tv ? 720.0 : 600.0;
                          if (rc.maxHeight >= minH) return panel;
                          return SingleChildScrollView(
                            child: SizedBox(height: minH, child: panel),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _speedLabel(MusicPlayerState state) =>
      state.playbackSpeed == state.playbackSpeed.roundToDouble()
          ? '${state.playbackSpeed.toStringAsFixed(0)}.0x'
          : '${state.playbackSpeed}x';

  String _sleepLabel(MusicPlayerState state) => state.sleepAfterCurrentTrack
      ? 'Temporizador: al terminar la canción'
      : (state.sleepTimerRemainingSeconds != null
          ? 'Temporizador: ${Formatters.formatDuration(Duration(seconds: state.sleepTimerRemainingSeconds!))}'
          : 'Temporizador de apagado');

  Widget _buildBody(
    BuildContext context,
    BoxConstraints constraints,
    MusicPlayerState state,
    VyroAudioTrack track,
    VyroThemeTokens tokens,
    Color accent,
  ) {
    final artworkSize = math
        .min(constraints.maxWidth - 56, constraints.maxHeight - 350)
        .clamp(160.0, 560.0);

    final artwork = _buildArtwork(context, state, track, tokens, accent,
        artworkSize);
    final details = _buildDetails(context, state, track, tokens);

    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: artwork),
            const SizedBox(height: 26),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: details,
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildArtwork(
    BuildContext context,
    MusicPlayerState state,
    VyroAudioTrack track,
    VyroThemeTokens tokens,
    Color accent,
    double size, {
    double radius = 28,
    double pausedScale = 0.94,
  }) {
    return GestureDetector(
      onHorizontalDragUpdate: (details) {
        setState(() {
          _swipeDragDx =
              (_swipeDragDx + details.delta.dx).clamp(-84.0, 84.0);
        });
      },
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0.0;
        final cubit = context.read<MusicPlayerCubit>();
        if (_swipeDragDx <= -42 || v < -320) {
          cubit.nextTrack();
        } else if (_swipeDragDx >= 42 || v > 320) {
          cubit.previousTrack();
        }
        setState(() => _swipeDragDx = 0.0);
      },
      onHorizontalDragCancel: () => setState(() => _swipeDragDx = 0.0),
      child: Transform.translate(
        offset: Offset(_swipeDragDx * 0.45, 0),
        child: AnimatedScale(
          scale: state.isPlaying ? 1.0 : pausedScale,
          duration: _motion(tokens, VyroMotion.base),
          curve: VyroMotion.snap,
          child: AnimatedContainer(
            duration: _motion(tokens, VyroMotion.slow),
            curve: VyroMotion.settle,
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: state.isPlaying ? 0.38 : 0.2),
                  blurRadius: 48,
                  spreadRadius: -6,
                  offset: const Offset(0, 22),
                ),
              ],
            ),
            child: AnimatedSwitcher(
              duration: _motion(tokens, VyroMotion.base),
              child: VyroArt(
                key: ValueKey('art_${track.path}'),
                artworkPath: track.artworkPath,
                thumbnailUrl: track.thumbnailUrl,
                size: size,
                radius: radius,
                cacheSize: 900,
                fallbackIcon: Icons.music_note_rounded,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetails(
    BuildContext context,
    MusicPlayerState state,
    VyroAudioTrack track,
    VyroThemeTokens tokens,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final isFav = state.favoritePaths.contains(track.path);
    final speedActive = (state.playbackSpeed - 1.0).abs() > 0.01;
    final speedLabel = _speedLabel(state);
    final sleepLabel = _sleepLabel(state);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Title + favorite
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.headingLarge.copyWith(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    track.displayArtist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.bodyLarge.copyWith(
                      fontSize: 15,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            _QuietIcon(
              tokens: tokens,
              icon: isFav
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              active: isFav,
              size: 26,
              tooltip: isFav ? 'Quitar de favoritos' : 'Añadir a favoritos',
              onTap: () => cubit.toggleFavorite(track.path),
            ),
          ],
        ),
        const SizedBox(height: 18),
        VyroTimelineBar(tokens: tokens),
        const SizedBox(height: 14),

        // Transport
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _QuietIcon(
              tokens: tokens,
              icon: Icons.shuffle_rounded,
              active: state.shuffleEnabled,
              tooltip: 'Aleatorio',
              onTap: cubit.toggleShuffle,
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.skip_previous_rounded,
              active: false,
              size: 38,
              plain: true,
              tooltip: 'Anterior',
              onTap: cubit.previousTrack,
            ),
            _PlayMorphButton(
              tokens: tokens,
              isPlaying: state.isPlaying,
              onTap: cubit.togglePlayPause,
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.skip_next_rounded,
              active: false,
              size: 38,
              plain: true,
              tooltip: 'Siguiente',
              onTap: cubit.nextTrack,
            ),
            _QuietIcon(
              tokens: tokens,
              icon: state.repeatMode == VyroRepeatMode.one
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              active: state.repeatMode != VyroRepeatMode.off,
              tooltip: 'Repetir',
              onTap: cubit.cycleRepeatMode,
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Quiet tools row
        Row(
          children: [
            _QuietIcon(
              tokens: tokens,
              icon: Icons.queue_music_rounded,
              active: false,
              size: 22,
              expand: true,
              tooltip: 'Cola (${state.queue.length})',
              onTap: () => VyroNowPlayingScreen.openQueueSheet(
                context,
                tokens,
                state,
              ),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.equalizer_rounded,
              active: state.equalizerEnabled,
              size: 22,
              expand: true,
              tooltip: 'Ecualizador',
              onTap: () => VyroNowPlayingScreen.openEqualizerSheet(context),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.speed_rounded,
              active: speedActive,
              size: 22,
              expand: true,
              tooltip: 'Velocidad $speedLabel',
              onTap: () => _showSpeedSheet(context, tokens, state),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.bedtime_outlined,
              active: state.hasSleepTimerActive,
              size: 22,
              expand: true,
              tooltip: sleepLabel,
              onTap: () => _showSleepTimerSheet(context, tokens, state),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.library_add_outlined,
              active: false,
              size: 22,
              expand: true,
              tooltip: 'Guardar en playlist',
              onTap: () => VyroPlaylistPickerSheet.show(context, track),
            ),
            _QuietIcon(
              tokens: tokens,
              icon: Icons.share_outlined,
              active: false,
              size: 22,
              expand: true,
              tooltip: 'Compartir',
              onTap: () => _shareTrack(track),
            ),
            if (track.isStreamTrack && track.shareableUrl != null)
              _QuietIcon(
                tokens: tokens,
                icon: Icons.download_rounded,
                active: false,
                size: 22,
              expand: true,
                tooltip: 'Guardar en el dispositivo',
                onTap: () => _downloadTrackPermanently(context, track, tokens),
              )
            else
              _QuietIcon(
                tokens: tokens,
                icon: Icons.info_outline_rounded,
                active: false,
                size: 22,
              expand: true,
                tooltip: 'Detalles de la canción',
                onTap: () => _showTrackInfo(context, tokens, track),
              ),
          ],
        ),
      ],
    );
  }

  void _downloadTrackPermanently(
    BuildContext context,
    VyroAudioTrack track,
    VyroThemeTokens tokens,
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
          content: Text('Servicio de descargas no disponible en esta vista'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _shareTrack(VyroAudioTrack track) {
    final shareUrl = track.shareableUrl;
    if (shareUrl != null) {
      SharePlus.instance.share(
        ShareParams(text: '${track.title} · ${track.displayArtist}\n$shareUrl'),
      );
      return;
    }
    final file = File(track.path);
    if (file.existsSync()) {
      SharePlus.instance.share(
        ShareParams(files: [XFile(track.path)], text: track.title),
      );
    }
  }

  void _showSpeedSheet(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    const speeds = [0.75, 0.9, 1.0, 1.15, 1.25, 1.5, 2.0];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surface,
      shape: _sheetShape,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _SheetHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
                child: Text('Velocidad', style: _sheetTitle(tokens)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: speeds.map((s) {
                    final active = (state.playbackSpeed - s).abs() < 0.02;
                    return _ChoicePill(
                      tokens: tokens,
                      label: '${s}x',
                      selected: active,
                      autofocus: active,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        context.read<MusicPlayerCubit>().setPlaybackSpeed(s);
                      },
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showSleepTimerSheet(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    final options = <(String, Duration?)>[
      ('15 min', const Duration(minutes: 15)),
      ('30 min', const Duration(minutes: 30)),
      ('45 min', const Duration(minutes: 45)),
      ('60 min', const Duration(minutes: 60)),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surface,
      shape: _sheetShape,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _SheetHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 6),
                child: Text('Apagar en', style: _sheetTitle(tokens)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
                child: Text(
                  'La música se detiene sola cuando se cumple el tiempo.',
                  style: VyroTypography.bodyMedium.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ...options.map((entry) {
                      return _ChoicePill(
                        tokens: tokens,
                        label: entry.$1,
                        selected: false,
                        autofocus: entry.$1 == '15 min',
                        onTap: () {
                          Navigator.of(ctx).pop();
                          context
                              .read<MusicPlayerCubit>()
                              .setSleepTimer(entry.$2);
                        },
                      );
                    }),
                    _ChoicePill(
                      tokens: tokens,
                      label: 'Al terminar la canción',
                      selected: state.sleepAfterCurrentTrack,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        context
                            .read<MusicPlayerCubit>()
                            .setSleepAfterCurrentTrack(true);
                      },
                    ),
                    if (state.hasSleepTimerActive)
                      _ChoicePill(
                        tokens: tokens,
                        label: 'Desactivar',
                        icon: Icons.close_rounded,
                        selected: false,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          context.read<MusicPlayerCubit>().setSleepTimer(null);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showTrackInfo(
    BuildContext context,
    VyroThemeTokens tokens,
    VyroAudioTrack track,
  ) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text('Detalles', style: _sheetTitle(tokens)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: _trackInfoRows(track, tokens),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cerrar', style: TextStyle(color: tokens.primary)),
          ),
        ],
      ),
    );
  }
}

Widget _infoRow(String label, String value, VyroThemeTokens tokens) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: VyroTypography.bodySmall.copyWith(
            color: tokens.textSecondary,
          ),
        ),
        Text(
          value,
          style: VyroTypography.bodyLarge.copyWith(
            color: tokens.textPrimary,
          ),
        ),
      ],
    ),
  );
}

List<Widget> _trackInfoRows(VyroAudioTrack track, VyroThemeTokens tokens) {
  return [
    _infoRow('Título', track.title, tokens),
    _infoRow('Artista', track.displayArtist, tokens),
    if (track.album != null && track.album!.isNotEmpty)
      _infoRow('Álbum', track.album!, tokens),
    _infoRow(
      'Origen',
      track.isStreamTrack
          ? (track.isCachedOffline
              ? 'YouTube Music, en caché offline'
              : 'YouTube Music en streaming')
          : 'Archivo guardado en el dispositivo',
      tokens,
    ),
    if (track.durationMs > 0)
      _infoRow('Duración', Formatters.formatDuration(track.duration), tokens),
  ];
}

String _statusLabel(VyroAudioTrack track, MusicPlayerState state) {
  if (state.isBuffering) return 'Cargando audio...';
  if (track.isStreamTrack) {
    return track.isCachedOffline ? 'En caché offline' : 'YouTube Music';
  }
  return 'Guardada en el dispositivo';
}

/// Desktop header: close button + live status.
class _DesktopTopRow extends StatelessWidget {
  final VyroAudioTrack track;
  final MusicPlayerState state;
  final VyroThemeTokens tokens;

  const _DesktopTopRow({
    required this.track,
    required this.state,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          tooltip: 'Cerrar (Esc)',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          style: _tvIconStyle(tokens) ??
              IconButton.styleFrom(
                backgroundColor: tokens.elevated.withValues(alpha: 0.6),
              ),
          icon: Icon(
            Icons.close_rounded,
            color: tokens.textPrimary,
            size: 22,
          ),
        ),
        const SizedBox(width: 14),
        VyroPulseGlyph(
          active: state.isPlaying && !state.isBuffering,
          size: 14,
          color: tokens.primary,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            _statusLabel(track, state),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: VyroTypography.label.copyWith(
              fontSize: 13,
              color: tokens.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Keyboard shortcuts for the desktop room. Uses a hardware key handler so it
/// works regardless of which control has focus, and only while this route is
/// the topmost one (sheets and dialogs keep their own keys).
class _DesktopKeys extends StatefulWidget {
  final Widget child;
  final VoidCallback onClose;

  const _DesktopKeys({required this.child, required this.onClose});

  @override
  State<_DesktopKeys> createState() => _DesktopKeysState();
}

class _DesktopKeysState extends State<_DesktopKeys> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || event is KeyUpEvent) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) {
      return false;
    }
    final key = event.logicalKey;
    final isDown = event is KeyDownEvent;
    final cubit = context.read<MusicPlayerCubit>();

    if (key == LogicalKeyboardKey.escape && isDown) {
      widget.onClose();
      return true;
    }
    // On TV the D-pad drives focus navigation; arrows / Select must reach the
    // focused control (the scrubber seeks on its own), so no global shortcuts.
    if (VyroDevice.isTv) return false;
    if (key == LogicalKeyboardKey.space && isDown) {
      cubit.togglePlayPause();
      return true;
    }
    if (key == LogicalKeyboardKey.keyN && isDown) {
      cubit.nextTrack();
      return true;
    }
    if (key == LogicalKeyboardKey.keyP && isDown) {
      cubit.previousTrack();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final s = cubit.state;
      final totalMs = math.max(
        s.duration.inMilliseconds,
        s.currentTrack?.durationMs ?? 0,
      );
      if (totalMs <= 0) return true;
      final delta = key == LogicalKeyboardKey.arrowLeft ? -5000 : 5000;
      final target = (s.position.inMilliseconds + delta).clamp(0, totalMs);
      cubit.seekTo(Duration(milliseconds: target));
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Desktop queue: reorderable rows with hover state, art 48 and pulse glyph
/// on the current track.
class _DesktopQueue extends StatefulWidget {
  final VyroThemeTokens tokens;

  const _DesktopQueue({super.key, required this.tokens});

  @override
  State<_DesktopQueue> createState() => _DesktopQueueState();
}

class _DesktopQueueState extends State<_DesktopQueue> {
  static const double _rowExtent = 64;
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    final idx = context.read<MusicPlayerCubit>().state.currentIndex;
    _scroll = ScrollController(
      initialScrollOffset: math.max(0, (idx - 1) * _rowExtent),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final cubit = context.read<MusicPlayerCubit>();
    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (p, c) =>
          p.queue != c.queue ||
          p.currentIndex != c.currentIndex ||
          p.isPlaying != c.isPlaying ||
          p.autoRadioEnabled != c.autoRadioEnabled ||
          p.isLoadingRadio != c.isLoadingRadio,
      builder: (context, state) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    state.isLoadingRadio
                        ? 'Buscando canciones similares...'
                        : '${state.queue.length} canciones en la cola',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.bodyMedium.copyWith(
                      color: state.isLoadingRadio
                          ? tokens.primary
                          : tokens.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _ChoicePill(
                  tokens: tokens,
                  label: 'Radio similar',
                  icon: Icons.radio_rounded,
                  selected: state.autoRadioEnabled,
                  onTap: cubit.toggleAutoRadio,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: state.queue.isEmpty
                  ? Center(
                      child: Text(
                        'La cola está vacía',
                        style: VyroTypography.bodyMedium.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    )
                  : ReorderableListView.builder(
                      scrollController: _scroll,
                      buildDefaultDragHandles: false,
                      itemExtent: _rowExtent,
                      padding: const EdgeInsets.only(bottom: 8),
                      itemCount: state.queue.length,
                      onReorderItem: cubit.reorderQueue,
                      itemBuilder: (_, index) {
                        final item = state.queue[index];
                        return _QueueRow(
                          key: ValueKey('dq_${index}_${item.path}'),
                          tokens: tokens,
                          index: index,
                          item: item,
                          isCurrent: index == state.currentIndex,
                          isPlaying: state.isPlaying,
                          onPlay: () => cubit.playQueueIndex(index),
                          onRemove: () => cubit.removeFromQueue(index),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _QueueRow extends StatefulWidget {
  final VyroThemeTokens tokens;
  final int index;
  final VyroAudioTrack item;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  const _QueueRow({
    super.key,
    required this.tokens,
    required this.index,
    required this.item,
    required this.isCurrent,
    required this.isPlaying,
    required this.onPlay,
    required this.onRemove,
  });

  @override
  State<_QueueRow> createState() => _QueueRowState();
}

class _QueueRowState extends State<_QueueRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final item = widget.item;
    final isCurrent = widget.isCurrent;
    final bg = isCurrent
        ? tokens.primary.withValues(alpha: 0.12)
        : (_hover ? tokens.elevated : Colors.transparent);

    final Widget lead;
    if (_hover) {
      lead = ReorderableDragStartListener(
        index: widget.index,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: Icon(
            Icons.drag_indicator_rounded,
            size: 20,
            color: tokens.textSecondary,
          ),
        ),
      );
    } else if (isCurrent) {
      lead = VyroPulseGlyph(
        active: widget.isPlaying,
        size: 16,
        color: tokens.primary,
      );
    } else {
      lead = Text(
        '${widget.index + 1}',
        style: VyroTypography.label.copyWith(
          fontSize: 12,
          color: tokens.textSecondary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }

    final tv = VyroDevice.isTv;
    Widget row = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPlay,
          child: AnimatedContainer(
            duration: _motion(tokens, VyroMotion.fast),
            curve: VyroMotion.settle,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                SizedBox(width: 28, child: Center(child: lead)),
                const SizedBox(width: 6),
                VyroArt(
                  artworkPath: item.artworkPath,
                  thumbnailUrl: item.thumbnailUrl,
                  size: 48,
                  radius: 12,
                  fallbackIcon: Icons.music_note_rounded,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.label.copyWith(
                          fontSize: 15,
                          color: isCurrent
                              ? tokens.primary
                              : tokens.textPrimary,
                        ),
                      ),
                      Text(
                        item.displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.bodySmall.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (item.isCachedOffline)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.offline_pin_rounded,
                      size: 16,
                      color: tokens.primary,
                    ),
                  ),
                Visibility(
                  visible: _hover || tv,
                  maintainSize: true,
                  maintainState: true,
                  maintainAnimation: true,
                  child: IconButton(
                    onPressed: widget.onRemove,
                    tooltip: 'Quitar de la cola',
                    constraints:
                        const BoxConstraints(minWidth: 40, minHeight: 40),
                    padding: EdgeInsets.zero,
                    style: _tvIconStyle(tokens),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    if (tv) {
      row = VyroFocusable(
        onTap: widget.onPlay,
        onLongPress: widget.onRemove,
        borderRadius: 16,
        focusScale: 1.0,
        ringWidth: 2,
        semanticLabel: item.title,
        child: row,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: row,
    );
  }
}

class _DesktopInfoPanel extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;

  const _DesktopInfoPanel({
    super.key,
    required this.track,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _trackInfoRows(track, tokens),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final VyroAudioTrack track;
  final MusicPlayerState state;
  final VyroThemeTokens tokens;

  const _TopBar({
    required this.track,
    required this.state,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final label = _statusLabel(track, state);

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            tooltip: 'Cerrar',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              color: tokens.textPrimary,
              size: 32,
            ),
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                VyroPulseGlyph(
                  active: state.isPlaying && !state.isBuffering,
                  size: 14,
                  color: tokens.primary,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      fontSize: 13,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

/// Icon button without a box: mint when active, mist otherwise.
class _QuietIcon extends StatelessWidget {
  final VyroThemeTokens tokens;
  final IconData icon;
  final bool active;
  final bool plain;
  final bool expand;
  final double size;
  final String tooltip;
  final VoidCallback onTap;

  const _QuietIcon({
    required this.tokens,
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onTap,
    this.plain = false,
    this.expand = false,
    this.size = 24,
  });

  @override
  Widget build(BuildContext context) {
    final color = active
        ? tokens.primary
        : (plain ? tokens.textPrimary : tokens.textSecondary);
    final tv = VyroDevice.isTv;
    final button = IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      constraints: BoxConstraints(
        minWidth: tv ? 56 : 44,
        minHeight: tv ? 56 : 44,
      ),
      padding: EdgeInsets.zero,
      style: _tvIconStyle(tokens),
      icon: AnimatedSwitcher(
        duration: _motion(tokens, VyroMotion.fast),
        child: Icon(
          icon,
          key: ValueKey('$icon$active'),
          size: tv ? size * 1.15 : size,
          color: color,
        ),
      ),
    );
    return expand ? Expanded(child: Center(child: button)) : button;
  }
}

/// Play button that morphs circle <-> squircle with the playing state.
class _PlayMorphButton extends StatelessWidget {
  final VyroThemeTokens tokens;
  final bool isPlaying;
  final VoidCallback onTap;
  final double size;
  final String? tooltip;
  final bool autofocus;

  const _PlayMorphButton({
    required this.tokens,
    required this.isPlaying,
    required this.onTap,
    this.size = 76,
    this.tooltip,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    Widget button = Semantics(
      button: true,
      label: isPlaying ? 'Pausar' : 'Reproducir',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: _motion(tokens, VyroMotion.base),
            curve: VyroMotion.snap,
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: tokens.primary,
              borderRadius: BorderRadius.circular(
                isPlaying ? size * 0.34 : size / 2,
              ),
            ),
            child: Center(
              child: AnimatedSwitcher(
                duration: _motion(tokens, VyroMotion.fast),
                child: Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  key: ValueKey(isPlaying),
                  color: tokens.onPrimary,
                  size: size * 0.52,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (VyroDevice.isTv) {
      return VyroFocusable(
        autofocus: autofocus,
        onTap: onTap,
        borderRadius: isPlaying ? size * 0.34 : size / 2,
        focusScale: 1.08,
        ringWidth: 3,
        child: button,
      );
    }
    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

/// Tonal selectable pill for sheets: elevated surface, mint when selected.
class _ChoicePill extends StatelessWidget {
  final VyroThemeTokens tokens;
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  final bool autofocus;

  const _ChoicePill({
    required this.tokens,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tokens.onPrimary : tokens.textPrimary;
    final tv = VyroDevice.isTv;
    final pill = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: _motion(tokens, VyroMotion.base),
        curve: VyroMotion.snap,
        constraints: BoxConstraints(minHeight: tv ? 56 : 44),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? tokens.primary : tokens.elevated,
          borderRadius: BorderRadius.circular(selected ? 22 : 16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: selected ? fg : tokens.textSecondary),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: VyroTypography.label.copyWith(
                fontSize: tv ? 16 : 14,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
    if (!tv) return pill;
    return VyroFocusable(
      onTap: onTap,
      autofocus: autofocus,
      borderRadius: selected ? 22 : 16,
      focusScale: 1.05,
      child: pill,
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Center(
        child: Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: tokens.textSecondary.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

class _EmptyNowPlaying extends StatelessWidget {
  final VyroThemeTokens tokens;
  const _EmptyNowPlaying({required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_note_rounded,
              size: 48,
              color: tokens.textSecondary,
            ),
            const SizedBox(height: 14),
            Text(
              'Nada reproduciéndose',
              style: VyroTypography.headingMedium.copyWith(
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Volver', style: TextStyle(color: tokens.primary)),
            ),
          ],
        ),
      ),
    );
  }
}
