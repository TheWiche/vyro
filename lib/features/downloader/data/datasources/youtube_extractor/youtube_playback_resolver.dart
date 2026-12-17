import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide VideoQuality;
import '../../../../../core/services/settings_service.dart';
import 'youtube_extractor_models.dart';
import 'youtube_http_clients.dart';

/// Signature of `YoutubeExtractor._getFastManifest`.
typedef ManifestFetcher =
    Future<ManifestFetchResult> Function(VideoId videoId, {bool requireMuxed});

/// Fast direct-Innertube audio resolution + in-memory playback URL cache.
class YoutubePlaybackResolver {
  YoutubePlaybackResolver._();

  static http.Client _fastDirectHttp = http.Client();
  static final Map<String, _CachedPlaybackEntry> _playbackUrlCache = {};
  static final Map<String, Future<PlaybackStreamInfo>> _inflightPlayback = {};
  static DateTime? _lastWarmupAt;
  static String? _visitorData;
  static Future<String?>? _visitorRequest;

  @visibleForTesting
  static set debugClient(http.Client client) => _fastDirectHttp = client;

  /// Opens the socket to YouTube and fetches the visitor id in advance, so the
  /// first track tap pays for neither.
  static void warmUpConnections() {
    final now = DateTime.now();
    if (_lastWarmupAt != null &&
        now.difference(_lastWarmupAt!) < const Duration(minutes: 2)) {
      return;
    }
    _lastWarmupAt = now;
    _ensureVisitorData();
  }

  /// Throws away everything tied to the current connection: resolved URLs
  /// (they are bound to the IP, so a WiFi/data switch kills them), the visitor
  /// id and the open sockets. A restart of the app used to be the only way.
  static void resetSession() {
    _playbackUrlCache.clear();
    _inflightPlayback.clear();
    _visitorData = null;
    _visitorRequest = null;
    _lastWarmupAt = null;
    _fastDirectHttp.close();
    _fastDirectHttp = http.Client();
  }

  static Future<String?> _ensureVisitorData() {
    final known = _visitorData;
    if (known != null) return Future<String?>.value(known);
    return _visitorRequest ??= () async {
      try {
        final response = await _fastDirectHttp
            .post(
              Uri.parse(
                'https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false',
              ),
              headers: _visionOsHeaders,
              body: jsonEncode({
                'context': kYoutubeVisionOsClient.payload['context'],
              }),
            )
            .timeout(const Duration(seconds: 4));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final value = data['responseContext']?['visitorData'];
          if (value is String && value.isNotEmpty) _visitorData = value;
        }
      } catch (_) {}
      _visitorRequest = null;
      return _visitorData;
    }();
  }

  static const Map<String, String> _visionOsHeaders = {
    'Content-Type': 'application/json',
    'User-Agent': kYoutubeVisionOsUserAgent,
    'X-Goog-Api-Format-Version': '2',
  };

  static String _randomId(int length) {
    const alphabet =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
  }

  /// Returns a valid in-memory cached stream if resolved within the last 90 minutes.
  static PlaybackStreamInfo? lookup(String vid, StreamingAudioQuality quality) {
    final key = '${vid}_${quality.name}';
    final cached = _playbackUrlCache[key];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.info;
    }
    _playbackUrlCache.remove(key);
    return null;
  }

  /// Forgets every cached URL of [vid] (all qualities), e.g. after the stream
  /// failed to open because the URL expired or was rejected.
  static void invalidate(String vid) {
    _playbackUrlCache.removeWhere((key, _) => key.startsWith('${vid}_'));
    _inflightPlayback.removeWhere((key, _) => key.startsWith('${vid}_'));
  }

  /// Joins an in-flight resolution or starts a new one, caching the result.
  static Future<PlaybackStreamInfo> resolveAndCache(
    String videoIdStr,
    StreamingAudioQuality quality,
    ManifestFetcher getFastManifest,
  ) {
    final cacheKey = '${videoIdStr}_${quality.name}';

    final inflight = _inflightPlayback[cacheKey];
    if (inflight != null) return inflight;

    final future =
        _resolveAudioStreamInternal(videoIdStr, quality, getFastManifest)
            .then((info) {
              if (_playbackUrlCache.length >= 120) {
                _playbackUrlCache.remove(_playbackUrlCache.keys.first);
              }
              _playbackUrlCache[cacheKey] = _CachedPlaybackEntry(
                info: info,
                expiresAt: DateTime.now().add(const Duration(minutes: 90)),
              );
              return info;
            })
            .whenComplete(() {
              _inflightPlayback.remove(cacheKey);
            });

    _inflightPlayback[cacheKey] = future;
    return future;
  }

  static Future<PlaybackStreamInfo> _resolveAudioStreamInternal(
    String videoIdStr,
    StreamingAudioQuality quality,
    ManifestFetcher getFastManifest,
  ) async {
    // VisionOS first; YouTube Kids for the children's videos it refuses.
    for (final client in const [kYoutubeVisionOsClient, kYoutubeKidsClient]) {
      final fast = await _fastDirectInnertubeAudio(videoIdStr, quality, client);
      if (fast != null) return fast;
    }

    final videoId = VideoId(videoIdStr);
    final manifestResult = await getFastManifest(videoId);
    var manifest = manifestResult.manifest;
    var client = manifestResult.client;

    if (manifest.audioOnly.isEmpty && manifest.muxed.isEmpty) {
      final fallbackResult = await getFastManifest(videoId, requireMuxed: true);
      manifest = fallbackResult.manifest;
      client = fallbackResult.client;
    }

    final audioStreams = manifest.audioOnly.toList();
    StreamInfo? selected;

    if (audioStreams.isNotEmpty) {
      audioStreams.sort(
        (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
      );
      final usable = audioStreams
          .where((s) => s.bitrate.bitsPerSecond > 0)
          .toList();
      final pool = usable.isNotEmpty ? usable : audioStreams;

      switch (quality) {
        case StreamingAudioQuality.low:
          final aboveFloor = pool
              .where((s) => s.bitrate.bitsPerSecond >= 44000)
              .toList();
          selected = (aboveFloor.isNotEmpty ? aboveFloor : pool).last;
          break;
        case StreamingAudioQuality.medium:
          selected = pool.reduce((best, item) {
            final bestDiff = (best.bitrate.bitsPerSecond - 132000).abs();
            final itemDiff = (item.bitrate.bitsPerSecond - 132000).abs();
            return itemDiff < bestDiff ? item : best;
          });
          break;
        case StreamingAudioQuality.high:
        case StreamingAudioQuality.auto:
          final aacHigh = pool
              .where(
                (s) =>
                    s.container.name.toLowerCase() == 'mp4' &&
                    s.bitrate.bitsPerSecond >= 110000,
              )
              .toList();
          selected = aacHigh.isNotEmpty ? aacHigh.first : pool.first;
          break;
      }
    } else if (manifest.muxed.isNotEmpty) {
      selected = manifest.muxed.sortByVideoQuality().last;
    }

    if (selected == null) {
      throw Exception('No se pudo obtener una URL de audio reproducible');
    }

    final ua =
        client.headers['User-Agent'] ??
        (client == kYoutubeVisionOsClient
            ? kYoutubeVisionOsUserAgent
            : client == kYoutubeKidsClient
            ? kYoutubeKidsUserAgent
            : kYoutubeAndroidUserAgent);

    return PlaybackStreamInfo(
      videoId: videoId.value,
      streamUrl: selected.url.toString(),
      userAgent: ua,
      sizeBytes: selected.size.totalBytes,
    );
  }

  static Future<PlaybackStreamInfo?> _fastDirectInnertubeAudio(
    String videoId,
    StreamingAudioQuality quality,
    YoutubeApiClient client,
  ) async {
    try {
      final userAgent = client == kYoutubeKidsClient
          ? kYoutubeKidsUserAgent
          : kYoutubeVisionOsUserAgent;
      final visitorData = await _ensureVisitorData();
      final context = Map<String, dynamic>.from(
        client.payload['context'] as Map,
      );
      context['client'] = {
        ...context['client'] as Map,
        'visitorData': ?visitorData,
      };
      final response = await _fastDirectHttp
          .post(
            Uri.parse(
              'https://youtubei.googleapis.com/youtubei/v1/player'
              '?prettyPrint=false&t=${_randomId(12)}&id=$videoId',
            ),
            headers: {..._visionOsHeaders, 'User-Agent': userAgent},
            body: jsonEncode({
              'context': context,
              'videoId': videoId,
              'cpn': _randomId(16),
              'contentCheckOk': true,
              'racyCheckOk': true,
            }),
          )
          .timeout(const Duration(seconds: 6));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final root = jsonDecode(response.body);
      if (root is! Map<String, dynamic>) return null;

      final playability = root['playabilityStatus'] as Map<String, dynamic>?;
      if (playability?['status'] != 'OK') return null;

      final streamingData = root['streamingData'] as Map<String, dynamic>?;
      final rawAdaptive = streamingData?['adaptiveFormats'];
      if (rawAdaptive is! List || rawAdaptive.isEmpty) return null;

      final candidates = <_FastAudioFormat>[];
      for (final item in rawAdaptive) {
        if (item is! Map<String, dynamic>) continue;
        final mime = (item['mimeType'] as String? ?? '').toLowerCase();
        if (!mime.startsWith('audio/')) continue;
        final url = (item['url'] as String?)?.trim();
        if (url == null || url.isEmpty) continue;
        final bitrate = (item['bitrate'] as num?)?.toInt() ?? 0;
        final itag = (item['itag'] as num?)?.toInt() ?? 0;
        final contentLength =
            int.tryParse((item['contentLength'] ?? '').toString()) ?? 0;
        final audioTrack = item['audioTrack'] as Map<String, dynamic>?;
        final isDefaultTrack =
            audioTrack == null || audioTrack['audioIsDefault'] == true;
        final audioChannels = (item['audioChannels'] as num?)?.toInt() ?? 2;
        final isDrc = item['isDrc'] == true;
        candidates.add(
          _FastAudioFormat(
            itag: itag,
            url: url,
            mimeType: mime,
            bitrate: bitrate,
            contentLength: contentLength,
            audioChannels: audioChannels,
            isDefaultTrack: isDefaultTrack,
            isDrc: isDrc,
            loudnessDb: (item['loudnessDb'] as num?)?.toDouble(),
          ),
        );
      }
      if (candidates.isEmpty) return null;

      final defaultPool = candidates.where((c) => c.isDefaultTrack).toList();
      final primaryPool = defaultPool.isNotEmpty ? defaultPool : candidates;
      final stereoPool = primaryPool
          .where((c) => c.audioChannels <= 2)
          .toList();
      final stereoOrPrimary = stereoPool.isNotEmpty ? stereoPool : primaryPool;
      final nonDrcPool = stereoOrPrimary.where((c) => !c.isDrc).toList();
      final pool = nonDrcPool.isNotEmpty ? nonDrcPool : stereoOrPrimary;
      pool.sort((a, b) => b.bitrate.compareTo(a.bitrate));

      _FastAudioFormat picked;
      switch (quality) {
        case StreamingAudioQuality.low:
          final aboveFloor = pool.where((s) => s.bitrate >= 44000).toList();
          picked = (aboveFloor.isNotEmpty ? aboveFloor : pool).last;
          break;
        case StreamingAudioQuality.medium:
          picked = pool.reduce((best, item) {
            final bestDiff = (best.bitrate - 128000).abs();
            final itemDiff = (item.bitrate - 128000).abs();
            return itemDiff < bestDiff ? item : best;
          });
          break;
        case StreamingAudioQuality.auto:
          final aac140 = pool.where(
            (s) => s.mimeType.startsWith('audio/mp4') && s.bitrate >= 96000,
          );
          if (aac140.isNotEmpty) {
            picked = aac140.first;
          } else {
            final opusFast = pool.where(
              (s) => s.mimeType.startsWith('audio/webm') && s.bitrate >= 90000,
            );
            picked = opusFast.isNotEmpty ? opusFast.first : pool.first;
          }
          break;
        case StreamingAudioQuality.high:
          picked = pool.first;
          break;
      }

      return PlaybackStreamInfo(
        videoId: videoId,
        streamUrl: picked.url,
        userAgent: userAgent,
        sizeBytes: picked.contentLength,
        loudnessDb: picked.loudnessDb,
      );
    } catch (_) {
      return null;
    }
  }
}

class _CachedPlaybackEntry {
  final PlaybackStreamInfo info;
  final DateTime expiresAt;
  const _CachedPlaybackEntry({required this.info, required this.expiresAt});
}

class _FastAudioFormat {
  final int itag;
  final String url;
  final String mimeType;
  final int bitrate;
  final int contentLength;
  final int audioChannels;
  final bool isDefaultTrack;
  final bool isDrc;
  final double? loudnessDb;

  const _FastAudioFormat({
    required this.itag,
    required this.url,
    required this.mimeType,
    required this.bitrate,
    required this.contentLength,
    required this.audioChannels,
    required this.isDefaultTrack,
    required this.isDrc,
    this.loudnessDb,
  });
}
