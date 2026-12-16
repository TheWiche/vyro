import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../utils/thumbnail_url.dart';
import 'audio_tags.dart';

/// Returns the image at [url] as bytes, or null when it cannot be had.
typedef CoverFetcher = Future<Uint8List?> Function(String url);

/// Covers beyond this are not worth carrying inside every song.
const int _maxCoverBytes = 3 * 1024 * 1024;

/// Puts title, artist and cover inside a downloaded song.
class SongTagger {
  SongTagger._();

  /// Downloads the best version of a thumbnail (JPEG or PNG only).
  static Future<Uint8List?> fetchCover(
    String url, {
    http.Client? client,
  }) async {
    if (!url.startsWith('http')) return null;
    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      for (final candidate in VyroThumbnailUrl.candidates(url, 720)) {
        try {
          final response = await httpClient
              .get(Uri.parse(candidate))
              .timeout(const Duration(seconds: 8));
          final bytes = response.bodyBytes;
          if (response.statusCode == 200 &&
              bytes.length <= _maxCoverBytes &&
              _isImage(bytes)) {
            return bytes;
          }
        } catch (_) {}
      }
      return null;
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  static bool _isImage(Uint8List b) =>
      b.length > 8 &&
      ((b[0] == 0xFF && b[1] == 0xD8) || (b[0] == 0x89 && b[1] == 0x50));

  /// Song name and artist from a download's title and channel name.
  static ({String title, String? artist}) names(String title, String? author) {
    var song = title.trim();
    var artist = (author ?? '')
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .trim();
    if (artist == 'YouTube' || artist == 'Web Directo') artist = '';

    final separator = song.indexOf(' - ');
    if (separator > 0) {
      final left = song.substring(0, separator).trim();
      final right = song.substring(separator + 3).trim();
      String squash(String s) =>
          s.toLowerCase().replaceAll(RegExp(r'[\s_]+|vevo$|official$'), '');
      final related =
          artist.isEmpty ||
          squash(left).contains(squash(artist)) ||
          squash(artist).contains(squash(left));
      if (related && right.isNotEmpty) {
        song = right;
        artist = left;
      }
    }
    return (title: song, artist: artist.isEmpty ? null : artist);
  }

  /// Tags [file]; false when its format cannot hold tags or writing failed.
  /// Never throws: a song without a cover is still a good download.
  static Future<bool> tag(
    File file, {
    required String title,
    String? author,
    String? thumbnailUrl,
    CoverFetcher fetch = fetchCover,
  }) async {
    try {
      if (!await isTaggableAudio(file)) return false;
      final cover = (thumbnailUrl ?? '').isEmpty
          ? null
          : await fetch(thumbnailUrl!);
      final found = names(title, author);
      return await writeAudioTags(
        file,
        AudioTags(title: found.title, artist: found.artist, cover: cover),
      );
    } catch (_) {
      return false;
    }
  }

  static final Set<String> _backfillSeen = {};

  /// Adds the cover to a song downloaded before VYRO wrote it into the file.
  /// Each path is tried once per session. The modification date is kept, so
  /// the library order does not jump around.
  static Future<bool> backfill(
    String path, {
    required String title,
    String? author,
    required String thumbnailUrl,
    CoverFetcher fetch = fetchCover,
  }) async {
    if (!_backfillSeen.add(path)) return false;
    try {
      final file = File(path);
      if (!await file.exists() || !await isTaggableAudio(file)) return false;
      if ((await readAudioTags(file))?.cover != null) return false;
      final cover = await fetch(thumbnailUrl);
      // Offline: nothing to add yet, try again another day.
      if (cover == null) return false;
      final modified = await file.lastModified();
      final written = await tag(
        file,
        title: title,
        author: author,
        thumbnailUrl: thumbnailUrl,
        fetch: (_) async => cover,
      );
      if (written) {
        try {
          await file.setLastModified(modified);
        } catch (_) {}
      }
      return written;
    } catch (_) {
      return false;
    }
  }
}
