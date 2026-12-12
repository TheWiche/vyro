import 'package:shared_preferences/shared_preferences.dart';

/// Remembers which links the user already acted on (saved or dismissed) so the
/// "Enlace copiado" chip never prompts twice for the same link.
///
/// Kept in memory for the session and mirrored to SharedPreferences as short
/// hashes (never the raw URLs) so it also survives restarts. Every storage
/// failure is swallowed: worst case the chip may show once more.
class HandledLinkStore {
  HandledLinkStore({
    Future<SharedPreferences> Function()? prefsLoader,
    this.capacity = 24,
  }) : _prefsLoader = prefsLoader ?? SharedPreferences.getInstance;

  static const String prefsKey = 'vyro_handled_link_hashes_v1';

  final Future<SharedPreferences> Function() _prefsLoader;
  final int capacity;

  /// Oldest first.
  final List<String> _hashes = <String>[];
  Future<void>? _loading;

  /// Stable 64-bit FNV-1a hash of [url], as lowercase hex.
  static String hash(String url) {
    var h = 0xcbf29ce484222325;
    for (final unit in url.trim().codeUnits) {
      h ^= unit;
      h = (h * 0x100000001b3).toUnsigned(64);
    }
    return h.toUnsigned(64).toRadixString(16);
  }

  Future<void> _ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await _prefsLoader();
      final stored = prefs.getStringList(prefsKey) ?? const <String>[];
      // Persisted entries are older than whatever was added meanwhile.
      final merged = <String>[
        ...stored.where((h) => !_hashes.contains(h)),
        ..._hashes,
      ];
      _hashes
        ..clear()
        ..addAll(merged);
      _trim();
    } catch (_) {
      // Storage unavailable: in-memory dedupe still works.
    }
  }

  void _trim() {
    while (_hashes.length > capacity) {
      _hashes.removeAt(0);
    }
  }

  Future<bool> isHandled(String url) async {
    final h = hash(url);
    if (_hashes.contains(h)) return true;
    await _ensureLoaded();
    return _hashes.contains(h);
  }

  Future<void> markHandled(String url) async {
    final h = hash(url);
    _hashes
      ..remove(h)
      ..add(h);
    _trim();
    await _ensureLoaded();
    try {
      final prefs = await _prefsLoader();
      await prefs.setStringList(prefsKey, List<String>.of(_hashes));
    } catch (_) {
      // Ignore: see class docs.
    }
  }
}
