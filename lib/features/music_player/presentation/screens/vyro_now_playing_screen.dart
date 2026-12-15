import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_art.dart';
import '../../../../shared/widgets/vyro_editorial_tabs.dart';
import '../../../downloader/presentation/bloc/download_bloc.dart';
import '../../data/models/vyro_audio_track.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';
import '../widgets/vyro_playlist_picker_sheet.dart';
import '../widgets/vyro_timeline_bar.dart';
import 'now_playing/now_playing_controls.dart';
import 'now_playing/now_playing_desktop_keys.dart';
import 'now_playing/now_playing_details.dart';
import 'now_playing/now_playing_info.dart';
import 'now_playing/now_playing_next_up.dart';
import 'now_playing/now_playing_queue.dart';
import 'now_playing/now_playing_queue_sheet.dart';
import 'now_playing/now_playing_sheets.dart';
import 'now_playing/now_playing_styles.dart';
import 'now_playing/now_playing_tv.dart';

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
          final slide =
              Tween<Offset>(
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

  static void openEqualizerSheet(BuildContext context) =>
      showNowPlayingEqualizerSheet(context);

  static void openQueueSheet(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
  ) {
    showNowPlayingQueueSheet(context, tokens, state);
  }

  @override
  State<VyroNowPlayingScreen> createState() => _VyroNowPlayingScreenState();
}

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
              SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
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
            return SafeArea(child: NowPlayingEmpty(tokens: tokens));
          }

          return VyroTint(
            artworkPath: track.artworkPath,
            thumbnailUrl: track.thumbnailUrl,
            builder: (context, tint) {
              final accent = tint ?? tokens.primary;

              return LayoutBuilder(
                builder: (context, outer) {
                  final desktop = outer.maxWidth >= 820 || VyroDevice.isTv;
                  final wash = VyroDevice.isTv
                      ? nowPlayingBackdrop(tint, tokens.background, 0.62)
                      : tint == null
                      ? tokens.background
                      : Color.lerp(
                          tokens.background,
                          tint,
                          desktop ? 0.24 : 0.18,
                        )!;

                  if (VyroDevice.isTv) {
                    // Calm TV player: cover + title + progress, controls on OK.
                    return NowPlayingTvLayout(
                      state: state,
                      track: track,
                      tokens: tokens,
                      wash: wash,
                    );
                  }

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
                    duration: nowPlayingMotion(tokens, VyroMotion.slow),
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
                          NowPlayingTopBar(
                            track: track,
                            state: state,
                            tokens: tokens,
                          ),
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
    final leftWidth =
        (constraints.maxWidth - tvInsets.horizontal) * (tv ? 0.42 : 0.55);
    final artSize = math
        .min(
          math.min(
            leftWidth - (tv ? 48 : 112),
            usableHeight - (compact ? 152 : 160),
          ),
          560.0,
        )
        .clamp(220.0, 560.0);
    final isFav = state.favoritePaths.contains(track.path);
    final speedActive = (state.playbackSpeed - 1.0).abs() > 0.01;

    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NowPlayingDesktopTopRow(track: track, state: state, tokens: tokens),
        SizedBox(height: compact ? 10 : 24),
        NowPlayingSwap(
          id: track.path,
          tokens: tokens,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
            ],
          ),
        ),
        SizedBox(height: compact ? 12 : 22),
        VyroTimelineBar(tokens: tokens, waveHeight: compact ? 56 : 72),
        SizedBox(height: compact ? 6 : 14),
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              VyroQuietIcon(
                tokens: tokens,
                icon: Icons.shuffle_rounded,
                active: state.shuffleEnabled,
                tooltip: 'Aleatorio',
                onTap: cubit.toggleShuffle,
              ),
              const SizedBox(width: 6),
              VyroQuietIcon(
                tokens: tokens,
                icon: Icons.skip_previous_rounded,
                active: false,
                size: 38,
                plain: true,
                tooltip: 'Anterior (P)',
                onTap: cubit.previousTrack,
              ),
              const SizedBox(width: 6),
              VyroPlayMorphButton(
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
              VyroQuietIcon(
                tokens: tokens,
                icon: Icons.skip_next_rounded,
                active: false,
                size: 38,
                plain: true,
                tooltip: 'Siguiente (N)',
                onTap: cubit.nextTrack,
              ),
              const SizedBox(width: 6),
              VyroQuietIcon(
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
            VyroQuietIcon(
              tokens: tokens,
              icon: isFav
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              active: isFav,
              size: 22,
              tooltip: isFav ? 'Quitar de favoritos' : 'Añadir a favoritos',
              onTap: () => cubit.toggleFavorite(track.path),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.equalizer_rounded,
              active: state.equalizerEnabled,
              size: 22,
              tooltip: 'Ecualizador',
              onTap: () => showNowPlayingEqualizerSheet(context),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.speed_rounded,
              active: speedActive,
              size: 22,
              tooltip: 'Velocidad ${nowPlayingSpeedLabel(state)}',
              onTap: () => showNowPlayingSpeedSheet(context, tokens, state),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.bedtime_outlined,
              active: state.hasSleepTimerActive,
              size: 22,
              tooltip: nowPlayingSleepLabel(state),
              onTap: () =>
                  showNowPlayingSleepTimerSheet(context, tokens, state),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.library_add_outlined,
              active: false,
              size: 22,
              tooltip: 'Guardar en playlist',
              onTap: () => VyroPlaylistPickerSheet.show(context, track),
            ),
            VyroQuietIcon(
              tokens: tokens,
              icon: Icons.share_outlined,
              active: false,
              size: 22,
              tooltip: 'Compartir',
              onTap: () => shareNowPlayingTrack(track),
            ),
            // TV is a music player only: no saving tracks as downloads.
            if (!tv && track.isStreamTrack && track.shareableUrl != null)
              VyroQuietIcon(
                tokens: tokens,
                icon: Icons.download_rounded,
                active: false,
                size: 22,
                tooltip: 'Guardar en el dispositivo',
                onTap: () => downloadNowPlayingTrack(context, track, tokens),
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
            duration: nowPlayingMotion(tokens, VyroMotion.base),
            switchInCurve: VyroMotion.settle,
            child: _desktopTab == 0
                ? NowPlayingDesktopQueue(
                    key: const ValueKey('dq'),
                    tokens: tokens,
                  )
                : NowPlayingInfoPanel(
                    key: const ValueKey('di'),
                    track: track,
                    tokens: tokens,
                  ),
          ),
        ),
      ],
    );

    return NowPlayingDesktopKeys(
      onClose: () => Navigator.of(context).maybePop(),
      child: AnimatedContainer(
        duration: nowPlayingMotion(tokens, VyroMotion.slow),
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
                child: Stack(
                  children: [
                    Center(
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
                    Positioned(
                      left: 24,
                      bottom: 16,
                      child: NowPlayingNextUp(
                        tokens: tokens,
                        maxWidth: math.max(
                          200.0,
                          math.min(360.0, leftWidth - 48),
                        ),
                      ),
                    ),
                  ],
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

    final artwork = _buildArtwork(
      context,
      state,
      track,
      tokens,
      accent,
      artworkSize,
    );
    final details = NowPlayingPhoneDetails(
      state: state,
      track: track,
      tokens: tokens,
    );

    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: SizedBox(
                width: artworkSize,
                height: artworkSize,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    artwork,
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: NowPlayingNextUp(
                        tokens: tokens,
                        maxWidth: artworkSize - 20,
                        solid: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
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
          _swipeDragDx = (_swipeDragDx + details.delta.dx).clamp(-84.0, 84.0);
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
          duration: nowPlayingMotion(tokens, VyroMotion.base),
          curve: VyroMotion.snap,
          child: AnimatedContainer(
            duration: nowPlayingMotion(tokens, VyroMotion.slow),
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
              duration: nowPlayingMotion(tokens, VyroMotion.base),
              child: VyroArt(
                key: ValueKey('art_${track.path}'),
                artworkPath: track.artworkPath,
                thumbnailUrl: track.thumbnailUrl,
                size: size,
                radius: radius,
                // Full-screen cover: the only TV cover allowed above 720 px.
                cacheSize: VyroDevice.isTv ? 1080 : 900,
                fallbackIcon: Icons.music_note_rounded,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
