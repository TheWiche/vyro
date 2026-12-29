import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../../../shared/widgets/vyro_autoplay_toggle.dart';
import '../../../../../shared/widgets/vyro_pulse.dart';
import '../../bloc/music_player_cubit.dart';
import '../../bloc/music_player_state.dart';
import 'now_playing_controls.dart';
import 'now_playing_queue.dart';
import 'now_playing_queue_lift.dart';
import 'now_playing_styles.dart';

/// Bottom sheet with the reorderable "A continuación" queue.
void showNowPlayingQueueSheet(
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
    shape: nowPlayingSheetShape,
    builder: (ctx) {
      return DraggableScrollableSheet(
        initialChildSize: 0.62,
        maxChildSize: 0.9,
        minChildSize: 0.35,
        expand: false,
        builder: (_, scrollController) {
          return BlocProvider<MusicPlayerCubit>.value(
            value: cubit,
            child: _QueueSheetBody(
              cubit: cubit,
              tokens: tokens,
              scrollController: scrollController,
              sheetContext: ctx,
            ),
          );
        },
      );
    },
  );
}

class _QueueSheetBody extends StatefulWidget {
  final MusicPlayerCubit cubit;
  final VyroThemeTokens tokens;
  final ScrollController scrollController;
  final BuildContext sheetContext;

  const _QueueSheetBody({
    required this.cubit,
    required this.tokens,
    required this.scrollController,
    required this.sheetContext,
  });

  @override
  State<_QueueSheetBody> createState() => _QueueSheetBodyState();
}

class _QueueSheetBodyState extends State<_QueueSheetBody> {
  late final VyroQueueLiftController _lift;

  @override
  void initState() {
    super.initState();
    _lift = VyroQueueLiftController(cubit: widget.cubit);
  }

  @override
  void dispose() {
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = widget.cubit;
    final tokens = widget.tokens;
    final tv = VyroDevice.isTv;
    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      builder: (_, liveState) {
        return Column(
          children: [
            const VyroSheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 16, 10),
              child: LayoutBuilder(
                builder: (context, c) => Row(
                  children: [
                    // The title never wraps letter by letter: it takes what
                    // the toggle leaves and the toggle shrinks to "Auto" on
                    // narrow screens.
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'A continuación',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: nowPlayingSheetTitle(tokens),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${liveState.queue.length} canciones en la cola',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VyroTypography.bodyMedium.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    VyroAutoplayToggle(compact: c.maxWidth < 520),
                  ],
                ),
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
                  : VyroQueueLiftScope(
                      controller: _lift,
                      builder: (context, lift) => Column(
                        children: [
                          if (lift.isLifted)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: VyroQueueLiftHint(tokens: tokens),
                            ),
                          Expanded(
                            child: ReorderableListView.builder(
                              scrollController: widget.scrollController,
                              buildDefaultDragHandles: false,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              itemCount: liveState.queue.length,
                              onReorderItem: cubit.reorderQueue,
                              itemBuilder: (_, index) => VyroQueueSectionItem(
                                key: ValueKey(
                                  'qs_${index}_${liveState.queue[index].path}',
                                ),
                                tokens: tokens,
                                label: liveState.queueSectionAt(index),
                                onClear: cubit.clearUserQueue,
                                child: _buildRow(liveState, lift, index, tv),
                              ),
                            ),
                          ),
                        ],
                      ),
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
                              ? 'Seguirá con música parecida'
                              : 'Reproducción automática desactivada',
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
    );
  }

  Widget _buildRow(
    MusicPlayerState liveState,
    VyroQueueLiftController lift,
    int index,
    bool tv,
  ) {
    final cubit = widget.cubit;
    final tokens = widget.tokens;
    final item = liveState.queue[index];
    final isCurrent = index == liveState.currentIndex;
    final lifted = lift.liftedIndex == index;
    void playAndClose() {
      cubit.playQueueIndex(index);
      Navigator.of(widget.sheetContext).pop();
    }

    if (tv) {
      // TV: same row as the in-player queue (D-pad reachable Mover / Quitar).
      return NowPlayingQueueRow(
        key: ValueKey('q_${index}_${item.path}'),
        tokens: tokens,
        index: index,
        item: item,
        isCurrent: isCurrent,
        isPlaying: liveState.isPlaying,
        onPlay: playAndClose,
        onRemove: () => cubit.removeFromQueue(index),
        onLift: () => lift.toggle(index),
        lifted: lifted,
        focusNode: lift.rowNode(index),
        autofocus: isCurrent,
      );
    }

    final tile = ListTile(
      autofocus: tv && isCurrent,
      focusNode: tv ? lift.rowNode(index) : null,
      focusColor: tokens.primary.withValues(alpha: 0.22),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      leading: ReorderableDragStartListener(
        index: index,
        enabled: !tv,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!tv)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Icons.drag_indicator_rounded,
                  size: 20,
                  color: tokens.textSecondary,
                ),
              ),
            VyroArt(
              artworkPath: item.artworkPath,
              thumbnailUrl: item.thumbnailUrl,
              size: 46,
              radius: 14,
              fallbackIcon: Icons.music_note_rounded,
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
          color: isCurrent ? tokens.primary : tokens.textPrimary,
        ),
      ),
      subtitle: Text(
        item.displayArtist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: VyroTypography.bodySmall.copyWith(color: tokens.textSecondary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (lifted)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(
                Icons.swap_vert_rounded,
                size: 20,
                color: tokens.primary,
              ),
            )
          else if (isCurrent)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: VyroPulseGlyph(
                active: liveState.isPlaying,
                size: 16,
                color: tokens.primary,
              ),
            ),
          if (item.isCachedOffline)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Icon(
                Icons.offline_pin_rounded,
                size: 16,
                color: tokens.primary,
              ),
            ),
          if (tv && !isCurrent)
            IconButton(
              onPressed: playAndClose,
              tooltip: 'Reproducir esta canción',
              style: nowPlayingTvIconStyle(tokens),
              icon: Icon(
                Icons.play_arrow_rounded,
                size: 22,
                color: tokens.textSecondary,
              ),
            ),
          IconButton(
            onPressed: () => cubit.removeFromQueue(index),
            tooltip: 'Quitar de la cola',
            style: nowPlayingTvIconStyle(tokens),
            icon: Icon(
              Icons.close_rounded,
              size: 20,
              color: tokens.textSecondary,
            ),
          ),
        ],
      ),
      onTap: tv ? () => lift.toggle(index) : playAndClose,
    );

    return VyroQueueLiftVisible(
      key: ValueKey('q_${index}_${item.path}'),
      lifted: lifted,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: lifted
              ? tokens.elevated
              : (isCurrent
                    ? tokens.primary.withValues(alpha: 0.12)
                    : Colors.transparent),
          borderRadius: lifted ? null : BorderRadius.circular(20),
          shape: lifted
              ? RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: tokens.primary, width: 2),
                )
              : null,
          elevation: lifted ? 6 : 0,
          clipBehavior: Clip.antiAlias,
          child: tile,
        ),
      ),
    );
  }
}
