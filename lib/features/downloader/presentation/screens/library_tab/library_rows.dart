import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../../../shared/widgets/vyro_pulse.dart';
import '../../../../music_player/data/models/vyro_audio_track.dart';
import '../../widgets/vyro_tv_focus_ring.dart';
import 'library_menus.dart';
import 'library_models.dart';

/// Quiet column captions above the audio table (desktop, >= 1000px).
class LibraryTableHeader extends StatelessWidget {
  final VyroThemeTokens tokens;
  final double hPad;

  const LibraryTableHeader({
    super.key,
    required this.tokens,
    required this.hPad,
  });

  @override
  Widget build(BuildContext context) {
    final style = VyroTypography.bodySmall.copyWith(
      color: tokens.textSecondary.withValues(alpha: 0.7),
      fontSize: 12,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 4),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Expanded(flex: 5, child: Text('Título', style: style)),
          Expanded(flex: 3, child: Text('Artista', style: style)),
          SizedBox(
            width: 90,
            child: Text('Tamaño', textAlign: TextAlign.right, style: style),
          ),
          SizedBox(
            width: 130,
            child: Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Text('Fecha', style: style),
            ),
          ),
          const SizedBox(width: 44),
        ],
      ),
    );
  }
}

class LibraryAudioRow extends StatefulWidget {
  final LibraryEntry entry;
  final VyroThemeTokens tokens;
  final bool current;
  final bool playing;
  final bool table;
  final VoidCallback onTap;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback onShare;
  final VoidCallback? onDelete;
  final ValueChanged<Offset>? onContext;
  final bool autofocus;

  const LibraryAudioRow({
    super.key,
    this.autofocus = false,
    required this.entry,
    required this.tokens,
    required this.current,
    required this.playing,
    required this.onTap,
    required this.onAddToPlaylist,
    required this.onShare,
    required this.onDelete,
    this.table = false,
    this.onContext,
  });

  @override
  State<LibraryAudioRow> createState() => _LibraryAudioRowState();
}

class _LibraryAudioRowState extends State<LibraryAudioRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final tokens = widget.tokens;
    final current = widget.current;
    final table = widget.table;

    final menu = LibraryEntryMenu(
      tokens: tokens,
      onAddToPlaylist: widget.onAddToPlaylist,
      onShare: widget.onShare,
      onDelete: widget.onDelete,
    );

    final Widget content;
    if (table) {
      content = Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Row(
                children: [
                  VyroArt(
                    artworkPath: entry.artworkPath,
                    thumbnailUrl: entry.thumbnailUrl,
                    size: 44,
                    radius: 12,
                  ),
                  const SizedBox(width: 14),
                  if (current) ...[
                    VyroPulseGlyph(
                      active: widget.playing,
                      size: 14,
                      color: tokens.primary,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyroTypography.label.copyWith(
                        color: current ? tokens.primary : tokens.textPrimary,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                entry.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
            SizedBox(
              width: 90,
              child: Text(
                Formatters.formatBytes(entry.sizeBytes),
                textAlign: TextAlign.right,
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            SizedBox(
              width: 130,
              child: Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Text(
                  formatLibraryDate(entry.timestampMs),
                  maxLines: 1,
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            menu,
          ],
        ),
      );
    } else {
      content = Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
        child: Row(
          children: [
            VyroArt(
              artworkPath: entry.artworkPath,
              thumbnailUrl: entry.thumbnailUrl,
              size: 56,
              radius: 16,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      color: current ? tokens.primary : tokens.textPrimary,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (current) ...[
                        VyroPulseGlyph(
                          active: widget.playing,
                          size: 14,
                          color: tokens.primary,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          entry.subtitle,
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
            Text(
              Formatters.formatBytes(entry.sizeBytes),
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary.withValues(alpha: 0.75),
                fontSize: 11,
              ),
            ),
            menu,
          ],
        ),
      );
    }

    final radius = BorderRadius.circular(table ? 14 : 20);
    final inkWell = InkWell(
      autofocus: widget.autofocus,
      // In the table a single click only focuses; double-click or Enter plays.
      // On TV there is no double-click, so Select always plays.
      onTap: (table && !VyroDevice.isTv) ? () {} : widget.onTap,
      onDoubleTap: table ? widget.onTap : null,
      borderRadius: radius,
      mouseCursor: SystemMouseCursors.click,
      hoverColor: Colors.transparent,
      focusColor: tokens.primary.withValues(alpha: 0.10),
      child: content,
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapDown: widget.onContext == null
            ? null
            : (d) => widget.onContext!(d.globalPosition),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter): widget.onTap,
            const SingleActivator(LogicalKeyboardKey.numpadEnter): widget.onTap,
          },
          child: Material(
            color: _hover
                ? tokens.surface
                : (current && table
                      ? tokens.primary.withValues(alpha: 0.06)
                      : Colors.transparent),
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: VyroTvFocusRing(radius: table ? 14 : 20, child: inkWell),
          ),
        ),
      ),
    );
  }
}

class LibraryCachedStreamTile extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final bool current;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback onAddToPlaylist;
  final ValueChanged<Offset>? onContext;
  final bool autofocus;

  const LibraryCachedStreamTile({
    super.key,
    this.autofocus = false,
    required this.track,
    required this.tokens,
    required this.current,
    required this.playing,
    required this.onTap,
    required this.onAddToPlaylist,
    this.onContext,
  });

  @override
  Widget build(BuildContext context) {
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapDown: onContext == null
          ? null
          : (d) => onContext!(d.globalPosition),
      child: VyroTvFocusRing(
        radius: 20,
        child: InkWell(
          autofocus: autofocus,
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          mouseCursor: SystemMouseCursors.click,
          hoverColor: tokens.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
            child: Row(
              children: [
                VyroArt(
                  artworkPath: track.artworkPath,
                  thumbnailUrl: track.thumbnailUrl,
                  size: 56,
                  radius: 16,
                  fallbackIcon: Icons.offline_pin_rounded,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: dur,
                        style: VyroTypography.label.copyWith(
                          color: current ? tokens.primary : tokens.textPrimary,
                          fontSize: 15,
                        ),
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          if (current)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: VyroPulseGlyph(
                                active: playing,
                                size: 14,
                                color: tokens.primary,
                              ),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.offline_pin_rounded,
                                size: 14,
                                color: tokens.primary,
                              ),
                            ),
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
                VyroTvFocusRing(
                  radius: 28,
                  child: IconButton(
                    onPressed: onAddToPlaylist,
                    tooltip: 'Añadir a playlist',
                    constraints: BoxConstraints(
                      minWidth: vyroTvMinTarget(44),
                      minHeight: vyroTvMinTarget(44),
                    ),
                    icon: Icon(
                      Icons.playlist_add_rounded,
                      color: tokens.textSecondary,
                      size: 22,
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
