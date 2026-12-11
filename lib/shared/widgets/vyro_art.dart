import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/theme/vyro_colors.dart';

/// Artwork with a consistent fallback. Local file first, then network.
/// Use [circle] for artists/discs, [radius] for covers.
class VyroArt extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cache = cacheSize ??
        (size != null ? (size! * dpr).round().clamp(64, 1200) : 640);

    Widget fallback() => Container(
          color: tokens.elevated,
          alignment: Alignment.center,
          child: Icon(
            fallbackIcon,
            color: tokens.primary.withValues(alpha: 0.8),
            size: size != null ? size! * 0.4 : 28,
          ),
        );

    Widget child;
    if (artworkPath != null && artworkPath!.isNotEmpty) {
      child = Image.file(
        File(artworkPath!),
        fit: fit,
        cacheWidth: cache,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback(),
      );
    } else if (thumbnailUrl != null && thumbnailUrl!.isNotEmpty) {
      child = Image.network(
        thumbnailUrl!,
        fit: fit,
        cacheWidth: cache,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback(),
      );
    } else {
      child = fallback();
    }

    child = SizedBox(width: size, height: size, child: child);
    if (circle) return ClipOval(child: child);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: child,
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
