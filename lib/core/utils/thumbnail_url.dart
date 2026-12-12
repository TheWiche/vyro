import 'dart:math' as math;

import '../platform/vyro_device.dart';

/// Rewrites known image-CDN URLs to the best size for a target pixel size.
///
/// Pure and side-effect free. Unknown hosts / unrecognised shapes are returned
/// unchanged, so it is always safe to run any URL through it (old saved tracks
/// with small URLs get upgraded at render time).
class VyroThumbnailUrl {
  VyroThumbnailUrl._();

  /// Size buckets for Google image CDN (`=w{N}-h{N}`), ascending.
  static const List<int> buckets = [120, 226, 360, 544, 720, 1080];

  /// Smallest decode/request size ever used.
  static const int minPx = 64;

  /// Used when the displayed size is not known.
  static const int unknownPx = 640;

  /// Largest request/decode size per form factor. TV boxes have very little
  /// RAM: 720 px (2 MB decoded) is the ceiling for any cover unless the caller
  /// opts in explicitly (full-screen now-playing).
  static int maxPx(VyroFormFactor form) =>
      form == VyroFormFactor.desktop ? 1080 : 720;

  /// Decoded RGBA bytes of a square cover of [px] (landscape video frames
  /// decoded by height are 16:9 wide).
  static int decodedBytes(int px, {bool landscape = false}) =>
      px * (landscape ? (px * 16 / 9).round() : px) * 4;

  /// Pixel size at which an image displayed at [logicalPx] should be decoded.
  ///
  /// On TV the device pixel ratio is capped at 2 (a 1080p panel is the target,
  /// anything sharper is invisible but costs 4x the RAM) and decode never
  /// exceeds 720 px. [explicit] (a caller opt-in, e.g. the full-screen cover)
  /// wins over the computed size but never exceeds 1080, and on TV never
  /// exceeds the displayed size either.
  static int decodePx({
    double? logicalPx,
    required double dpr,
    VyroFormFactor form = VyroFormFactor.phone,
    int? explicit,
  }) {
    final effDpr = form == VyroFormFactor.tv ? math.min(dpr, 2.0) : dpr;
    final hasLogical = logicalPx != null && logicalPx.isFinite && logicalPx > 0;
    final displayed = hasLogical ? logicalPx * effDpr : null;
    double raw;
    int cap;
    if (explicit != null) {
      raw = explicit.toDouble();
      if (form == VyroFormFactor.tv && displayed != null) {
        raw = math.min(raw, displayed);
      }
      cap = 1080;
    } else {
      raw = displayed ?? unknownPx.toDouble();
      cap = maxPx(form);
    }
    return raw.round().clamp(minPx, cap);
  }

  /// Best URL for an image shown at [logicalPx] dp.
  static String forSize(
    String url,
    double logicalPx,
    double dpr, {
    VyroFormFactor form = VyroFormFactor.phone,
  }) => forPixels(
    url,
    decodePx(logicalPx: logicalPx, dpr: dpr, form: form),
  );

  /// Best URL for a target of [px] physical pixels.
  static String forPixels(String url, int px) => candidates(url, px).first;

  /// Ordered list of URLs to try: the best match first, then progressively
  /// smaller/safer ones, ending with the original [url]. Always non-empty;
  /// unknown URLs yield `[url]`.
  static List<String> candidates(String url, int px) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return [url];
    final yt = _parseYtimg(trimmed);
    if (yt != null) return _ytimgCandidates(trimmed, yt, px);
    final google = _googleCandidate(trimmed, px);
    if (google != null && google != trimmed) return [google, trimmed];
    return [trimmed];
  }

  /// True for `i.ytimg.com/vi/<id>/<name>.jpg` style 16:9 video frames, whose
  /// short side is the height (decode by height, not width).
  static bool isLandscapeVideoThumb(String url) =>
      _parseYtimg(url.trim()) != null;

  // ---------------------------------------------------------------- Google

  static final RegExp _googleHost = RegExp(
    r'^https?://([a-z0-9-]+\.)*(googleusercontent\.com|ggpht\.com)/',
    caseSensitive: false,
  );
  static final RegExp _paramsTail = RegExp(r'=([A-Za-z0-9_-]+)$');
  static final RegExp _sizeToken = RegExp(r'^([whs])(\d+)$');

  static int _bucketFor(int px) {
    for (final b in buckets) {
      if (b >= px) return b;
    }
    return buckets.last;
  }

  static String? _googleCandidate(String url, int px) {
    if (!_googleHost.hasMatch(url)) return null;
    final qIndex = url.indexOf('?');
    final base = qIndex == -1 ? url : url.substring(0, qIndex);
    final query = qIndex == -1 ? '' : url.substring(qIndex);
    final m = _paramsTail.firstMatch(base);
    if (m == null) return null;
    final tokens = m.group(1)!.split('-');
    int? w, h, s;
    for (final t in tokens) {
      final sm = _sizeToken.firstMatch(t);
      if (sm == null) continue;
      final v = int.parse(sm.group(2)!);
      switch (sm.group(1)) {
        case 'w':
          w = v;
        case 'h':
          h = v;
        case 's':
          s = v;
      }
    }
    if (w == null && h == null && s == null) return null;
    final target = _bucketFor(px);
    int? newW, newH, newS;
    if (s != null) newS = target;
    if (w != null || h != null) {
      if (w != null && h != null && w > 0 && h > 0) {
        // Keep the aspect ratio; the short side gets the target size so a
        // `fit: cover` crop stays sharp.
        final scale = target / math.min(w, h);
        newW = (w * scale).round();
        newH = (h * scale).round();
      } else {
        newW = w != null ? target : null;
        newH = h != null ? target : null;
      }
    }
    final out = <String>[];
    for (final t in tokens) {
      final sm = _sizeToken.firstMatch(t);
      if (sm == null) {
        out.add(t);
        continue;
      }
      final v = switch (sm.group(1)) {
        'w' => newW,
        'h' => newH,
        _ => newS,
      };
      out.add('${sm.group(1)}${v ?? sm.group(2)}');
    }
    final rebuilt =
        '${base.substring(0, m.start)}=${out.join('-')}$query';
    return rebuilt;
  }

  // ----------------------------------------------------------------- ytimg

  /// Name and (landscape) height in pixels, ascending.
  static const List<(String, int)> _ytLadder = [
    ('default', 90),
    ('mqdefault', 180),
    ('hqdefault', 360),
    ('sddefault', 480),
    ('maxresdefault', 720),
  ];

  static final RegExp _ytimg = RegExp(
    r'^(https?://(?:i\d?\.ytimg\.com|img\.youtube\.com)/vi(?:_webp)?/[\w-]{11}/)'
    r'(default|mqdefault|hqdefault|sddefault|maxresdefault)\.(jpg|webp)$',
    caseSensitive: false,
  );

  static ({String prefix, int index, String ext})? _parseYtimg(String url) {
    // Query-string variants carry a signature tied to the exact path.
    final m = _ytimg.firstMatch(url);
    if (m == null) return null;
    final name = m.group(2)!.toLowerCase();
    final index = _ytLadder.indexWhere((e) => e.$1 == name);
    if (index < 0) return null;
    return (prefix: m.group(1)!, index: index, ext: m.group(3)!);
  }

  static List<String> _ytimgCandidates(
    String url,
    ({String prefix, int index, String ext}) yt,
    int px,
  ) {
    // Square crops of a 16:9 frame are limited by its height.
    var wanted = _ytLadder.length - 1;
    for (var i = 0; i < _ytLadder.length; i++) {
      if (_ytLadder[i].$2 >= px) {
        wanted = i;
        break;
      }
    }
    // Never request a smaller frame than the one the track already carries.
    final best = math.max(wanted, yt.index);
    final out = <String>[];
    for (var i = best; i >= yt.index; i--) {
      out.add('${yt.prefix}${_ytLadder[i].$1}.${yt.ext}');
    }
    if (!out.contains(url)) out.add(url);
    return out;
  }
}
