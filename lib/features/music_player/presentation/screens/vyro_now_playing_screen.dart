import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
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

/// Standalone immersive full-screen VYRO music player detached from navigation tabs.
/// Features dynamic ambient artwork colors, horizontal swipe to skip tracks,
/// reorderable Up Next queue, custom playlists, DSP Equalizer, Sleep Timer, & Speed.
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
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
                      const SizedBox(height: 10),
                      Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: tokens.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Cola · A continuación (${liveState.queue.length})',
                                style: VyroTypography.headingSmall.copyWith(
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: cubit.toggleAutoRadio,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: liveState.autoRadioEnabled
                                      ? tokens.primary.withValues(alpha: 0.16)
                                      : tokens.elevated,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: liveState.autoRadioEnabled
                                        ? tokens.primary.withValues(alpha: 0.5)
                                        : tokens.border,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.radio_rounded,
                                      size: 14,
                                      color: liveState.autoRadioEnabled
                                          ? tokens.primary
                                          : tokens.textSecondary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Radio similar',
                                      style: VyroTypography.label.copyWith(
                                        fontSize: 12,
                                        color: liveState.autoRadioEnabled
                                            ? tokens.primary
                                            : tokens.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (liveState.isLoadingRadio)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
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
                                itemCount: liveState.queue.length,
                                onReorderItem: cubit.reorderQueue,
                                itemBuilder: (_, index) {
                                  final item = liveState.queue[index];
                                  final isCurrent =
                                      index == liveState.currentIndex;
                                  return ListTile(
                                    key: ValueKey('q_${index}_${item.path}'),
                                    leading: ReorderableDragStartListener(
                                      index: index,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.drag_handle_rounded,
                                            size: 18,
                                            color: tokens.textSecondary,
                                          ),
                                          const SizedBox(width: 8),
                                          Icon(
                                            isCurrent
                                                ? Icons.graphic_eq_rounded
                                                : Icons.music_note_rounded,
                                            color: isCurrent
                                                ? tokens.primary
                                                : tokens.textSecondary,
                                          ),
                                        ],
                                      ),
                                    ),
                                    title: Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: VyroTypography.label.copyWith(
                                        color: isCurrent
                                            ? tokens.primary
                                            : tokens.textPrimary,
                                      ),
                                    ),
                                    subtitle: Text(
                                      item.displayArtist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: VyroTypography.bodySmall.copyWith(
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (item.isCachedOffline)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(right: 4),
                                            child: Icon(
                                              Icons.offline_pin_rounded,
                                              size: 16,
                                              color: tokens.primary,
                                            ),
                                          ),
                                        IconButton(
                                          onPressed: () =>
                                              cubit.removeFromQueue(index),
                                          icon: Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    onTap: () {
                                      cubit.playQueueIndex(index);
                                      Navigator.of(ctx).pop();
                                    },
                                  );
                                },
                              ),
                      ),
                      if (liveState.queue.any((t) => t.isStreamTrack))
                        SafeArea(
                          top: false,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: tokens.divider),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    liveState.autoRadioEnabled
                                        ? 'Añade canciones similares automáticamente al terminar'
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
                                    size: 16,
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

class _VyroNowPlayingScreenState extends State<VyroNowPlayingScreen> {
  String? _lastColorTrackKey;
  Color? _dynamicAccent;
  double _swipeDragDx = 0.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final track = context.read<MusicPlayerCubit>().state.currentTrack;
    if (track != null) {
      _scheduleDynamicColorUpdate(track);
    }
  }

  void _scheduleDynamicColorUpdate(VyroAudioTrack track) {
    final key = '${track.path}|${track.artworkPath ?? ''}|${track.thumbnailUrl ?? ''}';
    if (key == _lastColorTrackKey) return;
    _lastColorTrackKey = key;
    unawaited(_extractAmbientAccent(track, key));
  }

  Future<void> _extractAmbientAccent(VyroAudioTrack track, String key) async {
    ImageProvider? provider;
    if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
      final f = File(track.artworkPath!);
      if (f.existsSync()) {
        provider = ResizeImage(FileImage(f), width: 24, height: 24);
      }
    } else if (track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty) {
      provider = ResizeImage(NetworkImage(track.thumbnailUrl!), width: 24, height: 24);
    }
    if (provider == null) {
      if (mounted && _lastColorTrackKey == key && _dynamicAccent != null) {
        setState(() => _dynamicAccent = null);
      }
      return;
    }

    final completer = Completer<ui.Image?>();
    final stream = provider.resolve(const ImageConfiguration());
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!completer.isCompleted) completer.complete(info.image);
      },
      onError: (_, _) {
        if (!completer.isCompleted) completer.complete(null);
      },
    );
    stream.addListener(listener);
    ui.Image? uiImage;
    try {
      uiImage = await completer.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      );
    } finally {
      stream.removeListener(listener);
    }

    if (uiImage == null || !mounted || _lastColorTrackKey != key) return;
    final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null || !mounted || _lastColorTrackKey != key) return;

    final bytes = byteData.buffer.asUint8List();
    double rSum = 0, gSum = 0, bSum = 0, wSum = 0;
    for (int i = 0; i + 3 < bytes.length; i += 4) {
      final a = bytes[i + 3];
      if (a < 120) continue;
      final r = bytes[i].toDouble();
      final g = bytes[i + 1].toDouble();
      final b = bytes[i + 2].toDouble();
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final sat = maxC > 0 ? (maxC - minC) / maxC : 0.0;
      final weight = 0.25 + sat * 2.0;
      rSum += r * weight;
      gSum += g * weight;
      bSum += b * weight;
      wSum += weight;
    }
    if (wSum <= 0 || !mounted || _lastColorTrackKey != key) return;
    final avgColor = Color.fromARGB(
      255,
      (rSum / wSum).round().clamp(0, 255),
      (gSum / wSum).round().clamp(0, 255),
      (bSum / wSum).round().clamp(0, 255),
    );
    final hsl = HSLColor.fromColor(avgColor);
    final tuned = hsl
        .withSaturation((hsl.saturation * 1.15).clamp(0.28, 0.78))
        .withLightness(0.36)
        .toColor();
    setState(() => _dynamicAccent = tuned);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return Scaffold(
      backgroundColor: tokens.background,
      body: BlocConsumer<MusicPlayerCubit, MusicPlayerState>(
        listenWhen: (prev, curr) =>
            (prev.errorMessage != curr.errorMessage && curr.errorMessage != null) ||
            prev.currentTrack?.path != curr.currentTrack?.path,
        listener: (context, state) {
          final track = state.currentTrack;
          if (track != null) {
            _scheduleDynamicColorUpdate(track);
          }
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

          final accent = _dynamicAccent ?? tokens.primary;
          final isFav = state.favoritePaths.contains(track.path);
          final speedLabel =
              state.playbackSpeed == state.playbackSpeed.roundToDouble()
                  ? '${state.playbackSpeed.toStringAsFixed(0)}.0x'
                  : '${state.playbackSpeed}x';

          final sleepLabel = state.sleepAfterCurrentTrack
              ? 'Fin pista'
              : (state.sleepTimerRemainingSeconds != null
                  ? Formatters.formatDuration(
                      Duration(seconds: state.sleepTimerRemainingSeconds!),
                    )
                  : 'Timer');

          return AnimatedContainer(
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  accent.withValues(alpha: tokens.isDark ? 0.34 : 0.16),
                  tokens.background,
                  tokens.background,
                ],
                stops: const [0.0, 0.56, 1.0],
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  // Top Bar
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          tooltip: 'Cerrar',
                          icon: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: tokens.textPrimary,
                            size: 30,
                          ),
                        ),
                        Expanded(
                          child: Center(
                            child: _OriginStatusPill(
                              track: track,
                              isBuffering: state.isBuffering,
                              tokens: tokens,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () =>
                              VyroPlaylistPickerSheet.show(context, track),
                          tooltip: 'Guardar en playlist',
                          icon: Icon(
                            Icons.library_add_outlined,
                            color: tokens.textPrimary,
                            size: 22,
                          ),
                        ),
                        IconButton(
                          onPressed: () => _shareTrack(track),
                          tooltip: 'Compartir',
                          icon: Icon(
                            Icons.share_outlined,
                            color: tokens.textSecondary,
                            size: 22,
                          ),
                        ),
                      ],
                    ),
                  ),

                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isDesktopStage = constraints.maxWidth >= 820;
                        final artworkSize = isDesktopStage
                            ? math
                                .min(
                                  constraints.maxWidth * 0.36,
                                  constraints.maxHeight * 0.68,
                                )
                                .clamp(220.0, 380.0)
                            : math
                                .min(
                                  constraints.maxWidth - 72,
                                  constraints.maxHeight * 0.42,
                                )
                                .clamp(150.0, 290.0);

                        final artworkBox = GestureDetector(
                          onHorizontalDragUpdate: (details) {
                            setState(() {
                              _swipeDragDx = (_swipeDragDx + details.delta.dx)
                                  .clamp(-84.0, 84.0);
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
                          onHorizontalDragCancel: () =>
                              setState(() => _swipeDragDx = 0.0),
                          child: Transform.translate(
                            offset: Offset(_swipeDragDx * 0.45, 0),
                            child: AnimatedScale(
                              scale: state.isPlaying ? 1.0 : 0.96,
                              duration: const Duration(milliseconds: 220),
                              child: Container(
                                width: artworkSize,
                                height: artworkSize,
                                decoration: BoxDecoration(
                                  color: tokens.surface,
                                  borderRadius: VyroDimensions.radiusExtraLarge,
                                  border: Border.all(
                                    color: state.isPlaying
                                        ? accent.withValues(alpha: 0.6)
                                        : tokens.border,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: accent.withValues(
                                        alpha: state.isPlaying ? 0.28 : 0.08,
                                      ),
                                      blurRadius: 34,
                                      offset: const Offset(0, 14),
                                    ),
                                  ],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 240),
                                  child: SizedBox.expand(
                                    key: ValueKey('art_${track.path}'),
                                    child: _buildArtwork(track, tokens),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );

                        final titleAndFavRow = Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: VyroTypography.headingMedium
                                        .copyWith(
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    track.displayArtist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: VyroTypography.bodyMedium.copyWith(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              onPressed: () => context
                                  .read<MusicPlayerCubit>()
                                  .toggleFavorite(track.path),
                              tooltip: isFav
                                  ? 'Quitar de favoritos'
                                  : 'Añadir a favoritos',
                              icon: Icon(
                                isFav
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                color: isFav
                                    ? tokens.primary
                                    : tokens.textSecondary,
                                size: 26,
                              ),
                            ),
                          ],
                        );

                        final transportRow = Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              onPressed: () => context
                                  .read<MusicPlayerCubit>()
                                  .toggleShuffle(),
                              tooltip: 'Aleatorio',
                              icon: Icon(
                                Icons.shuffle_rounded,
                                color: state.shuffleEnabled
                                    ? tokens.primary
                                    : tokens.textSecondary,
                                size: 23,
                              ),
                            ),
                            IconButton(
                              onPressed: () => context
                                  .read<MusicPlayerCubit>()
                                  .previousTrack(),
                              tooltip: 'Anterior',
                              icon: Icon(
                                Icons.skip_previous_rounded,
                                color: tokens.textPrimary,
                                size: 36,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => context
                                  .read<MusicPlayerCubit>()
                                  .togglePlayPause(),
                              child: Container(
                                width: 68,
                                height: 68,
                                decoration: BoxDecoration(
                                  color: tokens.primary,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Icon(
                                    state.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: tokens.onPrimary,
                                    size: 36,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => context
                                  .read<MusicPlayerCubit>()
                                  .nextTrack(),
                              tooltip: 'Siguiente',
                              icon: Icon(
                                Icons.skip_next_rounded,
                                color: tokens.textPrimary,
                                size: 36,
                              ),
                            ),
                            IconButton(
                              onPressed: () => context
                                  .read<MusicPlayerCubit>()
                                  .cycleRepeatMode(),
                              tooltip: 'Repetir',
                              icon: Icon(
                                state.repeatMode == VyroRepeatMode.one
                                    ? Icons.repeat_one_rounded
                                    : Icons.repeat_rounded,
                                color: state.repeatMode != VyroRepeatMode.off
                                    ? tokens.primary
                                    : tokens.textSecondary,
                                size: 23,
                              ),
                            ),
                          ],
                        );

                        final toolsDock = Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surface.withValues(alpha: 0.85),
                            borderRadius: VyroDimensions.radiusLarge,
                            border: Border.all(color: tokens.border),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _ProToolButton(
                                icon: Icons.speed_rounded,
                                label: speedLabel,
                                active: (state.playbackSpeed - 1.0).abs() > 0.01,
                                tokens: tokens,
                                onTap: () =>
                                    _showSpeedSheet(context, tokens, state),
                              ),
                              _ProToolButton(
                                icon: Icons.bedtime_outlined,
                                label: sleepLabel,
                                active: state.hasSleepTimerActive,
                                tokens: tokens,
                                onTap: () => _showSleepTimerSheet(
                                  context,
                                  tokens,
                                  state,
                                ),
                              ),
                              _ProToolButton(
                                icon: Icons.equalizer_rounded,
                                label: 'EQ',
                                active: state.equalizerEnabled,
                                tokens: tokens,
                                onTap: () => VyroNowPlayingScreen
                                    .openEqualizerSheet(context),
                              ),
                              _ProToolButton(
                                icon: Icons.queue_music_rounded,
                                label: 'Cola (${state.queue.length})',
                                active: false,
                                tokens: tokens,
                                onTap: () => VyroNowPlayingScreen.openQueueSheet(
                                  context,
                                  tokens,
                                  state,
                                ),
                              ),
                              if (track.isStreamTrack &&
                                  track.shareableUrl != null)
                                _ProToolButton(
                                  icon: Icons.download_rounded,
                                  label: 'Guardar',
                                  active: false,
                                  tokens: tokens,
                                  onTap: () => _downloadTrackPermanently(
                                    context,
                                    track,
                                    tokens,
                                  ),
                                )
                              else
                                _ProToolButton(
                                  icon: Icons.info_outline_rounded,
                                  label: 'Info',
                                  active: false,
                                  tokens: tokens,
                                  onTap: () =>
                                      _showTrackInfo(context, tokens, track),
                                ),
                            ],
                          ),
                        );

                        if (isDesktopStage) {
                          return Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1020),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(36, 12, 36, 28),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    artworkBox,
                                    const SizedBox(width: 44),
                                    Expanded(
                                      child: SingleChildScrollView(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            titleAndFavRow,
                                            const SizedBox(height: 22),
                                            VyroTimelineBar(tokens: tokens),
                                            const SizedBox(height: 22),
                                            transportRow,
                                            const SizedBox(height: 24),
                                            toolsDock,
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }

                        return SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
                          child: Column(
                            children: [
                              artworkBox,
                              const SizedBox(height: 8),
                              Text(
                                'Desliza la carátula para cambiar canción',
                                style: VyroTypography.bodySmall.copyWith(
                                  fontSize: 11,
                                  color: tokens.textSecondary
                                      .withValues(alpha: 0.65),
                                ),
                              ),
                              const SizedBox(height: 16),
                              titleAndFavRow,
                              const SizedBox(height: 16),
                              VyroTimelineBar(tokens: tokens),
                              const SizedBox(height: 16),
                              transportRow,
                              const SizedBox(height: 22),
                              toolsDock,
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildArtwork(VyroAudioTrack track, VyroThemeTokens tokens) {
    if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
      return Image.file(
        File(track.artworkPath!),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _artworkFallback(tokens),
      );
    }
    if (track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty) {
      return Image.network(
        track.thumbnailUrl!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _artworkFallback(tokens),
      );
    }
    return _artworkFallback(tokens);
  }

  Widget _artworkFallback(VyroThemeTokens tokens) {
    return Container(
      color: tokens.elevated,
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          color: tokens.primary,
          size: 72,
        ),
      ),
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Velocidad de reproducción',
                  style: VyroTypography.headingSmall.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: speeds.map((s) {
                    final active = (state.playbackSpeed - s).abs() < 0.02;
                    return ChoiceChip(
                      label: Text('${s}x'),
                      selected: active,
                      selectedColor: tokens.primary,
                      labelStyle: VyroTypography.label.copyWith(
                        color: active ? tokens.onPrimary : tokens.textPrimary,
                      ),
                      onSelected: (_) {
                        Navigator.of(ctx).pop();
                        context.read<MusicPlayerCubit>().setPlaybackSpeed(s);
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Temporizador de apagado',
                  style: VyroTypography.headingSmall.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ...options.map((entry) {
                      return ActionChip(
                        label: Text(entry.$1),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          context
                              .read<MusicPlayerCubit>()
                              .setSleepTimer(entry.$2);
                        },
                      );
                    }),
                    ActionChip(
                      label: const Text('Al terminar canción'),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        context
                            .read<MusicPlayerCubit>()
                            .setSleepAfterCurrentTrack(true);
                      },
                    ),
                    if (state.hasSleepTimerActive)
                      ActionChip(
                        label: const Text('Desactivar'),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          context
                              .read<MusicPlayerCubit>()
                              .setSleepTimer(null);
                        },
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

  void _showTrackInfo(
    BuildContext context,
    VyroThemeTokens tokens,
    VyroAudioTrack track,
  ) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'Detalles de pista',
          style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _infoRow('Título', track.title, tokens),
            _infoRow('Artista', track.displayArtist, tokens),
            if (track.album != null && track.album!.isNotEmpty)
              _infoRow('Álbum', track.album!, tokens),
            _infoRow(
              'Origen',
              track.isStreamTrack
                  ? (track.isCachedOffline
                      ? 'YouTube Music · En caché offline'
                      : 'YouTube Music · Stream')
                  : 'Archivo guardado en dispositivo',
              tokens,
            ),
            if (track.durationMs > 0)
              _infoRow(
                'Duración',
                Formatters.formatDuration(track.duration),
                tokens,
              ),
          ],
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

  Widget _infoRow(String label, String value, VyroThemeTokens tokens) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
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
            style: VyroTypography.bodyMedium.copyWith(
              color: tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _OriginStatusPill extends StatelessWidget {
  final VyroAudioTrack track;
  final bool isBuffering;
  final VyroThemeTokens tokens;

  const _OriginStatusPill({
    required this.track,
    required this.isBuffering,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final String label;
    final IconData icon;
    final Color accent;

    if (isBuffering) {
      label = 'CARGANDO AUDIO...';
      icon = Icons.sync_rounded;
      accent = tokens.primary;
    } else if (track.isStreamTrack) {
      if (track.isCachedOffline) {
        label = 'EN CACHÉ OFFLINE';
        icon = Icons.offline_pin_rounded;
        accent = tokens.primary;
      } else {
        label = 'YOUTUBE MUSIC';
        icon = Icons.podcasts_rounded;
        accent = tokens.primary;
      }
    } else {
      label = 'GUARDADA EN DISPOSITIVO';
      icon = Icons.download_done_rounded;
      accent = tokens.textSecondary;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: VyroDimensions.radiusFull,
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.metricSmall.copyWith(
                color: tokens.textPrimary,
                fontSize: 10,
                letterSpacing: 0.7,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _ProToolButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? tokens.primary : tokens.textSecondary;
    return InkWell(
      onTap: onTap,
      borderRadius: VyroDimensions.radiusMedium,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              style: VyroTypography.bodySmall.copyWith(
                fontSize: 10,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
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
