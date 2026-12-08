import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/vyro_audio_track.dart';

enum YtMusicSearchFilter {
  all,
  songs,
  videos,
  albums,
  artists,
  playlists,
}

extension YtMusicSearchFilterExtension on YtMusicSearchFilter {
  String get label => switch (this) {
        YtMusicSearchFilter.all => 'Todo',
        YtMusicSearchFilter.songs => 'Canciones',
        YtMusicSearchFilter.videos => 'Videos',
        YtMusicSearchFilter.albums => 'Álbumes',
        YtMusicSearchFilter.artists => 'Artistas',
        YtMusicSearchFilter.playlists => 'Playlists',
      };

  bool get isCollectionFilter =>
      this == YtMusicSearchFilter.albums ||
      this == YtMusicSearchFilter.artists ||
      this == YtMusicSearchFilter.playlists;
}

enum YtMusicCollectionType {
  album,
  artist,
  playlist,
}

class YtMusicCollectionItem {
  final String browseId;
  final String title;
  final String subtitle;
  final String? thumbnailUrl;
  final YtMusicCollectionType type;

  const YtMusicCollectionItem({
    required this.browseId,
    required this.title,
    this.subtitle = '',
    this.thumbnailUrl,
    required this.type,
  });

  String? get shareableUrl {
    if (browseId.startsWith('UC')) {
      return 'https://music.youtube.com/channel/$browseId';
    }
    if (browseId.startsWith('VL')) {
      return 'https://music.youtube.com/playlist?list=${browseId.substring(2)}';
    }
    if (browseId.startsWith('PL') || browseId.startsWith('OLAK5uy_')) {
      return 'https://music.youtube.com/playlist?list=$browseId';
    }
    return null;
  }
}

class YtMusicShelf {
  final String title;
  final List<VyroAudioTrack> tracks;
  final List<YtMusicCollectionItem> collections;

  const YtMusicShelf({
    required this.title,
    this.tracks = const [],
    this.collections = const [],
  });

  bool get isEmpty => tracks.isEmpty && collections.isEmpty;
}

class YtMusicUpNextPage {
  final List<VyroAudioTrack> tracks;
  final String? continuationToken;

  const YtMusicUpNextPage({
    this.tracks = const [],
    this.continuationToken,
  });
}

class YtMusicCollectionDetail {
  final String browseId;
  final String title;
  final String subtitle;
  final String? artistName;
  final String? artistBrowseId;
  final String? thumbnailUrl;
  final YtMusicCollectionType type;
  final List<VyroAudioTrack> tracks;
  final List<YtMusicCollectionItem> albums;
  final List<YtMusicCollectionItem> singles;
  final List<YtMusicCollectionItem> related;
  final String? playlistUrl;

  const YtMusicCollectionDetail({
    required this.browseId,
    required this.title,
    this.subtitle = '',
    this.artistName,
    this.artistBrowseId,
    this.thumbnailUrl,
    required this.type,
    this.tracks = const [],
    this.albums = const [],
    this.singles = const [],
    this.related = const [],
    this.playlistUrl,
  });
}

class YtMusicSearchPage {
  final List<VyroAudioTrack> tracks;
  final List<YtMusicCollectionItem> collections;
  final String? continuationToken;
  final bool isPartial;

  const YtMusicSearchPage({
    this.tracks = const [],
    this.collections = const [],
    this.continuationToken,
    this.isPartial = false,
  });

  bool get isEmpty => tracks.isEmpty && collections.isEmpty;
}

class _CachedSearchEntry {
  final YtMusicSearchPage page;
  final DateTime expiresAt;
  const _CachedSearchEntry({required this.page, required this.expiresAt});
}

class _CachedFeedEntry {
  final List<YtMusicShelf> shelves;
  final DateTime expiresAt;
  const _CachedFeedEntry({required this.shelves, required this.expiresAt});
}

YtMusicSearchPage _parseSearchPageIsolate(String body) {
  final json = jsonDecode(body);
  if (json is! Map<String, dynamic>) return const YtMusicSearchPage();
  return YtMusicService.parseSearchPageResponse(json);
}

List<YtMusicShelf> _parseBrowseShelvesIsolate(String body) {
  final json = jsonDecode(body);
  if (json is! Map<String, dynamic>) return const [];
  return YtMusicService.parseBrowseShelvesResponse(json);
}

YtMusicCollectionDetail? _parseCollectionDetailIsolate(
  Map<String, String> payload,
) {
  final browseId = payload['browseId'] ?? '';
  final body = payload['body'] ?? '';
  final json = jsonDecode(body);
  if (json is! Map<String, dynamic>) return null;
  return YtMusicService.parseCollectionDetailResponse(browseId, json);
}

class YtMusicCategory {
  final String id;
  final String label;
  final String searchQuery;

  const YtMusicCategory({
    required this.id,
    required this.label,
    required this.searchQuery,
  });
}

/// Innertube YouTube Music (`WEB_REMIX`) service modeled after Metrolist's
/// direct Innertube client: fast song/video search, continuation pagination,
/// and endless Up Next queues.
class YtMusicService {
  YtMusicService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, _CachedSearchEntry> _searchCache = {};
  final Map<String, YtMusicCollectionDetail> _detailCache = {};
  final Map<String, String> _radioContinuationsBySeed = {};
  _CachedFeedEntry? _feedCache;
  DateTime? _lastWarmUpAt;

  static const String _baseUrl = 'https://music.youtube.com/youtubei/v1';
  static const String _songsSearchParams = 'EgWKAQIIAWoMEAMQBBAJEAoQBRAV';
  static const String _videosSearchParams = 'EgWKAQIQAWoMEAMQBBAJEAoQBRAV';
  static const String _albumsSearchParams = 'EgWKAQIYAWoMEAMQBBAJEAoQBRAV';
  static const String _artistsSearchParams = 'EgWKAQIgAWoMEAMQBBAJEAoQBRAV';
  static const String _playlistsSearchParams = 'EgeKAQQoAEAB';
  static const Map<String, dynamic> _clientContext = {
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20250101.01.00',
      'hl': 'es',
      'gl': 'CO',
    },
  };

  static const List<YtMusicCategory> quickCategories = [
    YtMusicCategory(id: 'top', label: 'Éxitos hoy', searchQuery: 'top hits 2026 musica'),
    YtMusicCategory(id: 'urbano', label: 'Urbano & Reggaeton', searchQuery: 'reggaeton urbano exitos'),
    YtMusicCategory(id: 'pop', label: 'Pop Latino', searchQuery: 'pop latino musica'),
    YtMusicCategory(id: 'focus', label: 'Focus & Lo-Fi', searchQuery: 'lofi chill beats'),
    YtMusicCategory(id: 'workout', label: 'Gym & Energía', searchQuery: 'workout motivation music'),
    YtMusicCategory(id: 'rock', label: 'Rock & Alternativo', searchQuery: 'rock classics hits'),
  ];

  Map<String, String> get _headers => const {
        'Content-Type': 'application/json',
        'Origin': 'https://music.youtube.com',
        'Referer': 'https://music.youtube.com/',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      };

  /// Pre-warms TLS + HTTP keep-alive connection to music.youtube.com so the
  /// first user search skips cold handshake overhead.
  Future<void> warmUp() async {
    final now = DateTime.now();
    if (_lastWarmUpAt != null &&
        now.difference(_lastWarmUpAt!) < const Duration(minutes: 3)) {
      return;
    }
    _lastWarmUpAt = now;
    try {
      await _client
          .head(
            Uri.parse('https://music.youtube.com/generate_204'),
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            },
          )
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  /// Streams progressive search waves as each Innertube batch returns (~0.5-0.8s
  /// for wave 1 instead of blocking until every page & filter finishes).
  Stream<YtMusicSearchPage> searchCatalogProgressive(
    String query, {
    YtMusicSearchFilter filter = YtMusicSearchFilter.all,
    bool Function()? isCancelled,
  }) async* {
    if (runtimeType != YtMusicService) {
      yield await searchCatalogPage(query, filter: filter);
      return;
    }

    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    final cacheKey = '${filter.name}:${trimmed.toLowerCase()}';
    final cached = _searchCache[cacheKey];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      yield cached.page;
      return;
    }

    try {
      if (filter == YtMusicSearchFilter.all) {
        final ctrl = StreamController<YtMusicSearchPage>();
        final merged = <VyroAudioTrack>[];
        final seenIds = <String>{};
        String? songsCont;
        String? videosCont;
        int remaining = 2;

        void onBatch(YtMusicSearchPage page, {required bool isSongs}) {
          if (isCancelled?.call() ?? false) {
            remaining--;
            if (remaining <= 0 && !ctrl.isClosed) ctrl.close();
            return;
          }
          if (isSongs) {
            songsCont = page.continuationToken ?? songsCont;
          } else {
            videosCont = page.continuationToken ?? videosCont;
          }
          bool addedAny = false;
          for (final t in page.tracks) {
            final key = t.effectiveVideoId ?? t.path;
            if (seenIds.add(key)) {
              merged.add(t);
              addedAny = true;
            }
          }
          remaining--;
          final stillFetching = remaining > 0;
          if (!ctrl.isClosed && (addedAny || (!stillFetching && merged.isNotEmpty))) {
            ctrl.add(
              YtMusicSearchPage(
                tracks: List<VyroAudioTrack>.unmodifiable(merged),
                continuationToken: songsCont ?? videosCont,
                isPartial: stillFetching,
              ),
            );
          }
          if (remaining <= 0 && !ctrl.isClosed) {
            ctrl.close();
          }
        }

        unawaited(
          _postSearchPage(query: trimmed, params: _songsSearchParams)
              .then((p) => onBatch(p, isSongs: true))
              .catchError((_) => onBatch(const YtMusicSearchPage(), isSongs: true)),
        );
        unawaited(
          _postSearchPage(query: trimmed, params: _videosSearchParams)
              .then((p) => onBatch(p, isSongs: false))
              .catchError((_) => onBatch(const YtMusicSearchPage(), isSongs: false)),
        );

        YtMusicSearchPage? lastPage;
        await for (final wave in ctrl.stream) {
          if (isCancelled?.call() ?? false) return;
          lastPage = wave;
          yield wave;
        }

        if (isCancelled?.call() ?? false) return;
        if (lastPage == null || lastPage.tracks.isEmpty) {
          final fallback = await _postSearchPage(query: trimmed);
          if (isCancelled?.call() ?? false) return;
          if (fallback.tracks.isNotEmpty) {
            _saveSearchCache(cacheKey, fallback);
          }
          yield fallback;
          return;
        }
        _saveSearchCache(
          cacheKey,
          YtMusicSearchPage(
            tracks: lastPage.tracks,
            continuationToken: lastPage.continuationToken,
            isPartial: false,
          ),
        );
        return;
      }

      final params = switch (filter) {
        YtMusicSearchFilter.videos => _videosSearchParams,
        YtMusicSearchFilter.albums => _albumsSearchParams,
        YtMusicSearchFilter.artists => _artistsSearchParams,
        YtMusicSearchFilter.playlists => _playlistsSearchParams,
        _ => _songsSearchParams,
      };
      final page1 = await _postSearchPage(
        query: trimmed,
        params: params,
        expectedCollectionType: switch (filter) {
          YtMusicSearchFilter.albums => YtMusicCollectionType.album,
          YtMusicSearchFilter.artists => YtMusicCollectionType.artist,
          YtMusicSearchFilter.playlists => YtMusicCollectionType.playlist,
          _ => null,
        },
      );
      if (isCancelled?.call() ?? false) return;

      if (page1.isEmpty) {
        final fallback = await _postSearchPage(query: trimmed);
        if (isCancelled?.call() ?? false) return;
        if (!fallback.isEmpty) {
          _saveSearchCache(cacheKey, fallback);
        }
        yield fallback;
        return;
      }

      final hasCont =
          page1.continuationToken != null && page1.continuationToken!.isNotEmpty;
      yield YtMusicSearchPage(
        tracks: page1.tracks,
        collections: page1.collections,
        continuationToken: page1.continuationToken,
        isPartial: hasCont && !filter.isCollectionFilter,
      );

      if (!hasCont || filter.isCollectionFilter) {
        _saveSearchCache(cacheKey, page1);
        return;
      }

      if (isCancelled?.call() ?? false) return;
      final page2 = await _postSearchPage(
        continuationToken: page1.continuationToken,
      );
      if (isCancelled?.call() ?? false) return;

      final combined = _appendUniqueTracks(page1.tracks, page2.tracks);
      final combinedCols =
          _appendUniqueCollections(page1.collections, page2.collections);
      final finalPage = YtMusicSearchPage(
        tracks: combined,
        collections: combinedCols,
        continuationToken: page2.continuationToken ?? page1.continuationToken,
        isPartial: false,
      );
      _saveSearchCache(cacheKey, finalPage);
      yield finalPage;
    } catch (_) {
      return;
    }
  }

  void _saveSearchCache(String key, YtMusicSearchPage page) {
    if (page.isEmpty) return;
    if (_searchCache.length >= 30) {
      _searchCache.remove(_searchCache.keys.first);
    }
    _searchCache[key] = _CachedSearchEntry(
      page: YtMusicSearchPage(
        tracks: page.tracks,
        collections: page.collections,
        continuationToken: page.continuationToken,
        isPartial: false,
      ),
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
    );
  }

  static List<YtMusicCollectionItem> _appendUniqueCollections(
    List<YtMusicCollectionItem> base,
    List<YtMusicCollectionItem> extra,
  ) {
    final seen = <String>{};
    final out = <YtMusicCollectionItem>[];
    for (final c in base) {
      if (seen.add(c.browseId)) out.add(c);
    }
    for (final c in extra) {
      if (seen.add(c.browseId)) out.add(c);
    }
    return out;
  }

  static List<VyroAudioTrack> _appendUniqueTracks(
    List<VyroAudioTrack> base,
    List<VyroAudioTrack> extra,
  ) {
    final seen = <String>{};
    final out = <VyroAudioTrack>[];
    for (final t in base) {
      if (seen.add(t.effectiveVideoId ?? t.path)) {
        out.add(t);
      }
    }
    for (final t in extra) {
      if (seen.add(t.effectiveVideoId ?? t.path)) {
        out.add(t);
      }
    }
    return out;
  }

  /// Searches YT Music catalog with filter support & continuation pagination.
  Future<YtMusicSearchPage> searchCatalogPage(
    String query, {
    YtMusicSearchFilter filter = YtMusicSearchFilter.all,
    String? continuationToken,
  }) async {
    if (continuationToken != null && continuationToken.isNotEmpty) {
      try {
        return await _postSearchPage(continuationToken: continuationToken);
      } catch (_) {
        return const YtMusicSearchPage();
      }
    }

    final trimmed = query.trim();
    if (trimmed.isEmpty) return const YtMusicSearchPage();

    try {
      if (filter == YtMusicSearchFilter.all) {
        final results = await Future.wait([
          _postSearchPage(query: trimmed, params: _songsSearchParams),
          _postSearchPage(query: trimmed, params: _videosSearchParams),
        ]);
        final songsPage = results[0];
        final videosPage = results[1];
        final merged = _mergeUniqueTracks([songsPage.tracks, videosPage.tracks]);
        if (merged.isNotEmpty) {
          return YtMusicSearchPage(
            tracks: merged,
            continuationToken: songsPage.continuationToken ?? videosPage.continuationToken,
          );
        }
        return await _postSearchPage(query: trimmed);
      }

      final params = switch (filter) {
        YtMusicSearchFilter.videos => _videosSearchParams,
        YtMusicSearchFilter.albums => _albumsSearchParams,
        YtMusicSearchFilter.artists => _artistsSearchParams,
        YtMusicSearchFilter.playlists => _playlistsSearchParams,
        _ => _songsSearchParams,
      };
      final page1 = await _postSearchPage(
        query: trimmed,
        params: params,
        expectedCollectionType: switch (filter) {
          YtMusicSearchFilter.albums => YtMusicCollectionType.album,
          YtMusicSearchFilter.artists => YtMusicCollectionType.artist,
          YtMusicSearchFilter.playlists => YtMusicCollectionType.playlist,
          _ => null,
        },
      );
      if (page1.isEmpty) {
        return await _postSearchPage(query: trimmed);
      }

      if (page1.continuationToken != null && !filter.isCollectionFilter) {
        final page2 = await _postSearchPage(
          continuationToken: page1.continuationToken,
        );
        final merged = _mergeUniqueTracks([page1.tracks, page2.tracks]);
        return YtMusicSearchPage(
          tracks: merged,
          collections: _appendUniqueCollections(page1.collections, page2.collections),
          continuationToken: page2.continuationToken ?? page1.continuationToken,
        );
      }
      return page1;
    } catch (_) {
      return const YtMusicSearchPage();
    }
  }

  /// Backward-compatible wrapper returning up to [limit] tracks.
  Future<List<VyroAudioTrack>> searchSongs(
    String query, {
    int limit = 40,
  }) async {
    final page = await searchCatalogPage(
      query,
      filter: YtMusicSearchFilter.songs,
    );
    return page.tracks.take(limit).toList();
  }

  Future<YtMusicSearchPage> _postSearchPage({
    String? query,
    String? params,
    String? continuationToken,
    YtMusicCollectionType? expectedCollectionType,
  }) async {
    final payload = <String, dynamic>{
      'context': _clientContext,
      if (continuationToken != null && continuationToken.isNotEmpty)
        'continuation': continuationToken
      else ...{
        'query': query ?? '',
        'params': ?params,
      },
    };
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/search?prettyPrint=false'),
          headers: _headers,
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return const YtMusicSearchPage();
    }
    YtMusicSearchPage parsed;
    if (response.body.length > 24576) {
      parsed = await compute(_parseSearchPageIsolate, response.body);
    } else {
      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) return const YtMusicSearchPage();
      parsed = parseSearchPageResponse(json);
    }
    if (expectedCollectionType != null && parsed.collections.isNotEmpty) {
      return YtMusicSearchPage(
        tracks: parsed.tracks,
        collections: parsed.collections
            .map(
              (c) => YtMusicCollectionItem(
                browseId: c.browseId,
                title: c.title,
                subtitle: c.subtitle,
                thumbnailUrl: c.thumbnailUrl,
                type: expectedCollectionType,
              ),
            )
            .toList(),
        continuationToken: parsed.continuationToken,
        isPartial: parsed.isPartial,
      );
    }
    return parsed;
  }

  /// Fetches Metrolist-style discovery shelves (Trending, New Albums, Charts,
  /// Popular Community Playlists) from YouTube Music `FEmusic_explore` + `FEmusic_home`.
  Future<List<YtMusicShelf>> fetchDiscoveryFeed({bool forceRefresh = false}) async {
    final cached = _feedCache;
    if (!forceRefresh &&
        cached != null &&
        DateTime.now().isBefore(cached.expiresAt)) {
      return cached.shelves;
    }
    try {
      final results = await Future.wait([
        _postBrowseShelves('FEmusic_explore'),
        _postBrowseShelves('FEmusic_home'),
      ]);
      final seenTitles = <String>{};
      final combined = <YtMusicShelf>[];
      for (final group in results) {
        for (final shelf in group) {
          if (shelf.isEmpty) continue;
          final key = shelf.title.toLowerCase();
          if (seenTitles.add(key)) {
            combined.add(shelf);
          }
        }
      }
      if (combined.isNotEmpty) {
        _feedCache = _CachedFeedEntry(
          shelves: combined,
          expiresAt: DateTime.now().add(const Duration(minutes: 10)),
        );
      }
      return combined;
    } catch (_) {
      return _feedCache?.shelves ?? const [];
    }
  }

  Future<List<YtMusicShelf>> _postBrowseShelves(String browseId) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/browse?prettyPrint=false'),
            headers: _headers,
            body: jsonEncode({
              'context': _clientContext,
              'browseId': browseId,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return const [];
      }
      if (response.body.length > 24576) {
        return await compute(_parseBrowseShelvesIsolate, response.body);
      }
      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) return const [];
      return parseBrowseShelvesResponse(json);
    } catch (_) {
      return const [];
    }
  }

  /// Fetches full detail for an Album (`MPREb_...`), Artist (`UC...`), or Playlist (`VL...`).
  Future<YtMusicCollectionDetail?> fetchCollectionDetail(String rawBrowseId) async {
    var browseId = rawBrowseId.trim();
    if (browseId.isEmpty) return null;
    if (browseId.startsWith('PL') && !browseId.startsWith('VL')) {
      browseId = 'VL$browseId';
    }
    final cached = _detailCache[browseId];
    if (cached != null) return cached;

    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/browse?prettyPrint=false'),
            headers: _headers,
            body: jsonEncode({
              'context': _clientContext,
              'browseId': browseId,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      YtMusicCollectionDetail? detail;
      if (response.body.length > 24576) {
        detail = await compute(
          _parseCollectionDetailIsolate,
          {'browseId': browseId, 'body': response.body},
        );
      } else {
        final json = jsonDecode(response.body);
        if (json is Map<String, dynamic>) {
          detail = parseCollectionDetailResponse(browseId, json);
        }
      }
      if (detail != null) {
        if (_detailCache.length >= 25) {
          _detailCache.remove(_detailCache.keys.first);
        }
        _detailCache[browseId] = detail;
      }
      return detail;
    } catch (_) {
      return null;
    }
  }

  static List<VyroAudioTrack> _mergeUniqueTracks(
    List<List<VyroAudioTrack>> groups,
  ) {
    final seen = <String>{};
    final out = <VyroAudioTrack>[];
    final maxLen = groups.fold<int>(
      0,
      (prev, g) => g.length > prev ? g.length : prev,
    );
    for (int i = 0; i < maxLen; i++) {
      for (final g in groups) {
        if (i >= g.length) continue;
        final t = g[i];
        final key = t.effectiveVideoId ?? t.path;
        if (seen.add(key)) {
          out.add(t);
        }
      }
    }
    return out;
  }

  /// Fetches YT Music Up Next radio recommendations (`RDAMVM<videoId>`) or
  /// paginates an active radio via [continuationToken].
  Future<YtMusicUpNextPage> getUpNextRadioPage({
    String? videoId,
    String? continuationToken,
    int limit = 25,
  }) async {
    final vid = videoId?.trim() ?? '';
    final cont = continuationToken?.trim() ?? '';
    if (cont.isEmpty) {
      if (vid.isEmpty) return const YtMusicUpNextPage();
      final tracks = await getUpNext(vid, limit: limit);
      return YtMusicUpNextPage(
        tracks: tracks,
        continuationToken: _radioContinuationsBySeed[vid],
      );
    }

    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/next?prettyPrint=false'),
            headers: _headers,
            body: jsonEncode({
              'context': _clientContext,
              'continuation': cont,
              'isAudioOnly': true,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return const YtMusicUpNextPage();
      }
      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) return const YtMusicUpNextPage();
      final page = parseUpNextPageResponse(
        json,
        excludeVideoId: vid.isEmpty ? null : vid,
      );
      if (vid.isNotEmpty &&
          page.continuationToken != null &&
          page.continuationToken!.isNotEmpty) {
        _radioContinuationsBySeed[vid] = page.continuationToken!;
      }
      if (page.tracks.length <= limit) return page;
      return YtMusicUpNextPage(
        tracks: page.tracks.take(limit).toList(),
        continuationToken: page.continuationToken,
      );
    } catch (_) {
      return const YtMusicUpNextPage();
    }
  }

  /// Fetches YT Music Up Next radio recommendations for a seed [videoId].
  Future<List<VyroAudioTrack>> getUpNext(
    String videoId, {
    int limit = 20,
  }) async {
    final vid = videoId.trim();
    if (vid.isEmpty) return const [];

    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/next?prettyPrint=false'),
            headers: _headers,
            body: jsonEncode({
              'context': _clientContext,
              'videoId': vid,
              'playlistId': 'RDAMVM$vid',
              'enablePersistentPlaylistPanel': true,
              'params': 'wAEB',
              'isAudioOnly': true,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return const [];
      }
      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) return const [];
      final page = parseUpNextPageResponse(json, excludeVideoId: vid);
      if (page.continuationToken != null &&
          page.continuationToken!.isNotEmpty) {
        _radioContinuationsBySeed[vid] = page.continuationToken!;
      }
      return page.tracks.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Parses both tracks, collections, and continuation token out of Innertube
  /// `/search` JSON in a single tree traversal.
  static YtMusicSearchPage parseSearchPageResponse(Map<String, dynamic> root) {
    final renderers = <Map<String, dynamic>>[];
    final contHolders = <Map<String, dynamic>>[];
    _collectSearchNodes(root, renderers, contHolders);

    final seenVids = <String>{};
    final seenBrowse = <String>{};
    final tracks = <VyroAudioTrack>[];
    final collections = <YtMusicCollectionItem>[];
    for (final r in renderers) {
      final track = _parseResponsiveListItem(r);
      if (track != null) {
        final vid = track.effectiveVideoId;
        if (vid != null && seenVids.add(vid)) {
          tracks.add(track);
        }
        continue;
      }
      final col = _parseResponsiveCollectionItem(r);
      if (col != null && seenBrowse.add(col.browseId)) {
        collections.add(col);
      }
    }

    String? token;
    for (final c in contHolders) {
      final candidate = (c['continuation'] as String?)?.trim();
      if (candidate != null && candidate.isNotEmpty) {
        token = candidate;
        break;
      }
    }
    return YtMusicSearchPage(
      tracks: tracks,
      collections: collections,
      continuationToken: token,
    );
  }

  /// Parses `musicCarouselShelfRenderer` & `musicShelfRenderer` discovery shelves
  /// from `FEmusic_explore` or `FEmusic_home`.
  static List<YtMusicShelf> parseBrowseShelvesResponse(Map<String, dynamic> root) {
    final carousels = <Map<String, dynamic>>[];
    _collectMapsByKey(root, 'musicCarouselShelfRenderer', carousels);

    final shelves = <YtMusicShelf>[];
    for (final c in carousels) {
      final headerTitle = _extractRunsTextFromRunsHolder(
        _readMap(c, ['header', 'musicCarouselShelfBasicHeaderRenderer', 'title']),
      );
      if (headerTitle.isEmpty) continue;
      final contents = c['contents'];
      if (contents is! List) continue;

      final tracks = <VyroAudioTrack>[];
      final collections = <YtMusicCollectionItem>[];
      final seenVids = <String>{};
      final seenCols = <String>{};

      for (final entry in contents) {
        if (entry is! Map<String, dynamic>) continue;
        final twoRow = entry['musicTwoRowItemRenderer'];
        if (twoRow is Map<String, dynamic>) {
          final parsed = _parseTwoRowItem(twoRow);
          if (parsed.track != null) {
            final vid = parsed.track!.effectiveVideoId;
            if (vid != null && seenVids.add(vid)) {
              tracks.add(parsed.track!);
            }
          } else if (parsed.collection != null) {
            if (seenCols.add(parsed.collection!.browseId)) {
              collections.add(parsed.collection!);
            }
          }
          continue;
        }
        final resp = entry['musicResponsiveListItemRenderer'];
        if (resp is Map<String, dynamic>) {
          final track = _parseResponsiveListItem(resp);
          if (track != null) {
            final vid = track.effectiveVideoId;
            if (vid != null && seenVids.add(vid)) {
              tracks.add(track);
            }
          } else {
            final col = _parseResponsiveCollectionItem(resp);
            if (col != null && seenCols.add(col.browseId)) {
              collections.add(col);
            }
          }
        }
      }

      if (tracks.isNotEmpty || collections.isNotEmpty) {
        shelves.add(
          YtMusicShelf(
            title: headerTitle,
            tracks: tracks,
            collections: collections,
          ),
        );
      }
    }
    return shelves;
  }

  /// Parses an Album (`MPREb_...`), Artist (`UC...`), or Playlist (`VL...`) page.
  static YtMusicCollectionDetail? parseCollectionDetailResponse(
    String browseId,
    Map<String, dynamic> root,
  ) {
    final type = _inferCollectionType(browseId);

    // 1. Header parsing (responsive header for album/playlist, immersive for artist)
    final immersiveHdr = _readMap(root, ['header', 'musicImmersiveHeaderRenderer']) ??
        _readMap(root, ['header', 'musicVisualHeaderRenderer']);
    final respHeaders = <Map<String, dynamic>>[];
    _collectMapsByKey(root, 'musicResponsiveHeaderRenderer', respHeaders);
    final respHdr = respHeaders.isNotEmpty ? respHeaders.first : null;
    final detailHdr = _readMap(root, ['header', 'musicDetailHeaderRenderer']);

    String title = '';
    String subtitle = '';
    String? artistName;
    String? artistBrowseId;
    String? thumbUrl;

    if (immersiveHdr != null) {
      title = _extractRunsTextFromRunsHolder(immersiveHdr['title']);
      subtitle = _extractRunsTextFromRunsHolder(immersiveHdr['subscriptionButton']?['subscribeButtonRenderer']?['subscriberCountText']) ;
      if (subtitle.isEmpty) {
        subtitle = _extractRunsTextFromRunsHolder(immersiveHdr['monthlyListenerCount']);
      }
      thumbUrl = _extractBestThumbnail(
        _readMap(immersiveHdr, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail']),
      );
    } else if (respHdr != null) {
      title = _extractRunsTextFromRunsHolder(respHdr['title']);
      subtitle = _extractRunsTextFromRunsHolder(respHdr['subtitle']);
      final strapRuns = _extractRunsRawList(respHdr['straplineTextOne']);
      if (strapRuns != null && strapRuns.isNotEmpty) {
        artistName = _extractRunsTextFromRunsHolder(respHdr['straplineTextOne']);
        artistBrowseId = _readString(
          strapRuns.first,
          ['navigationEndpoint', 'browseEndpoint', 'browseId'],
        );
      }
      thumbUrl = _extractBestThumbnail(
        _readMap(respHdr, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail']),
      );
    } else if (detailHdr != null) {
      title = _extractRunsTextFromRunsHolder(detailHdr['title']);
      subtitle = _extractRunsTextFromRunsHolder(detailHdr['subtitle']);
      thumbUrl = _extractBestThumbnail(
        _readMap(detailHdr, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail']),
      );
    }

    if (title.isEmpty) return null;

    // 2. Collect main track list (from secondaryContents or artist top shelf)
    final tracks = <VyroAudioTrack>[];
    final seenVids = <String>{};
    final shelfNodes = <Map<String, dynamic>>[];
    _collectMapsByKey(root, 'musicShelfRenderer', shelfNodes);
    _collectMapsByKey(root, 'musicPlaylistShelfRenderer', shelfNodes);

    for (final shelf in shelfNodes) {
      final contents = shelf['contents'];
      if (contents is! List) continue;
      for (final entry in contents) {
        if (entry is! Map<String, dynamic>) continue;
        final r = entry['musicResponsiveListItemRenderer'];
        if (r is! Map<String, dynamic>) continue;
        final parsedTrack = _parseResponsiveListItem(
          r,
          fallbackArtist: artistName,
          fallbackAlbum: type == YtMusicCollectionType.album ? title : null,
          fallbackThumb: thumbUrl,
        );
        if (parsedTrack == null) continue;
        final vid = parsedTrack.effectiveVideoId;
        if (vid != null && seenVids.add(vid)) {
          tracks.add(parsedTrack);
        }
      }
      if (tracks.isNotEmpty && type != YtMusicCollectionType.artist) break;
    }

    // 3. Collect artist/related carousels
    final carousels = parseBrowseShelvesResponse(root);
    final albums = <YtMusicCollectionItem>[];
    final singles = <YtMusicCollectionItem>[];
    final related = <YtMusicCollectionItem>[];
    for (final shelf in carousels) {
      final lower = shelf.title.toLowerCase();
      if (lower.contains('single') || lower.contains('ep')) {
        singles.addAll(shelf.collections);
      } else if (lower.contains('álbum') || lower.contains('album')) {
        albums.addAll(shelf.collections);
      } else {
        related.addAll(shelf.collections);
      }
    }

    String? playlistUrl;
    final playlistId = _readString(
      respHdr ?? const {},
      ['buttons', '0', 'musicPlayButtonRenderer', 'playNavigationEndpoint', 'watchPlaylistEndpoint', 'playlistId'],
    );
    if (browseId.startsWith('VL')) {
      playlistUrl = 'https://music.youtube.com/playlist?list=${browseId.substring(2)}';
    } else if (browseId.startsWith('MPREb_') || browseId.startsWith('OLAK5uy_')) {
      final pid = playlistId ?? browseId;
      playlistUrl = pid.startsWith('OLAK5uy_') || pid.startsWith('PL')
          ? 'https://music.youtube.com/playlist?list=$pid'
          : null;
    }
    if (playlistUrl == null) {
      final watchPls = <Map<String, dynamic>>[];
      _collectMapsByKey(root, 'watchPlaylistEndpoint', watchPls);
      for (final wp in watchPls) {
        final pid = (wp['playlistId'] as String?)?.trim();
        if (pid != null && pid.isNotEmpty) {
          playlistUrl = 'https://music.youtube.com/playlist?list=$pid';
          break;
        }
      }
    }

    return YtMusicCollectionDetail(
      browseId: browseId,
      title: title,
      subtitle: subtitle,
      artistName: artistName,
      artistBrowseId: artistBrowseId,
      thumbnailUrl: thumbUrl,
      type: type,
      tracks: tracks,
      albums: albums,
      singles: singles,
      related: related,
      playlistUrl: playlistUrl,
    );
  }

  static YtMusicCollectionType _inferCollectionType(String browseId) {
    if (browseId.startsWith('UC')) return YtMusicCollectionType.artist;
    if (browseId.startsWith('MPREb_') || browseId.startsWith('OLAK5uy_')) {
      return YtMusicCollectionType.album;
    }
    return YtMusicCollectionType.playlist;
  }

  static void _collectSearchNodes(
    dynamic node,
    List<Map<String, dynamic>> renderersOut,
    List<Map<String, dynamic>> contOut,
  ) {
    if (node is Map<String, dynamic>) {
      final item = node['musicResponsiveListItemRenderer'];
      if (item is Map<String, dynamic>) {
        renderersOut.add(item);
      }
      final cont = node['nextContinuationData'];
      if (cont is Map<String, dynamic>) {
        contOut.add(cont);
      }
      for (final value in node.values) {
        _collectSearchNodes(value, renderersOut, contOut);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectSearchNodes(item, renderersOut, contOut);
      }
    }
  }

  /// Parses `musicResponsiveListItemRenderer` objects out of Innertube `/search` JSON.
  static List<VyroAudioTrack> parseSearchSongsResponse(Map<String, dynamic> root) {
    final renderers = <Map<String, dynamic>>[];
    _collectMapsByKey(root, 'musicResponsiveListItemRenderer', renderers);

    final seen = <String>{};
    final tracks = <VyroAudioTrack>[];

    for (final r in renderers) {
      final track = _parseResponsiveListItem(r);
      if (track == null) continue;
      final vid = track.effectiveVideoId;
      if (vid == null || !seen.add(vid)) continue;
      tracks.add(track);
    }
    return tracks;
  }

  /// Parses `playlistPanelVideoRenderer` entries and radio continuation token
  /// out of Innertube `/next` JSON.
  static YtMusicUpNextPage parseUpNextPageResponse(
    Map<String, dynamic> root, {
    String? excludeVideoId,
  }) {
    final renderers = <Map<String, dynamic>>[];
    final radioContNodes = <Map<String, dynamic>>[];
    final nextContNodes = <Map<String, dynamic>>[];
    _collectUpNextNodes(root, renderers, radioContNodes, nextContNodes);

    final seen = <String>{};
    if (excludeVideoId != null && excludeVideoId.isNotEmpty) {
      seen.add(excludeVideoId);
    }
    final tracks = <VyroAudioTrack>[];

    for (final r in renderers) {
      final track = _parsePlaylistPanelVideo(r);
      if (track == null) continue;
      final vid = track.effectiveVideoId;
      if (vid == null || !seen.add(vid)) continue;
      tracks.add(track);
    }

    String? nextToken;
    for (final node in [...radioContNodes, ...nextContNodes]) {
      final tok = (node['continuation'] as String?)?.trim();
      if (tok != null && tok.isNotEmpty) {
        nextToken = tok;
        break;
      }
    }

    return YtMusicUpNextPage(
      tracks: tracks,
      continuationToken: nextToken,
    );
  }

  /// Parses `playlistPanelVideoRenderer` entries out of Innertube `/next` JSON.
  static List<VyroAudioTrack> parseUpNextResponse(
    Map<String, dynamic> root, {
    String? excludeVideoId,
  }) {
    return parseUpNextPageResponse(root, excludeVideoId: excludeVideoId).tracks;
  }

  static void _collectUpNextNodes(
    dynamic node,
    List<Map<String, dynamic>> renderersOut,
    List<Map<String, dynamic>> radioContOut,
    List<Map<String, dynamic>> nextContOut,
  ) {
    if (node is Map<String, dynamic>) {
      final renderer = node['playlistPanelVideoRenderer'];
      if (renderer is Map<String, dynamic>) {
        renderersOut.add(renderer);
      }
      final radioCont = node['nextRadioContinuationData'];
      if (radioCont is Map<String, dynamic>) {
        radioContOut.add(radioCont);
      }
      final nextCont = node['nextContinuationData'];
      if (nextCont is Map<String, dynamic>) {
        nextContOut.add(nextCont);
      }
      for (final value in node.values) {
        _collectUpNextNodes(value, renderersOut, radioContOut, nextContOut);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectUpNextNodes(item, renderersOut, radioContOut, nextContOut);
      }
    }
  }

  static VyroAudioTrack? _parseResponsiveListItem(
    Map<String, dynamic> r, {
    String? fallbackArtist,
    String? fallbackAlbum,
    String? fallbackThumb,
  }) {
    String? videoId = _readString(r, ['playlistItemData', 'videoId']);
    videoId ??= _readString(
      r,
      ['overlay', 'musicItemThumbnailOverlayRenderer', 'content', 'musicPlayButtonRenderer', 'playNavigationEndpoint', 'watchEndpoint', 'videoId'],
    );
    videoId ??= _readString(
      r,
      ['navigationEndpoint', 'watchEndpoint', 'videoId'],
    );
    if (videoId == null || videoId.isEmpty) return null;

    final flexCols = r['flexColumns'];
    String title = '';
    String? artist;
    String? album;
    int durationMs = 0;

    if (flexCols is List && flexCols.isNotEmpty) {
      final col0 = flexCols[0];
      title = _extractRunsText(
        col0 is Map ? col0['musicResponsiveListItemFlexColumnRenderer'] : null,
      );

      if (flexCols.length > 1) {
        final col1 = flexCols[1];
        final runs = _extractRunsList(
          col1 is Map ? col1['musicResponsiveListItemFlexColumnRenderer'] : null,
        );
        final parts = <String>[];
        for (final run in runs) {
          final text = (run['text'] as String? ?? '').trim();
          if (text.isEmpty || text == '•' || text == '&' || text == ',') {
            continue;
          }
          if (_looksLikeDuration(text)) {
            durationMs = parseDurationLabelToMs(text);
          } else if (!_isCategoryLabel(text)) {
            parts.add(text);
          }
        }
        if (parts.isNotEmpty) {
          artist = parts.first;
        }
        if (parts.length > 1) {
          album = parts[1];
        }
      }
    }

    if (title.isEmpty) return null;

    if (durationMs == 0) {
      final fixedCols = r['fixedColumns'];
      if (fixedCols is List && fixedCols.isNotEmpty) {
        final col0 = fixedCols[0];
        final durText = _extractRunsText(
          col0 is Map ? col0['musicResponsiveListItemFixedColumnRenderer'] : null,
        );
        if (_looksLikeDuration(durText)) {
          durationMs = parseDurationLabelToMs(durText);
        }
      }
    }

    final thumbUrl = _extractBestThumbnail(
          _readMap(r, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail']),
        ) ??
        fallbackThumb;

    return VyroAudioTrack(
      path: 'ytm://$videoId',
      videoId: videoId,
      title: title,
      artist: artist ?? fallbackArtist,
      album: album ?? fallbackAlbum,
      durationMs: durationMs,
      thumbnailUrl: thumbUrl,
      isOnlineTrack: true,
    );
  }

  static YtMusicCollectionItem? _parseResponsiveCollectionItem(
    Map<String, dynamic> r,
  ) {
    final browseId = _readString(
          r,
          ['navigationEndpoint', 'browseEndpoint', 'browseId'],
        ) ??
        _readString(
          r,
          ['overlay', 'musicItemThumbnailOverlayRenderer', 'content', 'musicPlayButtonRenderer', 'playNavigationEndpoint', 'watchPlaylistEndpoint', 'playlistId'],
        );
    if (browseId == null || browseId.isEmpty) return null;

    final flexCols = r['flexColumns'];
    String title = '';
    String subtitle = '';
    if (flexCols is List && flexCols.isNotEmpty) {
      final col0 = flexCols[0];
      title = _extractRunsText(
        col0 is Map ? col0['musicResponsiveListItemFlexColumnRenderer'] : null,
      );
      if (flexCols.length > 1) {
        final col1 = flexCols[1];
        subtitle = _extractRunsText(
          col1 is Map ? col1['musicResponsiveListItemFlexColumnRenderer'] : null,
        );
      }
    }
    if (title.isEmpty) return null;

    final thumbUrl = _extractBestThumbnail(
      _readMap(r, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail']),
    );
    return YtMusicCollectionItem(
      browseId: browseId,
      title: title,
      subtitle: subtitle,
      thumbnailUrl: thumbUrl,
      type: _inferCollectionType(browseId),
    );
  }

  static ({VyroAudioTrack? track, YtMusicCollectionItem? collection})
      _parseTwoRowItem(Map<String, dynamic> r) {
    final title = _extractRunsTextFromRunsHolder(r['title']);
    if (title.isEmpty) return (track: null, collection: null);
    final subtitle = _extractRunsTextFromRunsHolder(r['subtitle']);
    final thumbUrl = _extractBestThumbnail(
      _readMap(r, ['thumbnailRenderer', 'musicThumbnailRenderer', 'thumbnail']),
    );

    final videoId = _readString(
      r,
      ['navigationEndpoint', 'watchEndpoint', 'videoId'],
    );
    if (videoId != null && videoId.isNotEmpty) {
      final artistPart = subtitle
          .split('•')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty && !_isCategoryLabel(e))
          .firstOrNull;
      return (
        track: VyroAudioTrack(
          path: 'ytm://$videoId',
          videoId: videoId,
          title: title,
          artist: artistPart ?? subtitle,
          thumbnailUrl: thumbUrl,
          isOnlineTrack: true,
        ),
        collection: null,
      );
    }

    final browseId = _readString(
      r,
      ['navigationEndpoint', 'browseEndpoint', 'browseId'],
    );
    if (browseId != null && browseId.isNotEmpty) {
      return (
        track: null,
        collection: YtMusicCollectionItem(
          browseId: browseId,
          title: title,
          subtitle: subtitle,
          thumbnailUrl: thumbUrl,
          type: _inferCollectionType(browseId),
        ),
      );
    }
    return (track: null, collection: null);
  }

  static VyroAudioTrack? _parsePlaylistPanelVideo(Map<String, dynamic> r) {
    final videoId = (r['videoId'] as String?)?.trim() ??
        _readString(r, ['navigationEndpoint', 'watchEndpoint', 'videoId']);
    if (videoId == null || videoId.isEmpty) return null;

    final title = _extractRunsTextFromRunsHolder(r['title']);
    if (title.isEmpty) return null;

    final bylineRuns = _extractRunsRawList(r['shortBylineText']) ??
        _extractRunsRawList(r['longBylineText']);
    String? artist;
    if (bylineRuns != null) {
      for (final run in bylineRuns) {
        final t = (run['text'] as String? ?? '').trim();
        if (t.isNotEmpty && t != '•' && !_looksLikeDuration(t)) {
          artist = t;
          break;
        }
      }
    }

    final durText = _extractRunsTextFromRunsHolder(r['lengthText']);
    final durationMs =
        _looksLikeDuration(durText) ? parseDurationLabelToMs(durText) : 0;
    final thumbUrl = _extractBestThumbnail(r['thumbnail'] as Map<String, dynamic>?);

    return VyroAudioTrack(
      path: 'ytm://$videoId',
      videoId: videoId,
      title: title,
      artist: artist,
      durationMs: durationMs,
      thumbnailUrl: thumbUrl,
      isOnlineTrack: true,
    );
  }

  static void _collectMapsByKey(
    dynamic node,
    String targetKey,
    List<Map<String, dynamic>> out,
  ) {
    if (node is Map<String, dynamic>) {
      final candidate = node[targetKey];
      if (candidate is Map<String, dynamic>) {
        out.add(candidate);
      }
      for (final value in node.values) {
        _collectMapsByKey(value, targetKey, out);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectMapsByKey(item, targetKey, out);
      }
    }
  }

  static String? _readString(Map<String, dynamic> map, List<String> path) {
    dynamic cur = map;
    for (final key in path) {
      if (cur is Map && cur.containsKey(key)) {
        cur = cur[key];
      } else {
        return null;
      }
    }
    return cur is String ? cur.trim() : null;
  }

  static Map<String, dynamic>? _readMap(
    Map<String, dynamic> map,
    List<String> path,
  ) {
    dynamic cur = map;
    for (final key in path) {
      if (cur is Map && cur.containsKey(key)) {
        cur = cur[key];
      } else {
        return null;
      }
    }
    return cur is Map<String, dynamic> ? cur : null;
  }

  static String _extractRunsText(dynamic renderer) {
    if (renderer is! Map) return '';
    return _extractRunsTextFromRunsHolder(renderer['text']);
  }

  static String _extractRunsTextFromRunsHolder(dynamic textHolder) {
    final runs = _extractRunsRawList(textHolder);
    if (runs == null) {
      if (textHolder is Map && textHolder['simpleText'] is String) {
        return (textHolder['simpleText'] as String).trim();
      }
      return '';
    }
    return runs
        .map((e) => (e['text'] as String? ?? ''))
        .join()
        .trim();
  }

  static List<Map<String, dynamic>> _extractRunsList(dynamic renderer) {
    if (renderer is! Map) return const [];
    return _extractRunsRawList(renderer['text']) ?? const [];
  }

  static List<Map<String, dynamic>>? _extractRunsRawList(dynamic textHolder) {
    if (textHolder is! Map) return null;
    final runs = textHolder['runs'];
    if (runs is! List) return null;
    return runs.whereType<Map<String, dynamic>>().toList();
  }

  static String? _extractBestThumbnail(Map<String, dynamic>? thumbnailMap) {
    if (thumbnailMap == null) return null;
    final thumbs = thumbnailMap['thumbnails'];
    if (thumbs is! List || thumbs.isEmpty) return null;
    Map<String, dynamic>? best;
    int bestWidth = -1;
    for (final item in thumbs) {
      if (item is Map<String, dynamic>) {
        final w = (item['width'] as num?)?.toInt() ?? 0;
        if (w >= bestWidth) {
          bestWidth = w;
          best = item;
        }
      }
    }
    final url = (best?['url'] as String?)?.trim();
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('//')) return 'https:$url';
    return url;
  }

  static bool _looksLikeDuration(String text) {
    return RegExp(r'^\d{1,2}(:\d{2}){1,2}$').hasMatch(text.trim());
  }

  static bool _isCategoryLabel(String text) {
    final lower = text.toLowerCase();
    return lower == 'song' ||
        lower == 'canción' ||
        lower == 'video' ||
        lower == 'album' ||
        lower == 'álbum' ||
        lower == 'single' ||
        lower == 'ep' ||
        lower.contains('plays') ||
        lower.contains('reproducciones') ||
        lower.contains('views') ||
        lower.contains('vistas');
  }

  static int parseDurationLabelToMs(String text) {
    final parts = text.trim().split(':');
    if (parts.length < 2 || parts.length > 3) return 0;
    try {
      final nums = parts.map(int.parse).toList();
      if (nums.length == 2) {
        return (nums[0] * 60 + nums[1]) * 1000;
      }
      return (nums[0] * 3600 + nums[1] * 60 + nums[2]) * 1000;
    } catch (_) {
      return 0;
    }
  }
}
