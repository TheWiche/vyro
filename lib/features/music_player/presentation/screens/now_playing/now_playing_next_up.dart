import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../data/models/vyro_audio_track.dart';
import '../../bloc/music_player_cubit.dart';
import '../../bloc/music_player_state.dart';
import 'now_playing_styles.dart';

/// Remaining time at which the "Siguiente" card shows up.
const Duration kNowPlayingNextUpWindow = Duration(seconds: 15);

/// Tracks shorter than this never show the card (it would cover the song).
const Duration kNowPlayingNextUpMinTrack = Duration(seconds: 30);

/// The track the card announces, or null when nothing should be shown: the
/// song is not in its last [kNowPlayingNextUpWindow], or it will not simply
/// continue into another one (repeat-one, sleep after track, last track...).
/// Uses the cubit's own "what plays next" plan, so it matches the gapless
/// preload and shuffle.
VyroAudioTrack? nowPlayingNextUpFor(
  MusicPlayerCubit cubit,
  MusicPlayerState state,
) {
  final track = state.currentTrack;
  if (track == null || state.queue.length < 2) return null;
  if (state.repeatMode == VyroRepeatMode.one || state.sleepAfterCurrentTrack) {
    return null;
  }
  final totalMs = math.max(state.duration.inMilliseconds, track.durationMs);
  if (totalMs < kNowPlayingNextUpMinTrack.inMilliseconds) return null;
  final remainingMs = totalMs - state.position.inMilliseconds;
  if (remainingMs <= 0 ||
      remainingMs > kNowPlayingNextUpWindow.inMilliseconds) {
    return null;
  }
  return cubit.upNextTrack;
}

/// Small decorative "Siguiente" card (cover, title, artist) that slides in
/// during the last seconds of a song. Not focusable: it is only announced to
/// screen readers (live region). Rebuilds only when the announced track
/// changes, never on position ticks.
class NowPlayingNextUp extends StatelessWidget {
  final VyroThemeTokens tokens;
  final double maxWidth;

  /// Opaque background (used over the cover on phones).
  final bool solid;

  const NowPlayingNextUp({
    super.key,
    required this.tokens,
    this.maxWidth = 340,
    this.solid = false,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicPlayerCubit>();
    return BlocSelector<MusicPlayerCubit, MusicPlayerState, VyroAudioTrack?>(
      selector: (state) => nowPlayingNextUpFor(cubit, state),
      builder: (context, next) => _NextUpHost(
        next: next,
        tokens: tokens,
        maxWidth: maxWidth,
        solid: solid,
      ),
    );
  }
}

/// Fades / slides the card in while [next] is set and out when it clears,
/// keeping the last track on screen during the fade-out. One controller, no
/// looping animation; nothing is mounted while idle.
class _NextUpHost extends StatefulWidget {
  final VyroAudioTrack? next;
  final VyroThemeTokens tokens;
  final double maxWidth;
  final bool solid;

  const _NextUpHost({
    required this.next,
    required this.tokens,
    required this.maxWidth,
    required this.solid,
  });

  @override
  State<_NextUpHost> createState() => _NextUpHostState();
}

class _NextUpHostState extends State<_NextUpHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  VyroAudioTrack? _track;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: VyroMotion.base);
    _curve = CurvedAnimation(
      parent: _controller,
      curve: VyroMotion.settle,
      reverseCurve: Curves.easeIn,
    );
    _track = widget.next;
    if (_track != null) _controller.value = 1;
  }

  @override
  void didUpdateWidget(_NextUpHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = nowPlayingMotion(widget.tokens, VyroMotion.base);
    final next = widget.next;
    if (next != null) {
      _track = next;
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, _) {
        final track = _track;
        if (track == null || (widget.next == null && _controller.isDismissed)) {
          return const SizedBox.shrink();
        }
        return FadeTransition(
          opacity: _curve,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.3),
              end: Offset.zero,
            ).animate(_curve),
            child: _NextUpCard(
              key: ValueKey('next_up_${track.path}'),
              track: track,
              tokens: widget.tokens,
              maxWidth: widget.maxWidth,
              solid: widget.solid,
            ),
          ),
        );
      },
    );
  }
}

class _NextUpCard extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final double maxWidth;
  final bool solid;

  const _NextUpCard({
    super.key,
    required this.track,
    required this.tokens,
    required this.maxWidth,
    required this.solid,
  });

  @override
  Widget build(BuildContext context) {
    final tv = VyroDevice.isTv;
    final art = tv ? 56.0 : 48.0;
    final card = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: solid
              ? tokens.elevated
              : tokens.elevated.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tokens.primary.withValues(alpha: 0.28)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              VyroArt(
                artworkPath: track.artworkPath,
                thumbnailUrl: track.thumbnailUrl,
                size: art,
                radius: 12,
                fallbackIcon: Icons.music_note_rounded,
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Siguiente',
                        maxLines: 1,
                        style: VyroTypography.label.copyWith(
                          fontSize: tv ? 13 : 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: tokens.primary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.label.copyWith(
                          fontSize: tv ? 18 : 14,
                          color: tokens.textPrimary,
                        ),
                      ),
                      Text(
                        track.displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.bodySmall.copyWith(
                          fontSize: tv ? 15 : 12,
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
    );
    return IgnorePointer(
      child: ExcludeFocus(
        child: Semantics(
          container: true,
          liveRegion: true,
          label: 'Siguiente: ${track.title}',
          child: ExcludeSemantics(child: card),
        ),
      ),
    );
  }
}

/// Cheap cross-fade (+ tiny rise) used when the song changes, so the title
/// and artist never pop. Uses plain opacity/translation only (TV safe).
class NowPlayingSwap extends StatelessWidget {
  final Object id;
  final Widget child;
  final VyroThemeTokens tokens;
  final AlignmentGeometry alignment;

  const NowPlayingSwap({
    super.key,
    required this.id,
    required this.tokens,
    required this.child,
    this.alignment = Alignment.centerLeft,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: nowPlayingMotion(tokens, VyroMotion.base),
      switchInCurve: VyroMotion.settle,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.12),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) =>
          Stack(alignment: alignment, children: [...previous, ?current]),
      child: KeyedSubtree(key: ValueKey('swap_$id'), child: child),
    );
  }
}
