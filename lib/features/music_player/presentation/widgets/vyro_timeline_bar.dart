import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/vyro_track_waveform.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';

/// Waveform scrubber: the VYRO signature progress bar. Listens only to
/// position, duration, buffering and track changes so 250ms ticks never
/// rebuild parent screens. Read-only on TV (see the skip buttons there).
class VyroTimelineBar extends StatefulWidget {
  final VyroThemeTokens tokens;
  final bool compact;

  /// Overrides the waveform height (non-compact only), e.g. desktop stage.
  final double? waveHeight;

  const VyroTimelineBar({
    super.key,
    required this.tokens,
    this.compact = false,
    this.waveHeight,
  });

  @override
  State<VyroTimelineBar> createState() => _VyroTimelineBarState();
}

class _VyroTimelineBarState extends State<VyroTimelineBar> {
  double? _scrubFraction;
  bool _isCommittingSeek = false;

  TextStyle _timeStyle({double size = 12}) => VyroTypography.label.copyWith(
    fontSize: size,
    fontWeight: FontWeight.w600,
    color: widget.tokens.textSecondary,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (prev, curr) =>
          prev.position != curr.position ||
          prev.duration != curr.duration ||
          prev.isBuffering != curr.isBuffering ||
          prev.currentTrack?.path != curr.currentTrack?.path,
      builder: (context, state) {
        final trackDurationMs = state.currentTrack?.durationMs ?? 0;
        final totalMs = math.max(
          state.duration.inMilliseconds,
          trackDurationMs,
        );
        final canSeek = totalMs > 0;
        // TV is not scrubbable: the remote uses the -10 s / +10 s buttons.
        final canScrub = canSeek && !VyroDevice.isTv;

        final livePosMs = state.position.inMilliseconds.clamp(0, totalMs);
        final fraction =
            _scrubFraction ??
            (canSeek ? (livePosMs / totalMs).clamp(0.0, 1.0) : 0.0);
        final shownMs = (fraction * totalMs).round();
        final remainingMs = math.max(0, totalMs - shownMs);

        final waveform = VyroTrackWaveform(
          track: state.currentTrack,
          seed: state.currentTrack?.path ?? 'vyro',
          progress: fraction,
          height: widget.compact ? 28 : (widget.waveHeight ?? 56),
          barWidth: widget.compact ? 2 : 3,
          gap: widget.compact ? 2 : 3,
          playedColor: widget.tokens.primary,
          loading: state.isBuffering,
          onChanged: canScrub
              ? (f) => setState(() => _scrubFraction = f)
              : null,
          onChangeEnd: canScrub
              ? (f) async {
                  if (_isCommittingSeek) return;
                  _isCommittingSeek = true;
                  setState(() => _scrubFraction = f);
                  await context.read<MusicPlayerCubit>().seekTo(
                    Duration(milliseconds: (f * totalMs).round()),
                  );
                  if (mounted) {
                    setState(() {
                      _scrubFraction = null;
                      _isCommittingSeek = false;
                    });
                  }
                }
              : null,
        );

        final elapsed = Text(
          Formatters.formatDuration(Duration(milliseconds: shownMs)),
          style: _timeStyle(size: widget.compact ? 11 : 12),
        );
        final remaining = Text(
          canSeek
              ? '-${Formatters.formatDuration(Duration(milliseconds: remainingMs))}'
              : '--:--',
          style: _timeStyle(size: widget.compact ? 11 : 12),
        );

        if (widget.compact) {
          return Row(
            children: [
              elapsed,
              const SizedBox(width: 8),
              Expanded(child: waveform),
              const SizedBox(width: 8),
              remaining,
            ],
          );
        }

        return Column(
          children: [
            waveform,
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [elapsed, remaining],
            ),
          ],
        );
      },
    );
  }
}
