import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/playlist_preview.dart';
import 'youtube_extractor.dart';

enum SpotifyEntityKind {
  track,
  playlist,
  album,
  shortLink,
}

class SpotifyParsedLink {
  final SpotifyEntityKind kind;
  final String id;
  final String canonicalUrl;

  const SpotifyParsedLink({
    required this.kind,
    required this.id,
    required this.canonicalUrl,
  });
}

class SpotifyTrackMetadata {
  final String id;
  final String sourceUrl;
  final String title;
  final String artist;
  final String? thumbnailUrl;
  final Duration? duration;

  const SpotifyTrackMetadata({
    required this.id,
    required this.sourceUrl,
    required this.title,
    required this.artist,
    this.thumbnailUrl,
    this.duration,
  });
}

/// Extracts track, album, and public playlist metadata directly from Spotify's
/// public embed `__NEXT_DATA__` / oEmbed endpoints without requiring API keys
/// or user login.
class SpotifyExtractor {
  final http.Client _client;

  SpotifyExtractor({http.Client? client}) : _client = client ?? MobileHttpClient();

  static bool isSpotifyUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host.contains('spotify.com') ||
        host == 'spotify.link' ||
        host.endsWith('.spotify.link') ||
        host == 'spoti.fi';
  }

  static SpotifyParsedLink? parseSpotifyLink(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (!isSpotifyUrl(trimmed)) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    final host = uri.host.toLowerCase();
    if (host.contains('spotify.link') || host == 'spoti.fi') {
      return SpotifyParsedLink(
        kind: SpotifyEntityKind.shortLink,
        id: uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '',
        canonicalUrl: trimmed,
      );
    }

    // Handle optional /intl-es/ or /embed/ prefix cleanly
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    for (int i = 0; i < segments.length - 1; i++) {
      final type = segments[i].toLowerCase();
      final id = segments[i + 1];
      if (id.isEmpty) continue;
      if (type == 'track') {
        return SpotifyParsedLink(
          kind: SpotifyEntityKind.track,
          id: id,
          canonicalUrl: 'https://open.spotify.com/track/$id',
        );
      }
      if (type == 'playlist') {
        return SpotifyParsedLink(
          kind: SpotifyEntityKind.playlist,
          id: id,
          canonicalUrl: 'https://open.spotify.com/playlist/$id',
        );
      }
      if (type == 'album') {
        return SpotifyParsedLink(
          kind: SpotifyEntityKind.album,
          id: id,
          canonicalUrl: 'https://open.spotify.com/album/$id',
        );
      }
    }

    return null;
  }

  /// Resolves `spotify.link` / `spoti.fi` short share links into canonical open.spotify.com URLs.
  Future<SpotifyParsedLink?> resolveLink(String rawUrl) async {
    final initial = parseSpotifyLink(rawUrl);
    if (initial == null) return null;
    if (initial.kind != SpotifyEntityKind.shortLink) return initial;

    try {
      final req = http.Request('GET', Uri.parse(initial.canonicalUrl))
        ..followRedirects = true
        ..maxRedirects = 5;
      final streamed = await _client.send(req).timeout(const Duration(seconds: 7));
      final finalUrl = streamed.request?.url.toString() ?? rawUrl;
      await streamed.stream.drain<void>();
      final resolved = parseSpotifyLink(finalUrl);
      if (resolved != null && resolved.kind != SpotifyEntityKind.shortLink) {
        return resolved;
      }

      // Some short links use HTML meta refresh or og:url redirect
      final htmlRes = await _client
          .get(Uri.parse(initial.canonicalUrl))
          .timeout(const Duration(seconds: 7));
      if (htmlRes.statusCode == 200) {
        final match = RegExp(
          r'https:\/\/open\.spotify\.com\/(?:track|playlist|album)\/[a-zA-Z0-9]+',
        ).firstMatch(htmlRes.body);
        if (match != null) {
          return parseSpotifyLink(match.group(0)!);
        }
      }
    } catch (_) {}

    return null;
  }

  Future<SpotifyTrackMetadata> fetchTrackInfo(String rawUrl) async {
    final parsed = await resolveLink(rawUrl);
    if (parsed == null || parsed.kind != SpotifyEntityKind.track) {
      throw Exception('El enlace no corresponde a una canción válida de Spotify.');
    }

    final embedUrl = 'https://open.spotify.com/embed/track/${parsed.id}';
    try {
      final res = await _client
          .get(Uri.parse(embedUrl))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final nextData = _extractNextData(res.body);
        final entity = _extractEntity(nextData);
        if (entity != null) {
          final title = (entity['name'] ?? entity['title'])?.toString().trim() ?? '';
          final artist = _extractArtistsString(entity);
          final durationMs = (entity['duration'] as num?)?.toInt();
          final thumb = _extractBestArtwork(entity);
          if (title.isNotEmpty) {
            return SpotifyTrackMetadata(
              id: parsed.id,
              sourceUrl: parsed.canonicalUrl,
              title: title,
              artist: artist,
              thumbnailUrl: thumb,
              duration: durationMs != null && durationMs > 0
                  ? Duration(milliseconds: durationMs)
                  : null,
            );
          }
        }
      }
    } catch (_) {}

    // Fallback to Spotify public oEmbed endpoint
    try {
      final oembedUri = Uri.https('open.spotify.com', '/oembed', {
        'url': parsed.canonicalUrl,
      });
      final res = await _client.get(oembedUri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final rawTitle = (data['title'] as String?)?.trim() ?? '';
          final thumb = (data['thumbnail_url'] as String?)?.trim();
          if (rawTitle.isNotEmpty) {
            return SpotifyTrackMetadata(
              id: parsed.id,
              sourceUrl: parsed.canonicalUrl,
              title: rawTitle,
              artist: '',
              thumbnailUrl: thumb,
            );
          }
        }
      }
    } catch (_) {}

    throw Exception('No se pudo leer la información de esta canción en Spotify.');
  }

  Stream<PlaylistPreview> streamPlaylistOrAlbum(String rawUrl) async* {
    final parsed = await resolveLink(rawUrl);
    if (parsed == null ||
        (parsed.kind != SpotifyEntityKind.playlist &&
            parsed.kind != SpotifyEntityKind.album)) {
      throw Exception('Enlace de lista o álbum de Spotify inválido.');
    }

    final isAlbum = parsed.kind == SpotifyEntityKind.album;
    final segment = isAlbum ? 'album' : 'playlist';
    final platformLabel = isAlbum ? 'Spotify Álbum' : 'Lista de Spotify';

    yield PlaylistPreview(
      sourceUrl: parsed.canonicalUrl,
      title: isAlbum ? 'Cargando álbum de Spotify...' : 'Cargando lista de Spotify...',
      author: 'Spotify',
      platformLabel: platformLabel,
      isSpotifySource: true,
      isLoadingItems: true,
    );

    final embedUrl = 'https://open.spotify.com/embed/$segment/${parsed.id}';
    final res = await _client
        .get(Uri.parse(embedUrl))
        .timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception(
        'Spotify devolvió código ${res.statusCode}. Verifica que la lista sea pública.',
      );
    }

    final nextData = _extractNextData(res.body);
    final entity = _extractEntity(nextData);
    if (entity == null) {
      throw Exception(
        'No se pudieron leer las canciones. Recuerda que solo funcionan listas públicas de Spotify.',
      );
    }

    final playlistTitle =
        (entity['name'] ?? entity['title'])?.toString().trim().isNotEmpty == true
            ? (entity['name'] ?? entity['title']).toString().trim()
            : platformLabel;
    final playlistAuthor = _extractArtistsString(entity).isNotEmpty
        ? _extractArtistsString(entity)
        : (entity['subtitle']?.toString().trim().isNotEmpty == true
            ? entity['subtitle'].toString().trim()
            : 'Spotify');
    final coverArt = _extractBestArtwork(entity);

    final rawTracks = entity['trackList'];
    if (rawTracks is! List || rawTracks.isEmpty) {
      throw Exception(
        'Esta lista no devolvió pistas públicas (puede ser privada o mix personalizado).',
      );
    }

    final items = <PlaylistTrackItem>[];
    for (int i = 0; i < rawTracks.length; i++) {
      final raw = rawTracks[i];
      if (raw is! Map) continue;
      final trackTitle = (raw['title'] ?? raw['name'])?.toString().trim() ?? '';
      if (trackTitle.isEmpty) continue;
      final trackArtist = (raw['subtitle']?.toString().trim() ?? '')
          .replaceAll('\u00A0', ' ')
          .trim();
      final uriStr = raw['uri']?.toString() ?? 'sp_$i';
      final durationMs = (raw['duration'] as num?)?.toInt();

      items.add(
        PlaylistTrackItem(
          id: '$uriStr#$i',
          title: trackTitle,
          artist: trackArtist.isNotEmpty ? trackArtist : playlistAuthor,
          duration: durationMs != null && durationMs > 0
              ? Duration(milliseconds: durationMs)
              : null,
          thumbnailUrl: coverArt,
          selected: true,
        ),
      );
    }

    if (items.isEmpty) {
      throw Exception('No se encontraron canciones en este enlace de Spotify.');
    }

    yield PlaylistPreview(
      sourceUrl: parsed.canonicalUrl,
      title: playlistTitle,
      author: playlistAuthor,
      thumbnailUrl: coverArt,
      platformLabel: platformLabel,
      isSpotifySource: true,
      isLoadingItems: false,
      expectedTotalCount: items.length,
      items: items,
    );
  }

  static Map<String, dynamic>? _extractNextData(String html) {
    final match = RegExp(
      r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (match == null) return null;
    try {
      final decoded = jsonDecode(match.group(1)!);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _extractEntity(Map<String, dynamic>? nextData) {
    if (nextData == null) return null;
    try {
      final props = nextData['props'] as Map?;
      final pageProps = props?['pageProps'] as Map?;
      final state = pageProps?['state'] as Map?;
      final data = state?['data'] as Map?;
      final entity = data?['entity'];
      if (entity is Map<String, dynamic>) return entity;
      if (entity is Map) return Map<String, dynamic>.from(entity);
    } catch (_) {}
    return null;
  }

  static String _extractArtistsString(Map<String, dynamic> entity) {
    final artists = entity['artists'];
    if (artists is List && artists.isNotEmpty) {
      final names = artists
          .whereType<Map>()
          .map((a) => a['name']?.toString().trim() ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
      if (names.isNotEmpty) return names.join(', ');
    }
    return '';
  }

  static String? _extractBestArtwork(Map<String, dynamic> entity) {
    final visual = entity['visualIdentity'];
    if (visual is Map) {
      final imgs = visual['image'];
      if (imgs is List && imgs.isNotEmpty) {
        final sorted = imgs.whereType<Map>().toList()
          ..sort(
            (a, b) => ((b['maxWidth'] as num?)?.toInt() ?? 0).compareTo(
              (a['maxWidth'] as num?)?.toInt() ?? 0,
            ),
          );
        final best = sorted.first['url']?.toString().trim();
        if (best != null && best.isNotEmpty) return best;
      }
    }
    final coverArt = entity['coverArt'];
    if (coverArt is Map) {
      final sources = coverArt['sources'];
      if (sources is List && sources.isNotEmpty) {
        final first = sources.first;
        if (first is Map) {
          final url = first['url']?.toString().trim();
          if (url != null && url.isNotEmpty) return url;
        }
      }
    }
    return null;
  }

  void close() {
    _client.close();
  }
}
