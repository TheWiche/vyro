import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/vyro_audio_track.dart';
import 'yt_music_service/yt_music_merge_helpers.dart';
import 'yt_music_service/yt_music_models.dart';
import 'yt_music_service/yt_music_parser.dart';
import 'yt_music_service/yt_music_collection_parser.dart';
import 'yt_music_service/yt_music_parser_utils.dart';

export 'yt_music_service/yt_music_models.dart';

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
    YtMusicCategory(
      id: 'top',
      label: 'Éxitos hoy',
      searchQuery: 'top hits 2026 musica',
    ),
    YtMusicCategory(
      id: 'urbano',
      label: 'Urbano & Reggaeton',
      searchQuery: 'reggaeton urbano exitos',
    ),
    YtMusicCategory(
      id: 'pop',
      label: 'Pop Latino',
      searchQuery: 'pop latino musica',
    ),
    YtMusicCategory(
      id: 'focus',
      label: 'Focus & Lo-Fi',
      searchQuery: 'lofi chill beats',
    ),
    YtMusicCategory(
      id: 'workout',
      label: 'Gym & Energía',
      searchQuery: 'workout motivation music',
    ),
    YtMusicCategory(
      id: 'rock',
      label: 'Rock & Alternativo',
      searchQuery: 'rock classics hits',
    ),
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
          if (!ctrl.isClosed &&
              (addedAny || (!stillFetching && merged.isNotEmpty))) {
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
              .catchError(
                (_) => onBatch(const YtMusicSearchPage(), isSongs: true),
              ),
        );
        unawaited(
          _postSearchPage(query: trimmed, params: _videosSearchParams)
              .then((p) => onBatch(p, isSongs: false))
              .catchError(
                (_) => onBatch(const YtMusicSearchPage(), isSongs: false),
              ),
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
          page1.continuationToken != null &&
          page1.continuationToken!.isNotEmpty;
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

      final combined = appendUniqueYtMusicTracks(page1.tracks, page2.tracks);
      final combinedCols = appendUniqueYtMusicCollections(
        page1.collections,
        page2.collections,
      );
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
        final merged = mergeUniqueYtMusicTracks([
          songsPage.tracks,
          videosPage.tracks,
        ]);
        if (merged.isNotEmpty) {
          return YtMusicSearchPage(
            tracks: merged,
            continuationToken:
                songsPage.continuationToken ?? videosPage.continuationToken,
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
        final merged = mergeUniqueYtMusicTracks([page1.tracks, page2.tracks]);
        return YtMusicSearchPage(
          tracks: merged,
          collections: appendUniqueYtMusicCollections(
            page1.collections,
            page2.collections,
          ),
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
  Future<List<YtMusicShelf>> fetchDiscoveryFeed({
    bool forceRefresh = false,
  }) async {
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
            body: jsonEncode({'context': _clientContext, 'browseId': browseId}),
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
  Future<YtMusicCollectionDetail?> fetchCollectionDetail(
    String rawBrowseId,
  ) async {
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
            body: jsonEncode({'context': _clientContext, 'browseId': browseId}),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      YtMusicCollectionDetail? detail;
      if (response.body.length > 24576) {
        detail = await compute(_parseCollectionDetailIsolate, {
          'browseId': browseId,
          'body': response.body,
        });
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
  static YtMusicSearchPage parseSearchPageResponse(Map<String, dynamic> root) =>
      parseYtMusicSearchPageResponse(root);

  /// Parses `musicCarouselShelfRenderer` & `musicShelfRenderer` discovery shelves
  /// from `FEmusic_explore` or `FEmusic_home`.
  static List<YtMusicShelf> parseBrowseShelvesResponse(
    Map<String, dynamic> root,
  ) => parseYtMusicBrowseShelvesResponse(root);

  /// Parses an Album (`MPREb_...`), Artist (`UC...`), or Playlist (`VL...`) page.
  static YtMusicCollectionDetail? parseCollectionDetailResponse(
    String browseId,
    Map<String, dynamic> root,
  ) => parseYtMusicCollectionDetailResponse(browseId, root);

  /// Parses `musicResponsiveListItemRenderer` objects out of Innertube `/search` JSON.
  static List<VyroAudioTrack> parseSearchSongsResponse(
    Map<String, dynamic> root,
  ) => parseYtMusicSearchSongsResponse(root);

  /// Parses `playlistPanelVideoRenderer` entries and radio continuation token
  /// out of Innertube `/next` JSON.
  static YtMusicUpNextPage parseUpNextPageResponse(
    Map<String, dynamic> root, {
    String? excludeVideoId,
  }) => parseYtMusicUpNextPageResponse(root, excludeVideoId: excludeVideoId);

  /// Parses `playlistPanelVideoRenderer` entries out of Innertube `/next` JSON.
  static List<VyroAudioTrack> parseUpNextResponse(
    Map<String, dynamic> root, {
    String? excludeVideoId,
  }) => parseYtMusicUpNextResponse(root, excludeVideoId: excludeVideoId);

  static int parseDurationLabelToMs(String text) =>
      parseYtMusicDurationLabelToMs(text);
}
