import 'package:flutter/material.dart';

import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../../../shared/widgets/vyro_focusable.dart';
import '../../../data/models/download_task.dart';
import 'library_menus.dart';
import 'library_models.dart';

class LibraryRecentStrip extends StatefulWidget {
  final List<LibraryEntry> entries;
  final VyroThemeTokens tokens;
  final double hPad;
  final bool desktop;
  final ValueChanged<LibraryEntry> onTap;
  final void Function(LibraryEntry entry, Offset globalPosition)? onContext;
  final bool autofocusFirst;

  const LibraryRecentStrip({
    super.key,
    this.autofocusFirst = false,
    required this.entries,
    required this.tokens,
    required this.hPad,
    required this.onTap,
    this.desktop = false,
    this.onContext,
  });

  @override
  State<LibraryRecentStrip> createState() => _LibraryRecentStripState();
}

class _LibraryRecentStripState extends State<LibraryRecentStrip> {
  final ScrollController _controller = ScrollController();
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_hover && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final target = (_controller.offset + delta).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: widget.tokens.reduceAnimations
          ? Duration.zero
          : VyroMotion.base,
      curve: VyroMotion.settle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final desktop = widget.desktop;
    final bigSide = desktop ? 196.0 : 172.0;
    final smallSide = desktop ? 156.0 : 132.0;
    final canScroll =
        _controller.hasClients &&
        _controller.position.hasContentDimensions &&
        _controller.position.maxScrollExtent > 0;
    final showLeft = _hover && canScroll && _controller.offset > 4;
    final showRight =
        _hover &&
        canScroll &&
        _controller.offset < _controller.position.maxScrollExtent - 4;
    final arrowTop = (smallSide - 44) / 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(widget.hPad, 14, widget.hPad, 10),
          child: Text(
            'Recientes',
            style: VyroTypography.headingSmall.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        MouseRegion(
          onEnter: desktop ? (_) => setState(() => _hover = true) : null,
          onExit: desktop ? (_) => setState(() => _hover = false) : null,
          child: SizedBox(
            height: bigSide + 46,
            child: Stack(
              children: [
                ListView.separated(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: widget.hPad),
                  itemCount: widget.entries.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (context, i) {
                    final e = widget.entries[i];
                    return LibraryRecentCard(
                      autofocus: widget.autofocusFirst && i == 0,
                      entry: e,
                      tokens: tokens,
                      side: i == 0 ? bigSide : smallSide,
                      big: i == 0,
                      onTap: () => widget.onTap(e),
                      onContext: widget.onContext == null
                          ? null
                          : (pos) => widget.onContext!(e, pos),
                    );
                  },
                ),
                if (showLeft)
                  Positioned(
                    left: 8,
                    top: arrowTop,
                    child: _CarouselArrow(
                      tokens: tokens,
                      icon: Icons.chevron_left_rounded,
                      tooltip: 'Anterior',
                      onTap: () => _scrollBy(-420),
                    ),
                  ),
                if (showRight)
                  Positioned(
                    right: 8,
                    top: arrowTop,
                    child: _CarouselArrow(
                      tokens: tokens,
                      icon: Icons.chevron_right_rounded,
                      tooltip: 'Siguiente',
                      onTap: () => _scrollBy(420),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CarouselArrow extends StatelessWidget {
  final VyroThemeTokens tokens;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CarouselArrow({
    required this.tokens,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: tokens.elevated,
        shape: const CircleBorder(),
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          mouseCursor: SystemMouseCursors.click,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 26, color: tokens.textPrimary),
          ),
        ),
      ),
    );
  }
}

class LibraryRecentCard extends StatefulWidget {
  final LibraryEntry entry;
  final VyroThemeTokens tokens;
  final double side;
  final bool big;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onContext;
  final bool autofocus;

  const LibraryRecentCard({
    super.key,
    this.autofocus = false,
    required this.entry,
    required this.tokens,
    required this.side,
    required this.big,
    required this.onTap,
    this.onContext,
  });

  @override
  State<LibraryRecentCard> createState() => _LibraryRecentCardState();
}

class _LibraryRecentCardState extends State<LibraryRecentCard> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final tokens = widget.tokens;
    final side = widget.side;
    final big = widget.big;
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    final isVideo = e.mediaType == MediaType.video;
    final active = _hover || _focused;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: widget.onContext == null
            ? null
            : (d) => widget.onContext!(d.globalPosition),
        child: Builder(
          builder: (ctx) => VyroFocusable(
            autofocus: widget.autofocus,
            borderRadius: 22,
            focusScale: 1.0,
            onTap: widget.onTap,
            onLongPress: widget.onContext == null
                ? null
                : () => widget.onContext!(libraryCenterOf(ctx)),
            onFocusChange: (f) {
              if (mounted) setState(() => _focused = f);
            },
            child: Semantics(
              button: true,
              label: 'Reproducir ${e.title}',
              child: SizedBox(
                width: side,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        AnimatedScale(
                          scale: active ? 1.03 : 1,
                          duration: dur,
                          curve: VyroMotion.settle,
                          child: VyroArt(
                            artworkPath: e.artworkPath,
                            thumbnailUrl: e.thumbnailUrl,
                            size: side,
                            radius: 22,
                            fallbackIcon: isVideo
                                ? Icons.videocam_outlined
                                : Icons.graphic_eq_rounded,
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: AnimatedOpacity(
                            duration: dur,
                            opacity: (isVideo || active) ? 1 : 0,
                            child: Container(
                              width: active ? 36 : 28,
                              height: active ? 36 : 28,
                              decoration: BoxDecoration(
                                color: active
                                    ? tokens.primary
                                    : Colors.black.withValues(alpha: 0.55),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.play_arrow_rounded,
                                size: active ? 24 : 18,
                                color: active ? tokens.onPrimary : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      e.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyroTypography.label.copyWith(
                        color: tokens.textPrimary,
                        fontSize: big ? 14 : 13,
                      ),
                    ),
                    Text(
                      e.subtitle,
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
            ),
          ),
        ),
      ),
    );
  }
}
