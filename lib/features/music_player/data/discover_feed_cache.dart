import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'datasources/yt_music_service/yt_music_models.dart';
import 'models/vyro_audio_track.dart';

/// A decoded on-disk discover feed together with its save time.
class DiscoverFeedSnapshot {
  final List<YtMusicShelf> shelves;
  final DateTime savedAt;

  const DiscoverFeedSnapshot({required this.shelves, required this.savedAt});

  Duration ageAt(DateTime now) {
    final age = now.difference(savedAt);
    return age.isNegative ? Duration.zero : age;
  }

  /// Younger than [DiscoverFeedCache.freshFor]: no network refresh needed.
  bool isFreshAt(DateTime now) => ageAt(now) < DiscoverFeedCache.freshFor;

  /// Older than [DiscoverFeedCache.staleAfter]: still shown, refreshed at once.
  bool isStaleAt(DateTime now) => ageAt(now) >= DiscoverFeedCache.staleAfter;
}

/// Persists the last successful discover feed as `discover_feed_cache.json`
/// (schema [schemaVersion], with a `savedAt` timestamp) so the Descubrir tab
/// can render instantly and revalidate in the background.
///
/// Every failure (missing directory, unreadable file, corrupt JSON, other
/// schema version) is swallowed: a broken cache simply behaves as no cache.
class DiscoverFeedCache {
  static const int schemaVersion = 1;
  static const String fileName = 'discover_feed_cache.json';

  /// Cached content younger than this skips the automatic network refresh.
  static const Duration freshFor = Duration(minutes: 10);

  /// Cached content older than this is considered stale.
  static const Duration staleAfter = Duration(hours: 6);

  /// Payloads above this size are decoded off the main isolate.
  static const int _isolateThresholdChars = 96 * 1024;

  final Future<Directory?> Function() _directoryProvider;
  final DateTime Function() _clock;
  Future<void> _writeChain = Future<void>.value();

  DiscoverFeedCache({
    Future<Directory?> Function()? directoryProvider,
    DateTime Function()? clock,
  }) : _directoryProvider = directoryProvider ?? _defaultDirectory,
       _clock = clock ?? DateTime.now;

  DateTime now() => _clock();

  static Future<Directory?> _defaultDirectory() async {
    try {
      return await getApplicationSupportDirectory();
    } catch (_) {
      return null;
    }
  }

  Future<File?> _file() async {
    try {
      final dir = await _directoryProvider();
      if (dir == null) return null;
      return File('${dir.path}${Platform.pathSeparator}$fileName');
    } catch (_) {
      return null;
    }
  }

  /// Returns the stored feed, or `null` when missing, corrupt or outdated.
  Future<DiscoverFeedSnapshot?> read() async {
    try {
      final file = await _file();
      if (file == null || !await file.exists()) return null;
      final text = await file.readAsString();
      if (text.isEmpty) return null;
      final snapshot = text.length > _isolateThresholdChars
          ? await compute(decodeSnapshot, text)
          : decodeSnapshot(text);
      if (snapshot == null) return null;
      // A save time well in the future means a broken clock: don't trust it.
      if (snapshot.savedAt.isAfter(_clock().add(const Duration(minutes: 5)))) {
        return null;
      }
      return snapshot;
    } catch (_) {
      return null;
    }
  }

  /// Saves [shelves] (no-op when empty). Writes are serialized and atomic
  /// (temp file + rename); failures are ignored.
  Future<void> write(List<YtMusicShelf> shelves) {
    if (shelves.isEmpty) return _writeChain;
    final payload = encodeSnapshot(shelves, _clock());
    _writeChain = _writeChain.then((_) => _writeNow(payload));
    return _writeChain;
  }

  Future<void> _writeNow(String payload) async {
    try {
      final file = await _file();
      if (file == null) return;
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(file.path);
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      await _writeChain;
      final file = await _file();
      if (file != null && await file.exists()) await file.delete();
    } catch (_) {}
  }

  // ─── Codec (public for tests and isolate use) ───────────────────────────

  static String encodeSnapshot(List<YtMusicShelf> shelves, DateTime savedAt) {
    return jsonEncode({
      'version': schemaVersion,
      'savedAt': savedAt.millisecondsSinceEpoch,
      'shelves': shelvesToJson(shelves),
    });
  }

  /// Returns `null` for anything that is not a valid current-version feed.
  static DiscoverFeedSnapshot? decodeSnapshot(String text) {
    try {
      final root = jsonDecode(text);
      if (root is! Map) return null;
      if (root['version'] != schemaVersion) return null;
      final savedAtMs = root['savedAt'];
      if (savedAtMs is! num) return null;
      final rawShelves = root['shelves'];
      if (rawShelves is! List) return null;
      final shelves = shelvesFromJson(rawShelves);
      if (shelves.isEmpty) return null;
      return DiscoverFeedSnapshot(
        shelves: shelves,
        savedAt: DateTime.fromMillisecondsSinceEpoch(savedAtMs.toInt()),
      );
    } catch (_) {
      return null;
    }
  }

  /// Stable JSON form of [shelves]; also used to compare two feeds. The
  /// volatile `isCachedOffline` flag is intentionally left out.
  static List<Map<String, dynamic>> shelvesToJson(List<YtMusicShelf> shelves) {
    return [
      for (final shelf in shelves)
        {
          'title': shelf.title,
          'tracks': [for (final t in shelf.tracks) _trackToJson(t)],
          'collections': [
            for (final c in shelf.collections) _collectionToJson(c),
          ],
        },
    ];
  }

  static List<YtMusicShelf> shelvesFromJson(List<dynamic> raw) {
    final out = <YtMusicShelf>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final title = item['title'];
      if (title is! String) continue;
      final tracks = <VyroAudioTrack>[];
      final rawTracks = item['tracks'];
      if (rawTracks is List) {
        for (final t in rawTracks) {
          if (t is! Map) continue;
          final track = VyroAudioTrack.fromJsonMap(
            Map<String, dynamic>.from(t),
          ).copyWith(isCachedOffline: false);
          if (track.path.isNotEmpty) tracks.add(track);
        }
      }
      final collections = <YtMusicCollectionItem>[];
      final rawCollections = item['collections'];
      if (rawCollections is List) {
        for (final c in rawCollections) {
          final collection = _collectionFromJson(c);
          if (collection != null) collections.add(collection);
        }
      }
      final shelf = YtMusicShelf(
        title: title,
        tracks: tracks,
        collections: collections,
      );
      if (!shelf.isEmpty) out.add(shelf);
    }
    return out;
  }

  static Map<String, dynamic> _trackToJson(VyroAudioTrack t) {
    final map = t.toJsonMap();
    map['isCachedOffline'] = false;
    return map;
  }

  static Map<String, dynamic> _collectionToJson(YtMusicCollectionItem c) => {
    'browseId': c.browseId,
    'title': c.title,
    'subtitle': c.subtitle,
    'thumbnailUrl': c.thumbnailUrl,
    'type': c.type.name,
  };

  static YtMusicCollectionItem? _collectionFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final browseId = raw['browseId'];
    final title = raw['title'];
    final typeName = raw['type'];
    if (browseId is! String || browseId.isEmpty) return null;
    if (title is! String || typeName is! String) return null;
    YtMusicCollectionType? type;
    for (final candidate in YtMusicCollectionType.values) {
      if (candidate.name == typeName) type = candidate;
    }
    if (type == null) return null;
    final subtitle = raw['subtitle'];
    final thumb = raw['thumbnailUrl'];
    return YtMusicCollectionItem(
      browseId: browseId,
      title: title,
      subtitle: subtitle is String ? subtitle : '',
      thumbnailUrl: thumb is String ? thumb : null,
      type: type,
    );
  }

  /// True when both feeds would render identically.
  static bool sameFeed(List<YtMusicShelf> a, List<YtMusicShelf> b) {
    if (a.length != b.length) return false;
    return jsonEncode(shelvesToJson(a)) == jsonEncode(shelvesToJson(b));
  }
}
