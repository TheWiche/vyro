import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';

/// Isolated interactive timeline scrubber that listens only to position,
/// duration, buffering, and active track changes so 250ms ticks never rebuild parent screens.
class VyroTimelineBar extends StatefulWidget {
  final VyroThemeTokens tokens;
  final bool compact;

  const VyroTimelineBar({
    super.key,
    required this.tokens,
    this.compact = false,
  });

  @override
  State<VyroTimelineBar> createState() => _VyroTimelineBarState();
}

class _VyroTimelineBarState extends State<VyroTimelineBar> {
  double? _scrubValueMs;
  bool _isCommittingSeek = false;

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
        final resolvedDurationMs = math.max(
          state.duration.inMilliseconds,
          trackDurationMs,
        );
        final totalMs =
            resolvedDurationMs > 0 ? resolvedDurationMs.toDouble() : 1.0;
        final sliderValueMs =
            (_scrubValueMs ?? state.position.inMilliseconds.toDouble())
                .clamp(0.0, totalMs);
        final displayDuration = Duration(milliseconds: resolvedDurationMs);

        final sliderTheme = SliderTheme.of(context).copyWith(
          trackHeight: widget.compact ? 3 : 4,
          thumbShape: RoundSliderThumbShape(
            enabledThumbRadius: widget.compact ? 5 : 7,
          ),
          overlayShape: RoundSliderOverlayShape(
            overlayRadius: widget.compact ? 11 : 15,
          ),
          activeTrackColor: widget.tokens.primary,
          inactiveTrackColor: widget.tokens.progressTrack,
          thumbColor: widget.tokens.primary,
        );

        final sliderWidget = SliderTheme(
          data: sliderTheme,
          child: Slider(
            value: sliderValueMs,
            min: 0,
            max: totalMs,
            onChanged: resolvedDurationMs > 0
                ? (val) => setState(() => _scrubValueMs = val)
                : null,
            onChangeEnd: (val) async {
              if (_isCommittingSeek || resolvedDurationMs <= 0) return;
              _isCommittingSeek = true;
              setState(() => _scrubValueMs = val);
              await context
                  .read<MusicPlayerCubit>()
                  .seekTo(Duration(milliseconds: val.round()));
              if (mounted) {
                setState(() {
                  _scrubValueMs = null;
                  _isCommittingSeek = false;
                });
              }
            },
          ),
        );

        if (widget.compact) {
          return Row(
            children: [
              Text(
                Formatters.formatDuration(
                  Duration(milliseconds: sliderValueMs.round()),
                ),
                style: VyroTypography.metricSmall.copyWith(
                  fontSize: 11,
                  color: widget.tokens.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 22,
                  child: sliderWidget,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                Formatters.formatDuration(displayDuration),
                style: VyroTypography.metricSmall.copyWith(
                  fontSize: 11,
                  color: widget.tokens.textSecondary,
                ),
              ),
            ],
          );
        }

        return Column(
          children: [
            sliderWidget,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    Formatters.formatDuration(
                      Duration(milliseconds: sliderValueMs.round()),
                    ),
                    style: VyroTypography.metricSmall.copyWith(
                      color: widget.tokens.textSecondary,
                    ),
                  ),
                  if (state.isBuffering)
                    Text(
                      'Cargando...',
                      style: VyroTypography.metricSmall.copyWith(
                        color: widget.tokens.primary,
                      ),
                    ),
                  Text(
                    Formatters.formatDuration(displayDuration),
                    style: VyroTypography.metricSmall.copyWith(
                      color: widget.tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
