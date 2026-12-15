import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../core/utils/thumbnail_url.dart';
import '../../../../shared/widgets/vyro_art.dart';

/// Cover of the big player (phone and desktop).
///
/// Square covers (music art) fill the whole box. Landscape covers (video
/// frames, 16:9) used to be cropped to a square, cutting off the picture; they
/// now show whole inside a rounded card over a blurred copy of themselves,
/// like YouTube Music does for video tracks.
class VyroPlayerCover extends StatefulWidget {
  final String? artworkPath;
  final String? thumbnailUrl;
  final double size;
  final double radius;
  final int cacheSize;

  const VyroPlayerCover({
    super.key,
    required this.artworkPath,
    required this.thumbnailUrl,
    required this.size,
    required this.radius,
    required this.cacheSize,
  });

  /// Aspect ratios already measured for local covers (path -> is landscape).
  static final Map<String, bool> _localLandscape = <String, bool>{};

  @visibleForTesting
  static void debugResetCache() => _localLandscape.clear();

  @override
  State<VyroPlayerCover> createState() => _VyroPlayerCoverState();
}

class _VyroPlayerCoverState extends State<VyroPlayerCover> {
  ImageStream? _stream;
  ImageStreamListener? _listener;

  bool get _hasLocal =>
      widget.artworkPath != null && widget.artworkPath!.isNotEmpty;

  bool get _urlLandscape {
    final url = widget.thumbnailUrl;
    if (_hasLocal || url == null || url.isEmpty) return false;
    return VyroThumbnailUrl.isLandscapeVideoThumb(url);
  }

  bool get _landscape {
    if (_hasLocal) {
      return VyroPlayerCover._localLandscape[widget.artworkPath] ?? false;
    }
    return _urlLandscape;
  }

  @override
  void initState() {
    super.initState();
    _probeLocal();
  }

  @override
  void didUpdateWidget(VyroPlayerCover old) {
    super.didUpdateWidget(old);
    if (old.artworkPath != widget.artworkPath) _probeLocal();
  }

  @override
  void dispose() {
    _stopProbe();
    super.dispose();
  }

  void _stopProbe() {
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    _stream = null;
    _listener = null;
  }

  /// Reads the aspect ratio of a local cover from a 64 px decode (cheap).
  void _probeLocal() {
    _stopProbe();
    final path = widget.artworkPath;
    if (path == null ||
        path.isEmpty ||
        VyroPlayerCover._localLandscape.containsKey(path)) {
      return;
    }
    final provider = ResizeImage(FileImage(File(path)), width: 64);
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        final w = info.image.width;
        final h = info.image.height;
        VyroPlayerCover._localLandscape[path] = h > 0 && w / h >= 1.3;
        _stopProbe();
        if (mounted && widget.artworkPath == path) setState(() {});
      },
      onError: (_, _) {
        VyroPlayerCover._localLandscape[path] = false;
        _stopProbe();
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    if (!_landscape) {
      return VyroArt(
        artworkPath: widget.artworkPath,
        thumbnailUrl: widget.thumbnailUrl,
        size: widget.size,
        radius: widget.radius,
        cacheSize: widget.cacheSize,
        fallbackIcon: Icons.music_note_rounded,
      );
    }
    final size = widget.size;
    final inset = (size * 0.06).clamp(10.0, 24.0);
    final cardW = size - inset * 2;
    final cardH = cardW * 9 / 16;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 28,
                sigmaY: 28,
                tileMode: TileMode.clamp,
              ),
              child: VyroArt(
                artworkPath: widget.artworkPath,
                thumbnailUrl: widget.thumbnailUrl,
                size: size,
                radius: 0,
                cacheSize: 96,
              ),
            ),
            const ColoredBox(color: Color(0x47000000)),
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.radius * 0.55),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 24,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: SizedBox(
                  width: cardW,
                  height: cardH,
                  child: VyroArt(
                    artworkPath: widget.artworkPath,
                    thumbnailUrl: widget.thumbnailUrl,
                    radius: widget.radius * 0.55,
                    fallbackIcon: Icons.music_note_rounded,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
