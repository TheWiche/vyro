import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/platform/vyro_device.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';
import '../../core/utils/thumbnail_url.dart';

/// Artwork with a consistent fallback. Local file first, then network.
/// Use [circle] for artists/discs, [radius] for covers.
///
/// Network covers are requested and decoded at the size they are displayed
/// (see [VyroThumbnailUrl]): a 56 dp row stays small, a TV hero gets a sharp
/// image, and decode memory is bounded by `displayed size x min(dpr, 2)`
/// capped at 1080 px on TV. If a larger CDN variant fails (e.g. a missing
/// `maxresdefault.jpg`) the widget steps down the candidate chain once per
/// failure, never looping.
///
/// [cacheSize] is an explicit decode-size override (px); leave it null to
/// derive it from [size] (or the layout constraints when [size] is null).
class VyroArt extends StatefulWidget {
  final String? artworkPath;
  final String? thumbnailUrl;
  final double? size;
  final double radius;
  final bool circle;
  final int? cacheSize;
  final IconData fallbackIcon;
  final BoxFit fit;

  const VyroArt({
    super.key,
    this.artworkPath,
    this.thumbnailUrl,
    this.size,
    this.radius = 16,
    this.circle = false,
    this.cacheSize,
    this.fallbackIcon = Icons.graphic_eq_rounded,
    this.fit = BoxFit.cover,
  });

  @override
  State<VyroArt> createState() => _VyroArtState();
}

class _VyroArtState extends State<VyroArt> {
  /// Candidate URLs that already failed for the current chain head.
  int _failures = 0;
  String? _chainHead;
  int _scheduledFor = -1;

  @override
  Widget build(BuildContext context) {
    final child = widget.size != null
        ? _content(context, widget.size)
        : LayoutBuilder(
            builder: (context, c) {
              final side = c.biggest.shortestSide;
              return _content(context, side.isFinite ? side : null);
            },
          );
    final sized = SizedBox(
      width: widget.size,
      height: widget.size,
      child: child,
    );
    if (widget.circle) return ClipOval(child: sized);
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: sized,
    );
  }

  Widget _content(BuildContext context, double? logicalSize) {
    final tokens = VyroThemeTokens.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final form = VyroDevice.of(context);
    final px = VyroThumbnailUrl.decodePx(
      logicalPx: logicalSize,
      dpr: dpr,
      form: form,
      explicit: widget.cacheSize,
    );
    // Big covers (player) get the sharpest resampling; TV boxes stay lighter.
    final quality = px >= 600 && form != VyroFormFactor.tv
        ? FilterQuality.high
        : px >= 240
        ? FilterQuality.medium
        : FilterQuality.low;
    final reduceMotion =
        tokens.reduceAnimations || MediaQuery.disableAnimationsOf(context);
    final iconSize = widget.size != null ? widget.size! * 0.4 : 28.0;

    Widget fallback() => Container(
      color: tokens.elevated,
      alignment: Alignment.center,
      child: Icon(
        widget.fallbackIcon,
        color: tokens.primary.withValues(alpha: 0.8),
        size: iconSize,
      ),
    );

    Widget fadeIn(Widget c, int? frame, bool sync) {
      if (sync || reduceMotion) return c;
      return AnimatedOpacity(
        opacity: frame == null ? 0 : 1,
        duration: VyroMotion.fast,
        curve: VyroMotion.settle,
        child: c,
      );
    }

    final path = widget.artworkPath;
    final url = widget.thumbnailUrl;
    if (path != null && path.isNotEmpty) {
      return Image.file(
        File(path),
        fit: widget.fit,
        cacheWidth: px,
        filterQuality: quality,
        gaplessPlayback: true,
        frameBuilder: (_, c, frame, sync) => fadeIn(c, frame, sync),
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    if (url == null || url.isEmpty) return fallback();

    final chain = VyroThumbnailUrl.candidates(url, px);
    if (_chainHead != chain.first) {
      _chainHead = chain.first;
      _failures = 0;
      _scheduledFor = -1;
    }
    final index = math.min(_failures, chain.length - 1);
    final landscape = VyroThumbnailUrl.isLandscapeVideoThumb(chain[index]);
    return Image.network(
      chain[index],
      fit: widget.fit,
      cacheWidth: landscape ? null : px,
      cacheHeight: landscape ? px : null,
      filterQuality: quality,
      gaplessPlayback: true,
      frameBuilder: (_, c, frame, sync) => fadeIn(c, frame, sync),
      errorBuilder: (_, _, _) {
        if (index >= chain.length - 1) return fallback();
        if (_scheduledFor != index) {
          _scheduledFor = index;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _failures == index) setState(() => _failures++);
          });
        }
        // Neutral surface while the next candidate loads (no icon flash).
        return ColoredBox(color: tokens.elevated);
      },
    );
  }
}

/// Dominant colour of an artwork, cached. Returns null until resolved.
class VyroTint extends StatefulWidget {
  final String? artworkPath;
  final String? thumbnailUrl;
  final Widget Function(BuildContext context, Color? tint) builder;

  const VyroTint({
    super.key,
    this.artworkPath,
    this.thumbnailUrl,
    required this.builder,
  });

  @override
  State<VyroTint> createState() => _VyroTintState();
}

class _VyroTintState extends State<VyroTint> {
  static final Map<String, Color> _cache = {};
  Color? _tint;
  String? _key;

  String? get _currentKey =>
      (widget.artworkPath?.isNotEmpty ?? false)
          ? widget.artworkPath
          : (widget.thumbnailUrl?.isNotEmpty ?? false)
              ? widget.thumbnailUrl
              : null;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant VyroTint old) {
    super.didUpdateWidget(old);
    if (_currentKey != _key) _resolve();
  }

  Future<void> _resolve() async {
    final key = _currentKey;
    _key = key;
    if (key == null) {
      if (_tint != null) setState(() => _tint = null);
      return;
    }
    final cached = _cache[key];
    if (cached != null) {
      setState(() => _tint = cached);
      return;
    }
    try {
      final ImageProvider base =
          (widget.artworkPath?.isNotEmpty ?? false)
              ? FileImage(File(widget.artworkPath!))
              : NetworkImage(widget.thumbnailUrl!);
      final scheme = await ColorScheme.fromImageProvider(
        provider: ResizeImage(base, width: 40),
        brightness: Brightness.dark,
      );
      _cache[key] = scheme.primary;
      if (mounted && _key == key) setState(() => _tint = scheme.primary);
    } catch (_) {
      // keep previous tint; artwork may be unreachable
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _tint);
}
