import 'package:flutter/material.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import 'music_tab_constants.dart';

/// Horizontal shelf for desktop: mouse-draggable, with left/right arrow
/// buttons that appear on hover and scroll by about three cards.
class VyroDesktopCarousel extends StatefulWidget {
  final VyroThemeTokens tokens;
  final double height;
  final double itemWidth;
  final double gap;
  final double arrowTop;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const VyroDesktopCarousel({
    super.key,
    required this.tokens,
    required this.height,
    required this.itemWidth,
    required this.gap,
    required this.arrowTop,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  State<VyroDesktopCarousel> createState() => _VyroDesktopCarouselState();
}

class _VyroDesktopCarouselState extends State<VyroDesktopCarousel> {
  final ScrollController _controller = ScrollController();
  bool _hover = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _ready =>
      _controller.hasClients && _controller.position.hasContentDimensions;

  bool get _canBack => _ready && _controller.offset > 4;

  bool get _canForward =>
      !_ready ||
      _controller.position.pixels < _controller.position.maxScrollExtent - 4;

  void _scrollBy(int direction) {
    if (!_ready) return;
    final pos = _controller.position;
    final step = (widget.itemWidth + widget.gap) * 3 * direction;
    final target = (pos.pixels + step).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if (widget.tokens.reduceAnimations) {
      _controller.jumpTo(target);
    } else {
      _controller.animateTo(
        target,
        duration: VyroMotion.slow,
        curve: VyroMotion.settle,
      );
    }
  }

  Widget _arrow(bool forward) {
    final tokens = widget.tokens;
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final visible = _hover && (forward ? _canForward : _canBack);
        return IgnorePointer(
          ignoring: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.fast,
            child: Tooltip(
              message: forward ? 'Siguiente' : 'Anterior',
              child: Material(
                color: tokens.elevated,
                shape: const CircleBorder(),
                elevation: 3,
                shadowColor: Colors.black,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _scrollBy(forward ? 1 : -1),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      forward
                          ? Icons.chevron_right_rounded
                          : Icons.chevron_left_rounded,
                      size: 26,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            Positioned.fill(
              child: ListView.separated(
                controller: _controller,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.symmetric(
                  horizontal: kMusicDesktopPad,
                ),
                itemCount: widget.itemCount,
                separatorBuilder: (_, _) => SizedBox(width: widget.gap),
                itemBuilder: widget.itemBuilder,
              ),
            ),
            // TV scrolls with the D-pad (focus follows); arrows are mouse UI.
            if (!VyroDevice.isTv) ...[
              Positioned(left: 8, top: widget.arrowTop, child: _arrow(false)),
              Positioned(right: 8, top: widget.arrowTop, child: _arrow(true)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Builds with the current mouse-hover state; shows the click cursor.
class VyroHoverable extends StatefulWidget {
  final Widget Function(BuildContext context, bool hovered) builder;

  const VyroHoverable({super.key, required this.builder});

  @override
  State<VyroHoverable> createState() => _VyroHoverableState();
}

class _VyroHoverableState extends State<VyroHoverable> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: widget.builder(context, _hovered),
    );
  }
}
