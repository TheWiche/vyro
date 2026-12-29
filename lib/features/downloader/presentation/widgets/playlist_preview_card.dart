import 'dart:math';
import 'package:flutter/material.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/vyro_card.dart';
import '../../data/models/playlist_preview.dart';
import 'vyro_tv_focus_ring.dart';

/// Displays a live-streaming YouTube or Spotify playlist with per-track selection,
/// inline filtering for large 100-song lists, "Select all" toggle, and single-track
/// quick download in VYRO's Obsidian + Mint Pulse identity.
class PlaylistPreviewCard extends StatefulWidget {
  final PlaylistPreview playlist;
  final VoidCallback onClear;
  final ValueChanged<String> onToggleItem;
  final ValueChanged<bool> onToggleAll;
  final ValueChanged<String> onDownloadSingle;

  /// Saves the selected songs as a list of the app, without downloading.
  final VoidCallback? onCreateList;

  const PlaylistPreviewCard({
    super.key,
    required this.playlist,
    required this.onClear,
    required this.onToggleItem,
    required this.onToggleAll,
    required this.onDownloadSingle,
    this.onCreateList,
  });

  @override
  State<PlaylistPreviewCard> createState() => _PlaylistPreviewCardState();
}

class _PlaylistPreviewCardState extends State<PlaylistPreviewCard> {
  final TextEditingController _filterController = TextEditingController();
  String _query = '';

  @override
  void didUpdateWidget(covariant PlaylistPreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlist.sourceUrl != widget.playlist.sourceUrl) {
      _filterController.clear();
      _query = '';
    }
  }

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final playlist = widget.playlist;
    final cleanQuery = _query.trim().toLowerCase();
    final visibleItems = cleanQuery.isEmpty
        ? playlist.items
        : playlist.items
              .where(
                (item) =>
                    item.title.toLowerCase().contains(cleanQuery) ||
                    item.artist.toLowerCase().contains(cleanQuery),
              )
              .toList();

    final listHeight = visibleItems.isEmpty
        ? 88.0
        : min(320.0, max(64.0, visibleItems.length * 64.0));

    return VyroCard(
      padding: const EdgeInsets.all(14),
      borderRadius: const BorderRadius.all(Radius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Playlist header ────────────────────────────────────────────────
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: VyroDimensions.radiusLarge,
                child: Container(
                  width: 60,
                  height: 60,
                  color: tokens.elevated,
                  child:
                      playlist.thumbnailUrl != null &&
                          playlist.thumbnailUrl!.isNotEmpty
                      ? Image.network(
                          playlist.thumbnailUrl!,
                          fit: BoxFit.cover,
                          cacheWidth: 120,
                          cacheHeight: 120,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.queue_music_rounded,
                            color: tokens.primary,
                            size: 26,
                          ),
                        )
                      : Icon(
                          Icons.queue_music_rounded,
                          color: tokens.primary,
                          size: 26,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: VyroTypography.headingSmall.copyWith(
                        fontSize: 15,
                        color: tokens.textPrimary,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      playlist.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyroTypography.bodySmall.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          playlist.platformLabel,
                          style: VyroTypography.bodySmall.copyWith(
                            fontSize: 11,
                            color: tokens.textSecondary,
                          ),
                        ),
                        Text(
                          playlist.expectedTotalCount != null &&
                                  playlist.expectedTotalCount! >
                                      playlist.items.length &&
                                  playlist.isLoadingItems
                              ? '${playlist.items.length} / ${playlist.expectedTotalCount} canciones'
                              : '${playlist.items.length} canciones',
                          style: VyroTypography.bodySmall.copyWith(
                            fontSize: 11,
                            color: tokens.textSecondary,
                          ),
                        ),
                        if (playlist.isLoadingItems)
                          SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: tokens.primary,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              VyroTvFocusRing(
                radius: 28,
                child: IconButton(
                  onPressed: widget.onClear,
                  tooltip: 'Quitar',
                  constraints: BoxConstraints(
                    minWidth: vyroTvMinTarget(44),
                    minHeight: vyroTvMinTarget(44),
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          if (playlist.items.length > 8) ...[
            VyroTvFocusRing(
              radius: 14,
              child: TextField(
                controller: _filterController,
                onChanged: (v) => setState(() => _query = v),
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: tokens.elevated,
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                    borderSide: BorderSide.none,
                  ),
                  hintText: 'Buscar en la lista',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: tokens.textSecondary,
                  ),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _filterController.clear();
                            setState(() => _query = '');
                          },
                          icon: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: tokens.textSecondary,
                          ),
                        )
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],

          if (widget.onCreateList != null) ...[
            VyroTvFocusRing(
              radius: 20,
              child: FilledButton.tonalIcon(
                onPressed:
                    playlist.isLoadingItems || playlist.selectedCount == 0
                    ? null
                    : widget.onCreateList,
                icon: const Icon(Icons.playlist_add_rounded, size: 20),
                label: const Text('Crear lista en VYRO'),
              ),
            ),
            const SizedBox(height: 8),
          ],

          // ── Selection bar ──────────────────────────────────────────────────
          Row(
            children: [
              VyroTvFocusRing(
                radius: 10,
                child: InkWell(
                  onTap: playlist.items.isEmpty
                      ? null
                      : () => widget.onToggleAll(!playlist.allSelected),
                  borderRadius: VyroDimensions.radiusSmall,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          playlist.allSelected
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 19,
                          color: playlist.allSelected
                              ? tokens.primary
                              : tokens.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          playlist.allSelected
                              ? 'Deseleccionar todas'
                              : 'Seleccionar todas',
                          style: VyroTypography.bodySmall.copyWith(
                            fontWeight: FontWeight.w600,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '${playlist.selectedCount} seleccionadas',
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // ── Track rows (live progressive stream) ───────────────────────────
          if (playlist.items.isEmpty)
            SizedBox(
              height: listHeight,
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Obteniendo lista de canciones...',
                      style: VyroTypography.bodySmall.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (visibleItems.isEmpty)
            SizedBox(
              height: listHeight,
              child: Center(
                child: Text(
                  'Sin coincidencias para "$_query"',
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            )
          else
            SizedBox(
              height: listHeight,
              child: ListView.builder(
                itemExtent: 64,
                itemCount: visibleItems.length,
                itemBuilder: (context, index) {
                  final item = visibleItems[index];
                  return RepaintBoundary(
                    child: _PlaylistTrackRow(
                      key: ValueKey(item.id),
                      index: index + 1,
                      item: item,
                      tokens: tokens,
                      onToggle: () => widget.onToggleItem(item.id),
                      onDownloadSingle: () => widget.onDownloadSingle(item.id),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _PlaylistTrackRow extends StatelessWidget {
  final int index;
  final PlaylistTrackItem item;
  final VyroThemeTokens tokens;
  final VoidCallback onToggle;
  final VoidCallback onDownloadSingle;

  const _PlaylistTrackRow({
    super.key,
    required this.index,
    required this.item,
    required this.tokens,
    required this.onToggle,
    required this.onDownloadSingle,
  });

  @override
  Widget build(BuildContext context) {
    final durStr = item.duration != null
        ? Formatters.formatDuration(item.duration!)
        : null;
    final subLine = durStr != null ? '${item.artist}, $durStr' : item.artist;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: VyroTvFocusRing(
        radius: 14,
        child: InkWell(
          onTap: onToggle,
          borderRadius: VyroDimensions.radiusMedium,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: item.selected
                  ? tokens.primary.withValues(alpha: 0.14)
                  : tokens.elevated,
              borderRadius: VyroDimensions.radiusMedium,
            ),
            child: Row(
              children: [
                Icon(
                  item.selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: item.selected ? tokens.primary : tokens.textSecondary,
                ),
                const SizedBox(width: 10),
                ClipRRect(
                  borderRadius: const BorderRadius.all(Radius.circular(10)),
                  child: Container(
                    width: 40,
                    height: 40,
                    color: tokens.surface,
                    child:
                        item.thumbnailUrl != null &&
                            item.thumbnailUrl!.isNotEmpty
                        ? Image.network(
                            item.thumbnailUrl!,
                            fit: BoxFit.cover,
                            cacheWidth: 96,
                            cacheHeight: 96,
                            errorBuilder: (_, _, _) => Center(
                              child: Text(
                                '$index',
                                style: VyroTypography.bodySmall.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ),
                          )
                        : Center(
                            child: Text(
                              '$index',
                              style: VyroTypography.bodySmall.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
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
                          fontSize: 13,
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.bodySmall.copyWith(
                          fontSize: 11,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                VyroTvFocusRing(
                  radius: 24,
                  child: IconButton(
                    onPressed: onDownloadSingle,
                    tooltip: 'Descargar esta canción',
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.download_rounded,
                      size: 19,
                      color: tokens.textSecondary,
                    ),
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
