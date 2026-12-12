import 'package:flutter/material.dart';

import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../../../shared/widgets/vyro_focusable.dart';
import 'library_menus.dart';
import 'library_models.dart';

/// Phone video row (never shown on TV: the Offline tab is audio + cache only).
class LibraryVideoRow extends StatelessWidget {
  final LibraryEntry entry;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback onShare;
  final VoidCallback? onDelete;

  const LibraryVideoRow({
    super.key,
    required this.entry,
    required this.tokens,
    required this.onTap,
    required this.onShare,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    VyroArt(
                      artworkPath: entry.artworkPath,
                      thumbnailUrl: entry.thumbnailUrl,
                      radius: 20,
                      fallbackIcon: Icons.videocam_outlined,
                    ),
                    Positioned(
                      left: 12,
                      bottom: 12,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          size: 24,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.label.copyWith(
                            color: tokens.textPrimary,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          entry.subtitle,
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
                Text(
                  Formatters.formatBytes(entry.sizeBytes),
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary.withValues(alpha: 0.75),
                    fontSize: 11,
                  ),
                ),
                LibraryEntryMenu(
                  tokens: tokens,
                  onAddToPlaylist: null,
                  onShare: onShare,
                  onDelete: onDelete,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Desktop video poster: 16:9 art, hover scales it and reveals a play badge.
class LibraryVideoTile extends StatefulWidget {
  final LibraryEntry entry;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback onShare;
  final VoidCallback? onDelete;
  final ValueChanged<Offset> onContext;
  final bool autofocus;

  const LibraryVideoTile({
    super.key,
    this.autofocus = false,
    required this.entry,
    required this.tokens,
    required this.onTap,
    required this.onShare,
    required this.onDelete,
    required this.onContext,
  });

  @override
  State<LibraryVideoTile> createState() => _LibraryVideoTileState();
}

class _LibraryVideoTileState extends State<LibraryVideoTile> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final tokens = widget.tokens;
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (d) => widget.onContext(d.globalPosition),
        child: Builder(
          builder: (ctx) => VyroFocusable(
            autofocus: widget.autofocus,
            borderRadius: 20,
            focusScale: 1.0,
            onTap: widget.onTap,
            onLongPress: () => widget.onContext(libraryCenterOf(ctx)),
            onFocusChange: (f) {
              if (mounted) setState(() => _focused = f);
            },
            child: Semantics(
              button: true,
              label: 'Reproducir ${entry.title}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          AnimatedScale(
                            scale: (_hover || _focused) ? 1.03 : 1,
                            duration: dur,
                            curve: VyroMotion.settle,
                            child: VyroArt(
                              artworkPath: entry.artworkPath,
                              thumbnailUrl: entry.thumbnailUrl,
                              radius: 0,
                              fallbackIcon: Icons.videocam_outlined,
                            ),
                          ),
                          Center(
                            child: AnimatedOpacity(
                              duration: dur,
                              opacity: (_hover || _focused) ? 1 : 0,
                              child: Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: tokens.primary,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  size: 32,
                                  color: tokens.onPrimary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: VyroTypography.label.copyWith(
                                  color: tokens.textPrimary,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                Formatters.formatBytes(entry.sizeBytes),
                                maxLines: 1,
                                style: VyroTypography.bodySmall.copyWith(
                                  color: tokens.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        LibraryEntryMenu(
                          tokens: tokens,
                          onAddToPlaylist: null,
                          onShare: widget.onShare,
                          onDelete: widget.onDelete,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
