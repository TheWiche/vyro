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
              LayoutBuilder(
                builder: (context, c) => Row(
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
                    VyroAutoplayToggle(compact: c.maxWidth < 420),
                  ],
                ),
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
                        padding: const EdgeInsets.only(bottom: 8),
                        itemCount: state.queue.length,
                        onReorderItem: cubit.reorderQueue,
                        itemBuilder: (_, index) {
                          final item = state.queue[index];
                          final row = NowPlayingQueueRow(
                            tokens: tokens,
                            index: index,
                            item: item,
                            isCurrent: index == state.currentIndex,
                            isPlaying: state.isPlaying,
                            onPlay: () => cubit.playQueueIndex(index),
                            onRemove: () => cubit.removeFromQueue(index),
                            onLift: tv ? () => lift.toggle(index) : null,
                            lifted: lift.liftedIndex == index,
                            focusNode: tv ? lift.rowNode(index) : null,
                          );
                          return VyroQueueSectionItem(
                            key: ValueKey('dq_${index}_${item.path}'),
                            tokens: tokens,
                            label: state.queueSectionAt(index),
                            onClear: cubit.clearUserQueue,
                            child: SizedBox(height: _rowExtent, child: row),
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

/// A queue row with the heading of its stretch above it, when it opens one.
class VyroQueueSectionItem extends StatelessWidget {
  final VyroThemeTokens tokens;
  final String? label;

  /// Offered beside the hand-made queue only.
  final VoidCallback onClear;
  final Widget child;

  const VyroQueueSectionItem({
    super.key,
    required this.tokens,
    required this.label,
    required this.onClear,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    if (label == null) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
              ),
              if (label == 'En la cola')
                TextButton(
                  onPressed: onClear,
                  child: Text(
                    'Borrar cola',
                    style: VyroTypography.label.copyWith(
                      fontSize: 12,
                      color: tokens.primary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        child,
      ],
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

  /// TV only: picks the row up / drops it for D-pad reordering. Shown as its
  /// own "Mover" button next to the row; Select on the row itself plays it.
  final VoidCallback? onLift;

  /// TV only: the row is picked up and being moved with the D-pad.
  final bool lifted;
  final FocusNode? focusNode;
  final bool autofocus;

  const NowPlayingQueueRow({
    super.key,
    required this.tokens,
    required this.index,
    required this.item,
    required this.isCurrent,
    required this.isPlaying,
    required this.onPlay,
    required this.onRemove,
    this.onLift,
    this.lifted = false,
    this.focusNode,
    this.autofocus = false,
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
    final onTap = widget.onPlay;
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
              // On TV the actions live OUTSIDE the focus target (see below): a
              // button nested in the row can never be reached with the D-pad
              // because directional focus only looks for targets beside the
              // current one, not inside it.
              if (!tv)
                Visibility(
                  visible: _hover,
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
      row = Row(
        children: [
          Expanded(
            child: VyroFocusable(
              focusNode: widget.focusNode,
              autofocus: widget.autofocus,
              onTap: onTap,
              borderRadius: 16,
              focusScale: 1.0,
              ringWidth: 2,
              semanticLabel: item.title,
              child: row,
            ),
          ),
          const SizedBox(width: 6),
          if (widget.onLift != null)
            NowPlayingQueueRowAction(
              tokens: tokens,
              icon: widget.lifted
                  ? Icons.check_rounded
                  : Icons.swap_vert_rounded,
              label: widget.lifted ? 'Soltar aquí' : 'Mover de lugar',
              onTap: widget.onLift!,
            ),
          NowPlayingQueueRowAction(
            tokens: tokens,
            icon: Icons.close_rounded,
            label: 'Quitar de la cola',
            onTap: widget.onRemove,
          ),
        ],
      );
    }
    return VyroQueueLiftVisible(
      lifted: lifted,
      child: Padding(padding: const EdgeInsets.only(bottom: 4), child: row),
    );
  }
}

/// Small round D-pad target that sits beside a TV queue row (Mover / Quitar).
/// 48 dp, same double focus ring as every other TV control.
class NowPlayingQueueRowAction extends StatelessWidget {
  final VyroThemeTokens tokens;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const NowPlayingQueueRowAction({
    super.key,
    required this.tokens,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return VyroFocusable(
      onTap: onTap,
      borderRadius: 24,
      focusScale: 1.0,
      ringWidth: 2,
      semanticLabel: label,
      child: Tooltip(
        message: label,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, size: 22, color: tokens.textSecondary),
        ),
      ),
    );
  }
}
