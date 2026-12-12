import 'package:flutter/material.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../../../shared/widgets/vyro_focusable.dart';
import '../../../data/datasources/yt_music_service.dart';
import '../vyro_collection_detail_screen.dart';

class VyroCollectionCarouselSliver extends StatelessWidget {
  final String title;
  final List<YtMusicCollectionItem> items;
  final VyroThemeTokens tokens;
  final double hPad;
  final bool desktop;

  const VyroCollectionCarouselSliver({
    super.key,
    required this.title,
    required this.items,
    required this.tokens,
    this.hPad = 20,
    this.desktop = false,
  });

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 12),
            child: Text(
              title,
              style: VyroTypography.headingSmall.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 20,
              ),
            ),
          ),
          VyroCollectionCarouselList(
            items: items,
            tokens: tokens,
            hPad: hPad,
            desktop: desktop,
          ),
        ],
      ),
    );
  }
}

class VyroCollectionCarouselList extends StatefulWidget {
  final List<YtMusicCollectionItem> items;
  final VyroThemeTokens tokens;
  final double hPad;
  final bool desktop;

  const VyroCollectionCarouselList({
    super.key,
    required this.items,
    required this.tokens,
    required this.hPad,
    required this.desktop,
  });

  @override
  State<VyroCollectionCarouselList> createState() => _CarouselListState();
}

class _CarouselListState extends State<VyroCollectionCarouselList> {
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

  Widget _arrow(IconData icon, String tooltip, VoidCallback onTap) {
    final tokens = widget.tokens;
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

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final desktop = widget.desktop;
    final canScroll =
        _controller.hasClients &&
        _controller.position.hasContentDimensions &&
        _controller.position.maxScrollExtent > 0;
    final showLeft = desktop && _hover && canScroll && _controller.offset > 4;
    final showRight =
        desktop &&
        _hover &&
        canScroll &&
        _controller.offset < _controller.position.maxScrollExtent - 4;
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;

    return MouseRegion(
      onEnter: desktop ? (_) => setState(() => _hover = true) : null,
      onExit: desktop ? (_) => setState(() => _hover = false) : null,
      child: SizedBox(
        height: 196,
        child: Stack(
          children: [
            ListView.separated(
              controller: _controller,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: widget.hPad),
              itemCount: widget.items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (ctx, i) {
                final item = widget.items[i];
                final isArtist = item.type == YtMusicCollectionType.artist;
                return VyroCollectionCarouselCard(
                  item: item,
                  tokens: tokens,
                  isArtist: isArtist,
                  dur: dur,
                );
              },
            ),
            if (showLeft)
              Positioned(
                left: 8,
                top: 46,
                child: _arrow(
                  Icons.chevron_left_rounded,
                  'Anterior',
                  () => _scrollBy(-420),
                ),
              ),
            if (showRight)
              Positioned(
                right: 8,
                top: 46,
                child: _arrow(
                  Icons.chevron_right_rounded,
                  'Siguiente',
                  () => _scrollBy(420),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class VyroCollectionCarouselCard extends StatefulWidget {
  final YtMusicCollectionItem item;
  final VyroThemeTokens tokens;
  final bool isArtist;
  final Duration dur;

  const VyroCollectionCarouselCard({
    super.key,
    required this.item,
    required this.tokens,
    required this.isArtist,
    required this.dur,
  });

  @override
  State<VyroCollectionCarouselCard> createState() => _CarouselCardState();
}

class _CarouselCardState extends State<VyroCollectionCarouselCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final tokens = widget.tokens;
    final isArtist = widget.isArtist;

    Widget card = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => VyroCollectionDetailScreen.openCollection(context, item),
        child: SizedBox(
          width: 136,
          child: Column(
            crossAxisAlignment: isArtist
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              AnimatedScale(
                scale: _hover ? 1.03 : 1,
                duration: widget.dur,
                curve: VyroMotion.settle,
                child: VyroArt(
                  thumbnailUrl: item.thumbnailUrl,
                  size: 136,
                  radius: 22,
                  circle: isArtist,
                  fallbackIcon: isArtist
                      ? Icons.person_rounded
                      : Icons.album_rounded,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: isArtist ? TextAlign.center : TextAlign.start,
                style: VyroTypography.label.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 13,
                ),
              ),
              if (item.subtitle.isNotEmpty)
                Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: isArtist ? TextAlign.center : TextAlign.start,
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (VyroDevice.isTv) {
      card = VyroFocusable(
        onTap: () => VyroCollectionDetailScreen.openCollection(context, item),
        borderRadius: 24,
        focusScale: 1.04,
        child: card,
      );
    }
    return card;
  }
}
