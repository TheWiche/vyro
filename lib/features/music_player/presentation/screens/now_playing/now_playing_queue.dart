import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../../../shared/widgets/vyro_autoplay_toggle.dart';
import '../../../../../shared/widgets/vyro_focusable.dart';
import '../../../../../shared/widgets/vyro_pulse.dart';
import '../../../data/models/vyro_audio_track.dart';
import '../../bloc/music_player_cubit.dart';
import '../../bloc/music_player_state.dart';
import 'now_playing_queue_lift.dart';
import 'now_playing_styles.dart';

/// Desktop queue: reorderable rows with hover state, art 48 and pulse glyph
/// on the current track. On TV, Select lifts a row to reorder it with the
/// D-pad (see [VyroQueueLiftController]).
class NowPlayingDesktopQueue extends StatefulWidget {
  final VyroThemeTokens tokens;

  const NowPlayingDesktopQueue({super.key, required this.tokens});

  @override
  State<NowPlayingDesktopQueue> createState() => _NowPlayingDesktopQueueState();
}

class _NowPlayingDesktopQueueState extends State<NowPlayingDesktopQueue> {
  static const double _rowExtent = 64;
  late final ScrollController _scroll;
  late final VyroQueueLiftController _lift;

  @override
  void initState() {
    super.initState();
    final cubit = context.read<MusicPlayerCubit>();
    final idx = cubit.state.currentIndex;
    _scroll = ScrollController(
      initialScrollOffset: math.max(0, (idx - 1) * _rowExtent),
    );
    _lift = VyroQueueLiftController(cubit: cubit);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final cubit = context.read<MusicPlayerCubit>();
    final tv = VyroDevice.isTv;
    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (p, c) =>
          p.queue != c.queue ||
          p.currentIndex != c.currentIndex ||
          p.isPlaying != c.isPlaying ||
          p.autoRadioEnabled != c.autoRadioEnabled ||
          p.isLoadingRadio != c.isLoadingRadio,
      builder: (context, state) {
        return VyroQueueLiftScope(
          controller: _lift,
          builder: (context, lift) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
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
                  const Flexible(flex: 2, child: VyroAutoplayToggle()),
                ],
              ),
              const SizedBox(height: 6),
              if (lift.isLifted) VyroQueueLiftHint(tokens: tokens),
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
                          return NowPlayingQueueRow(
                            key: ValueKey('dq_${index}_${item.path}'),
                            tokens: tokens,
                            index: index,
                            item: item,
                            isCurrent: index == state.currentIndex,
                            isPlaying: state.isPlaying,
                            onPlay: () => cubit.playQueueIndex(index),
                            onRemove: () => cubit.removeFromQueue(index),
                            onActivate: tv ? () => lift.toggle(index) : null,
                            lifted: lift.liftedIndex == index,
                            focusNode: tv ? lift.rowNode(index) : null,
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class NowPlayingQueueRow extends StatefulWidget {
  final VyroThemeTokens tokens;
  final int index;
  final VyroAudioTrack item;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  /// TV only: Select action (lifts / drops the row). Falls back to [onPlay].
  final VoidCallback? onActivate;

  /// TV only: the row is picked up and being moved with the D-pad.
  final bool lifted;
  final FocusNode? focusNode;

  const NowPlayingQueueRow({
    super.key,
    required this.tokens,
    required this.index,
    required this.item,
    required this.isCurrent,
    required this.isPlaying,
    required this.onPlay,
    required this.onRemove,
    this.onActivate,
    this.lifted = false,
    this.focusNode,
  });

  @override
  State<NowPlayingQueueRow> createState() => _NowPlayingQueueRowState();
}

class _NowPlayingQueueRowState extends State<NowPlayingQueueRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final item = widget.item;
    final isCurrent = widget.isCurrent;
    final lifted = widget.lifted;
    final bg = lifted
        ? tokens.elevated
        : isCurrent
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
    } else if (lifted) {
      lead = Icon(Icons.swap_vert_rounded, size: 20, color: tokens.primary);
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
    final onTap = widget.onActivate ?? widget.onPlay;
    Widget row = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: nowPlayingMotion(tokens, VyroMotion.fast),
          curve: VyroMotion.settle,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: lifted ? Border.all(color: tokens.primary, width: 2) : null,
            boxShadow: lifted
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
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
                // Fixed 64 dp rows: cap the text scale so two lines always fit.
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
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
              if (tv && !isCurrent)
                IconButton(
                  onPressed: widget.onPlay,
                  tooltip: 'Reproducir esta canción',
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  padding: EdgeInsets.zero,
                  style: nowPlayingTvIconStyle(tokens),
                  icon: Icon(
                    Icons.play_arrow_rounded,
                    size: 22,
                    color: tokens.textSecondary,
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
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  padding: EdgeInsets.zero,
                  style: nowPlayingTvIconStyle(tokens),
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
        focusNode: widget.focusNode,
        onTap: onTap,
        onLongPress: widget.onRemove,
        borderRadius: 16,
        focusScale: 1.0,
        ringWidth: 2,
        semanticLabel: item.title,
        child: row,
      );
    }
    return VyroQueueLiftVisible(
      lifted: lifted,
      child: Padding(padding: const EdgeInsets.only(bottom: 4), child: row),
    );
  }
}
