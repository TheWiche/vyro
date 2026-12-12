import 'package:flutter/material.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import 'music_tab_shared_widgets.dart';

/// Cover with title (and optional subtitle) underneath. Artists/discs use
/// [circle]; everything else is a rounded cover.
class VyroCoverCard extends StatefulWidget {
  final VyroThemeTokens tokens;
  final String? artworkPath;
  final String? thumbnailUrl;
  final String title;
  final String? subtitle;
  final double size;
  final double radius;
  final bool circle;
  final bool active;

  /// Desktop: scale the art on hover/focus and reveal a mint play button.
  final bool hoverPlay;
  final IconData hoverIcon;
  final IconData fallbackIcon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const VyroCoverCard({
    super.key,
    required this.tokens,
    this.artworkPath,
    this.thumbnailUrl,
    required this.title,
    this.subtitle,
    required this.size,
    this.radius = 20,
    this.circle = false,
    this.active = false,
    this.hoverPlay = false,
    this.hoverIcon = Icons.play_arrow_rounded,
    this.fallbackIcon = Icons.music_note_rounded,
    required this.onTap,
    this.onLongPress,
  });

  static double heightFor(double size, {required bool hasSubtitle}) =>
      size + 8 + 22 + (hasSubtitle ? 18 : 0) + 6;

  @override
  State<VyroCoverCard> createState() => _VyroCoverCardState();
}

class _VyroCoverCardState extends State<VyroCoverCard> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final size = widget.size;
    final circle = widget.circle;
    final align = circle ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    final textAlign = circle ? TextAlign.center : TextAlign.start;
    final hasSub = widget.subtitle != null && widget.subtitle!.isNotEmpty;
    final show = widget.hoverPlay && (_hover || _focus);
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    final tvRing = VyroDevice.isTv && _focus;

    final Widget art = Container(
      width: size,
      height: size,
      foregroundDecoration: tvRing
          ? BoxDecoration(
              shape: circle ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: circle
                  ? null
                  : BorderRadius.circular(widget.radius),
              border: Border.all(color: tokens.primary, width: 3),
            )
          : null,
      child: VyroArt(
        artworkPath: widget.artworkPath,
        thumbnailUrl: widget.thumbnailUrl,
        size: size,
        radius: widget.radius,
        circle: circle,
        fallbackIcon: widget.fallbackIcon,
      ),
    );

    final cover = widget.hoverPlay
        ? SizedBox(
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: AnimatedScale(
                    scale: show ? 1.03 : 1,
                    duration: dur,
                    curve: VyroMotion.settle,
                    child: art,
                  ),
                ),
                Positioned(
                  right: circle ? size * 0.12 : 10,
                  bottom: circle ? size * 0.12 : 10,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: show ? 1 : 0,
                      duration: dur,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: tokens.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.3),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Icon(
                          widget.hoverIcon,
                          size: 26,
                          color: tokens.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          )
        : art;

    return SizedBox(
      width: size,
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onSecondaryTapDown: widget.onLongPress == null
            ? null
            : (_) => widget.onLongPress!(),
        onHover: widget.hoverPlay ? (h) => setState(() => _hover = h) : null,
        onFocusChange: widget.hoverPlay || VyroDevice.isTv
            ? (f) => setState(() => _focus = f)
            : null,
        borderRadius: BorderRadius.circular(
          circle ? size / 2 : widget.radius + 4,
        ),
        highlightColor: tokens.surface,
        splashColor: tokens.primary.withValues(alpha: 0.08),
        hoverColor: widget.hoverPlay ? Colors.transparent : null,
        child: Column(
          crossAxisAlignment: align,
          children: [
            cover,
            const SizedBox(height: 8),
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: textAlign,
              style: VyroTypography.label.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.25,
                color: widget.active ? tokens.primary : tokens.textPrimary,
              ),
            ),
            if (hasSub)
              Text(
                widget.subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: textAlign,
                style: musicRowMeta(tokens),
              ),
          ],
        ),
      ),
    );
  }
}
