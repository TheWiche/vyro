import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';
import '../../core/theme/vyro_typography.dart';
import '../../features/music_player/data/models/vyro_audio_track.dart';
import '../../features/music_player/presentation/bloc/music_player_cubit.dart';
import '../../features/music_player/presentation/bloc/music_player_state.dart';
import '../widgets/vyro_art.dart';
import '../widgets/vyro_pulse.dart';
import '../widgets/vyro_track_waveform.dart';

/// Right-hand "now playing" column for wide desktop windows. Width comes from
/// the parent (380 by design); it fills the height it is given.
class VyroDesktopNowPanel extends StatelessWidget {
  final VoidCallback onOpenFullPlayer;
  final VoidCallback onOpenEqualizer;
  final VoidCallback onOpenQueue;

  const VyroDesktopNowPanel({
    super.key,
    required this.onOpenFullPlayer,
    required this.onOpenEqualizer,
    required this.onOpenQueue,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final base = tokens.isDark
        ? Color.lerp(tokens.background, tokens.surface, 0.6)!
        : tokens.surface;

    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (prev, curr) =>
          prev.currentTrack?.path != curr.currentTrack?.path,
      builder: (context, state) {
        final track = state.currentTrack;
        if (track == null) {
          return ColoredBox(color: base, child: _EmptyNow(tokens: tokens));
        }
        return VyroTint(
          artworkPath: track.artworkPath,
          thumbnailUrl: track.thumbnailUrl,
          builder: (context, tint) {
            final top = tint == null ? base : Color.lerp(base, tint, 0.18)!;
            return DecoratedBox(
              decoration: BoxDecoration(
                color: base,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [top, base],
                  stops: const [0.0, 0.55],
                ),
              ),
              child: _NowContent(
                track: track,
                tokens: tokens,
                onOpenFullPlayer: onOpenFullPlayer,
                onOpenEqualizer: onOpenEqualizer,
                onOpenQueue: onOpenQueue,
              ),
            );
          },
        );
      },
    );
  }
}

class _EmptyNow extends StatelessWidget {
  final VyroThemeTokens tokens;
  const _EmptyNow({required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: tokens.elevated,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Center(
                child: VyroPulseGlyph(
                  active: false,
                  size: 36,
                  color: tokens.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Nada sonando',
              style: VyroTypography.headingSmall.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Elige algo en Descubrir',
              textAlign: TextAlign.center,
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NowContent extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final VoidCallback onOpenFullPlayer;
  final VoidCallback onOpenEqualizer;
  final VoidCallback onOpenQueue;

  const _NowContent({
    required this.track,
    required this.tokens,
    required this.onOpenFullPlayer,
    required this.onOpenEqualizer,
    required this.onOpenQueue,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicPlayerCubit>();

    return LayoutBuilder(
      builder: (context, c) {
        final artSize = (c.maxWidth - 48).clamp(120.0, 520.0);
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
          children: [
            Center(
              child: _HoverScale(
                onTap: onOpenFullPlayer,
                semanticLabel: 'Abrir reproductor',
                child: VyroArt(
                  artworkPath: track.artworkPath,
                  thumbnailUrl: track.thumbnailUrl,
                  size: artSize,
                  radius: 28,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              track.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.headingSmall.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w800,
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
                fontSize: 14,
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            _Scrubber(track: track, tokens: tokens),
            const SizedBox(height: 12),
            _Transport(tokens: tokens),
            const SizedBox(height: 12),
            _QuietRow(
              track: track,
              tokens: tokens,
              onOpenEqualizer: onOpenEqualizer,
              onOpenQueue: onOpenQueue,
            ),
            const SizedBox(height: 20),
            _UpNext(tokens: tokens, cubit: cubit),
          ],
        );
      },
    );
  }
}

class _HoverScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final String semanticLabel;

  const _HoverScale({
    required this.child,
    required this.onTap,
    required this.semanticLabel,
  });

  @override
  State<_HoverScale> createState() => _HoverScaleState();
}

class _HoverScaleState extends State<_HoverScale> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _hovered ? 1.02 : 1.0,
            duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.base,
            curve: VyroMotion.settle,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

String _fmt(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final m = total ~/ 60;
  final s = total % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

class _Scrubber extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;

  const _Scrubber({required this.track, required this.tokens});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (prev, curr) =>
          prev.isBuffering != curr.isBuffering ||
          prev.duration != curr.duration ||
          (prev.progress * 400).round() != (curr.progress * 400).round() ||
          prev.position.inSeconds != curr.position.inSeconds,
      builder: (context, state) {
        final cubit = context.read<MusicPlayerCubit>();
        final totalMs = state.duration.inMilliseconds > track.durationMs
            ? state.duration.inMilliseconds
            : track.durationMs;
        final total = Duration(milliseconds: totalMs < 0 ? 0 : totalMs);
        var remaining = total - state.position;
        if (remaining.isNegative) remaining = Duration.zero;
        final labelStyle = VyroTypography.metricSmall.copyWith(
          fontSize: 11,
          color: tokens.textSecondary,
        );

        return Column(
          children: [
            VyroTrackWaveform(
              track: track,
              progress: state.progress,
              height: 44,
              barWidth: 3,
              gap: 3,
              loading: state.isBuffering,
              onChangeEnd: (fraction) {
                if (totalMs <= 0) return;
                cubit.seekTo(
                  Duration(milliseconds: (fraction * totalMs).round()),
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_fmt(state.position), style: labelStyle),
                Text(
                  totalMs > 0 ? '-${_fmt(remaining)}' : '--:--',
                  style: labelStyle,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Transport extends StatelessWidget {
  final VyroThemeTokens tokens;
  const _Transport({required this.tokens});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (prev, curr) =>
          prev.isPlaying != curr.isPlaying ||
          prev.shuffleEnabled != curr.shuffleEnabled ||
          prev.repeatMode != curr.repeatMode,
      builder: (context, state) {
        final cubit = context.read<MusicPlayerCubit>();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              onPressed: cubit.toggleShuffle,
              tooltip: 'Aleatorio',
              icon: Icon(
                Icons.shuffle_rounded,
                size: 22,
                color: state.shuffleEnabled
                    ? tokens.primary
                    : tokens.textSecondary,
              ),
            ),
            IconButton(
              onPressed: cubit.previousTrack,
              tooltip: 'Anterior',
              icon: Icon(
                Icons.skip_previous_rounded,
                size: 32,
                color: tokens.textPrimary,
              ),
            ),
            _PlayMorph(
              playing: state.isPlaying,
              tokens: tokens,
              onTap: cubit.togglePlayPause,
            ),
            IconButton(
              onPressed: cubit.nextTrack,
              tooltip: 'Siguiente',
              icon: Icon(
                Icons.skip_next_rounded,
                size: 32,
                color: tokens.textPrimary,
              ),
            ),
            IconButton(
              onPressed: cubit.cycleRepeatMode,
              tooltip: 'Repetir',
              icon: Icon(
                state.repeatMode == VyroRepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                size: 22,
                color: state.repeatMode != VyroRepeatMode.off
                    ? tokens.primary
                    : tokens.textSecondary,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 64px circle when paused, squircle when playing.
class _PlayMorph extends StatelessWidget {
  final bool playing;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _PlayMorph({
    required this.playing,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: playing ? 'Pausar' : 'Reproducir',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.base,
            curve: VyroMotion.snap,
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: tokens.primary,
              borderRadius: BorderRadius.circular(playing ? 22 : 32),
            ),
            child: AnimatedSwitcher(
              duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.fast,
              child: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                key: ValueKey(playing),
                color: tokens.onPrimary,
                size: 34,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuietRow extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final VoidCallback onOpenEqualizer;
  final VoidCallback onOpenQueue;

  const _QuietRow({
    required this.track,
    required this.tokens,
    required this.onOpenEqualizer,
    required this.onOpenQueue,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (prev, curr) =>
          prev.favoritePaths != curr.favoritePaths ||
          prev.equalizerEnabled != curr.equalizerEnabled,
      builder: (context, state) {
        final cubit = context.read<MusicPlayerCubit>();
        final isFav = state.favoritePaths.contains(track.path);
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: () => cubit.toggleFavorite(track.path),
              tooltip: isFav ? 'Quitar de favoritos' : 'Añadir a favoritos',
              icon: Icon(
                isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                size: 22,
                color: isFav ? tokens.primary : tokens.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            IconButton(
              onPressed: onOpenQueue,
              tooltip: 'Cola',
              icon: Icon(
                Icons.queue_music_rounded,
                size: 22,
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            IconButton(
              onPressed: onOpenEqualizer,
              tooltip: 'Ecualizador',
              icon: Icon(
                Icons.equalizer_rounded,
                size: 22,
                color: state.equalizerEnabled
                    ? tokens.primary
                    : tokens.textSecondary,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _UpNext extends StatelessWidget {
  final VyroThemeTokens tokens;
  final MusicPlayerCubit cubit;

  const _UpNext({required this.tokens, required this.cubit});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (prev, curr) =>
          prev.queue != curr.queue || prev.currentIndex != curr.currentIndex,
      builder: (context, state) {
        final start = state.currentIndex + 1;
        final end = (start + 6).clamp(0, state.queue.length);
        if (start >= end) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'A continuación',
              style: VyroTypography.headingSmall.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            for (var i = start; i < end; i++) ...[
              if (state.queueSectionAt(i) case final section?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
                  child: Text(
                    section,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.bodySmall.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              _UpNextRow(
                track: state.queue[i],
                tokens: tokens,
                onTap: () => cubit.playQueueIndex(i),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _UpNextRow extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _UpNextRow({
    required this.track,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Reproducir ${track.title}',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          hoverColor: tokens.textPrimary.withValues(alpha: 0.06),
          splashColor: tokens.primary.withValues(alpha: 0.10),
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: [
                VyroArt(
                  artworkPath: track.artworkPath,
                  thumbnailUrl: track.thumbnailUrl,
                  size: 44,
                  radius: 12,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.label.copyWith(
                          fontSize: 14,
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.bodySmall.copyWith(
                          fontSize: 12,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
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
