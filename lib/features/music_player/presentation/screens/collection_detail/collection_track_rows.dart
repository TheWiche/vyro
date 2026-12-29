import 'package:flutter/material.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../../../shared/widgets/vyro_focusable.dart';
import '../../../../../shared/widgets/vyro_pulse.dart';
import '../../../data/models/vyro_audio_track.dart';

class VyroCollectionActionIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const VyroCollectionActionIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
      icon: Icon(icon, size: 26, color: color),
    );
  }
}

class VyroCollectionTrackRow extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final bool active;
  final bool playing;
  final bool canDownload;
  final bool removable;
  final VoidCallback onTap;
  final VoidCallback onDownload;
  final VoidCallback onTrailing;

  /// Opens the queue options of the song.
  final VoidCallback? onLongPress;

  const VyroCollectionTrackRow({
    super.key,
    required this.track,
    required this.tokens,
    required this.active,
    required this.playing,
    required this.canDownload,
    required this.removable,
    required this.onTap,
    required this.onDownload,
    required this.onTrailing,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 0, 7),
          child: Row(
            children: [
              VyroArt(
                artworkPath: track.artworkPath,
                thumbnailUrl: track.thumbnailUrl,
                size: 52,
                radius: 16,
                fallbackIcon: Icons.music_note_rounded,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyroTypography.label.copyWith(
                        fontSize: 15,
                        color: active ? tokens.primary : tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (active) ...[
                          VyroPulseGlyph(
                            active: playing,
                            size: 14,
                            color: tokens.primary,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            track.displayArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VyroTypography.bodySmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (track.durationMs > 0)
                Text(
                  Formatters.formatDuration(track.duration),
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary.withValues(alpha: 0.75),
                    fontSize: 12,
                  ),
                ),
              if (canDownload)
                IconButton(
                  tooltip: 'Descargar canción',
                  onPressed: onDownload,
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: Icon(
                    Icons.download_rounded,
                    size: 22,
                    color: tokens.textSecondary,
                  ),
                ),
              IconButton(
                tooltip: removable
                    ? 'Quitar de lista'
                    : 'Guardar en lista',
                onPressed: onTrailing,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: Icon(
                  removable
                      ? Icons.remove_circle_outline_rounded
                      : Icons.playlist_add_rounded,
                  size: 22,
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class VyroCollectionTableHeader extends StatelessWidget {
  final VyroThemeTokens tokens;
  final bool showAlbum;

  const VyroCollectionTableHeader({
    super.key,
    required this.tokens,
    required this.showAlbum,
  });

  @override
  Widget build(BuildContext context) {
    final style = VyroTypography.bodySmall.copyWith(
      color: tokens.textSecondary.withValues(alpha: 0.7),
      fontSize: 12,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 40, 4),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text('#', textAlign: TextAlign.center, style: style),
          ),
          const SizedBox(width: 54),
          Expanded(flex: 5, child: Text('Título', style: style)),
          if (showAlbum) Expanded(flex: 3, child: Text('Álbum', style: style)),
          SizedBox(
            width: 64,
            child: Align(
              alignment: Alignment.centerRight,
              child: Icon(
                Icons.schedule_rounded,
                size: 15,
                color: tokens.textSecondary.withValues(alpha: 0.7),
              ),
            ),
          ),
          const SizedBox(width: 88),
        ],
      ),
    );
  }
}

class VyroCollectionDesktopTrackRow extends StatefulWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final int index;
  final bool active;
  final bool playing;
  final bool showAlbum;
  final bool canDownload;
  final bool removable;
  final VoidCallback onTap;
  final VoidCallback onDownload;
  final VoidCallback onTrailing;
  final ValueChanged<Offset> onContext;

  const VyroCollectionDesktopTrackRow({
    super.key,
    required this.track,
    required this.tokens,
    required this.index,
    required this.active,
    required this.playing,
    required this.showAlbum,
    required this.canDownload,
    required this.removable,
    required this.onTap,
    required this.onDownload,
    required this.onTrailing,
    required this.onContext,
  });

  @override
  State<VyroCollectionDesktopTrackRow> createState() => _DesktopTrackRowState();
}

class _DesktopTrackRowState extends State<VyroCollectionDesktopTrackRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final tokens = widget.tokens;
    final active = widget.active;
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    final album = track.album?.trim() ?? '';

    final Widget lead;
    if (active) {
      lead = VyroPulseGlyph(
        active: widget.playing,
        size: 16,
        color: tokens.primary,
      );
    } else if (_hover) {
      lead = Icon(
        Icons.play_arrow_rounded,
        size: 22,
        color: tokens.textPrimary,
      );
    } else {
      lead = Text(
        '${widget.index + 1}',
        style: VyroTypography.bodySmall.copyWith(
          color: tokens.textSecondary,
          fontSize: 13,
        ),
      );
    }

    final tv = VyroDevice.isTv;
    Widget row = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapDown: (d) => widget.onContext(d.globalPosition),
        child: Material(
          color: _hover
              ? tokens.surface
              : (active
                    ? tokens.primary.withValues(alpha: 0.06)
                    : Colors.transparent),
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            canRequestFocus: !tv,
            mouseCursor: SystemMouseCursors.click,
            hoverColor: Colors.transparent,
            focusColor: tokens.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 7, 0, 7),
              child: Row(
                children: [
                  SizedBox(width: 40, child: Center(child: lead)),
                  VyroArt(
                    artworkPath: track.artworkPath,
                    thumbnailUrl: track.thumbnailUrl,
                    size: 40,
                    radius: 12,
                    fallbackIcon: Icons.music_note_rounded,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.label.copyWith(
                            fontSize: 14,
                            color: active ? tokens.primary : tokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.displayArtist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.showAlbum)
                    Expanded(
                      flex: 3,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Text(
                          album,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  SizedBox(
                    width: 64,
                    child: Text(
                      track.durationMs > 0
                          ? Formatters.formatDuration(track.duration)
                          : '',
                      textAlign: TextAlign.right,
                      style: VyroTypography.bodySmall.copyWith(
                        color: tokens.textSecondary.withValues(alpha: 0.85),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 88,
                    child: AnimatedOpacity(
                      duration: dur,
                      opacity: (_hover || active || tv) ? 1 : 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (widget.canDownload)
                            IconButton(
                              tooltip: 'Descargar canción',
                              onPressed: widget.onDownload,
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              icon: Icon(
                                Icons.download_rounded,
                                size: 20,
                                color: tokens.textSecondary,
                              ),
                            ),
                          IconButton(
                            tooltip: widget.removable
                                ? 'Quitar de lista'
                                : 'Guardar en lista',
                            onPressed: widget.onTrailing,
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            icon: Icon(
                              widget.removable
                                  ? Icons.remove_circle_outline_rounded
                                  : Icons.playlist_add_rounded,
                              size: 20,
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
        ),
      ),
    );
    if (tv) {
      row = VyroFocusable(
        onTap: widget.onTap,
        onLongPress: () {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null) return;
          widget.onContext(
            box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2)),
          );
        },
        borderRadius: 14,
        focusScale: 1.01,
        ringWidth: 2,
        child: row,
      );
    }
    return row;
  }
}
