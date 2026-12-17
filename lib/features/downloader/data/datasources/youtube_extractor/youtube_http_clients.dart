import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide VideoQuality;

/// Mobile browser User-Agent used solely for oEmbed / public web endpoints.
const String kMobileUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8 Pro Build/UQ1A.240105.004) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

const String kYoutubeVisionOsUserAgent =
    'com.google.visionos.youtube/1.04(RealityDevice17,1; U; CPU visionOS 26_6_0 like Mac OS X; en)';
const String kYoutubeAndroidUserAgent =
    'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip';
const String kYoutubeKidsUserAgent =
    'com.google.android.apps.youtube.kids/9.10.0 (Linux; U; Android 11) gzip';
const String _kYoutubeIosUa =
    'com.google.ios.youtube/21.02.3 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';

/// Primary Innertube player client (visionOS over GAPIS) returning direct
/// un-gated adaptive audio/video URLs up to 4K without PO-Token 25% cutoffs.
const YoutubeApiClient kYoutubeVisionOsClient = YoutubeApiClient(
  {
    'context': {
      'client': {
        'clientName': 'VISIONOS',
        'clientVersion': '1.04',
        'clientScreen': 'WATCH',
        'platform': 'MOBILE',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'osName': 'visionOS',
        'osVersion': '26.6.0.23O770',
        'hl': 'en',
        'gl': 'US',
        'utcOffsetMinutes': 0,
      },
    },
    'contentCheckOk': true,
    'racyCheckOk': true,
  },
  'https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false',
  headers: {'X-Goog-Api-Format-Version': '2'},
);

/// YouTube Kids player. VisionOS refuses videos made for children, and this
/// client is the one that hands out their complete audio without a PO Token.
const YoutubeApiClient kYoutubeKidsClient = YoutubeApiClient({
  'context': {
    'client': {
      'clientName': 'ANDROID_KIDS',
      'clientVersion': '9.10.0',
      'androidSdkVersion': 30,
      'userAgent': kYoutubeKidsUserAgent,
      'osName': 'Android',
      'osVersion': '11',
      'hl': 'en',
      'gl': 'US',
      'utcOffsetMinutes': 0,
    },
  },
  'contentCheckOk': true,
  'racyCheckOk': true,
}, 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false');

String _randomIdChars(int length) {
  const alphabet =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_';
  final rng = Random.secure();
  return List.generate(
    length,
    (_) => alphabet[rng.nextInt(alphabet.length)],
  ).join();
}

/// HTTP client for general/oEmbed requests.
class MobileHttpClient extends http.BaseClient {
  final http.Client _inner;

  MobileHttpClient([http.Client? inner]) : _inner = inner ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['user-agent'] = kMobileUserAgent;
    request.headers['accept-language'] = 'es-419,es;q=0.9,en-US;q=0.8,en;q=0.7';
    return _inner.send(request);
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}

/// YoutubeHttpClient tailored for `youtube_explode_dart`:
/// 1. Preserves each Innertube client's native User-Agent instead of injecting
///    conflicting Chrome `sec-ch-ua` headers onto Android/iOS/googlevideo URLs.
/// 2. Overrides `getStream` with safe 4 MB chunked Range transfers (`c=ANDROID`
///    and `c=ANDROID_VR`), per-request timeouts, and a strictly bounded 403
///    manifest refresh (fixing infinite hang loops at ~10 MB / 26%).
class AuraYoutubeHttpClient extends YoutubeHttpClient {
  final http.Client _rawClient;
  bool _isClosed = false;
  String? _visionOsVisitorData;
  final Map<String, String> _cpnByVideoId = {};

  AuraYoutubeHttpClient([super.client]) : _rawClient = client ?? http.Client();

  @override
  Map<String, String> get headers => const {
    'accept-language': 'en-US,en;q=0.9',
  };

  Future<String?> _ensureVisionOsVisitorData() async {
    if (_visionOsVisitorData != null) return _visionOsVisitorData;
    try {
      final res = await _rawClient
          .post(
            Uri.parse(
              'https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false',
            ),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': kYoutubeVisionOsUserAgent,
              'X-Goog-Api-Format-Version': '2',
            },
            body: jsonEncode({
              'context': kYoutubeVisionOsClient.payload['context'],
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final vd = decoded['responseContext']?['visitorData'] as String?;
          if (vd != null && vd.isNotEmpty) {
            _visionOsVisitorData = vd;
          }
        }
      }
    } catch (_) {}
    return _visionOsVisitorData;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_isClosed || closed) throw HttpClientClosedException();

    final uri = request.url;

    // Shape VISIONOS player requests to match GAPIS requirements (t, id, cpn, visitorData).
    if (uri.host == 'youtubei.googleapis.com' &&
        uri.path.contains('/youtubei/v1/player') &&
        request is http.Request) {
      try {
        final bodyMap = jsonDecode(request.body) as Map<String, dynamic>;
        final clientMap =
            (bodyMap['context'] as Map<String, dynamic>)['client']
                as Map<String, dynamic>;
        if (clientMap['clientName'] == 'VISIONOS') {
          final vd = await _ensureVisionOsVisitorData();
          if (vd != null && vd.isNotEmpty) {
            clientMap['visitorData'] = vd;
          }
          final videoId = bodyMap['videoId'] as String? ?? '';
          final cpn = _randomIdChars(16);
          if (videoId.isNotEmpty) {
            _cpnByVideoId[videoId] = cpn;
          }
          bodyMap['cpn'] = cpn;

          final gapiUri = Uri.parse(
            'https://youtubei.googleapis.com/youtubei/v1/player'
            '?prettyPrint=false&t=${_randomIdChars(12)}&id=$videoId',
          );
          final rebuilt = http.Request(request.method, gapiUri);
          rebuilt.body = jsonEncode(bodyMap);
          rebuilt.headers['Content-Type'] = 'application/json';
          rebuilt.headers['User-Agent'] = kYoutubeVisionOsUserAgent;
          rebuilt.headers['X-Goog-Api-Format-Version'] = '2';
          return _rawClient.send(rebuilt);
        }
      } catch (_) {}
    }

    if (uri.path.contains('/youtubei/v1/player') &&
        request is http.Request &&
        request.body.contains('"ANDROID_KIDS"')) {
      try {
        final bodyMap = jsonDecode(request.body) as Map<String, dynamic>;
        final clientMap =
            (bodyMap['context'] as Map<String, dynamic>)['client']
                as Map<String, dynamic>;
        final vd = await _ensureVisionOsVisitorData();
        if (vd != null) clientMap['visitorData'] = vd;
        request.body = jsonEncode(bodyMap);
        request.headers['user-agent'] = kYoutubeKidsUserAgent;
      } catch (_) {}
      return _rawClient.send(request);
    }

    if (uri.host.contains('googlevideo.com')) {
      final c = uri.queryParameters['c'] ?? '';
      if (request.method.toUpperCase() == 'HEAD') {
        final ranged =
            (c == 'VISIONOS' || c == 'IOS') &&
                !uri.queryParameters.containsKey('range')
            ? uri.replace(
                queryParameters: {...uri.queryParameters, 'range': '0-1'},
              )
            : uri;
        final rebuilt = http.Request('HEAD', ranged)
          ..persistentConnection = false;
        if (c == 'VISIONOS') {
          rebuilt.headers['user-agent'] = kYoutubeVisionOsUserAgent;
        } else if (c.startsWith('ANDROID')) {
          rebuilt.headers['user-agent'] = _androidUaFor(c);
        } else if (c == 'IOS') {
          rebuilt.headers['user-agent'] = _kYoutubeIosUa;
        }
        return _rawClient.send(rebuilt);
      }

      if (c == 'VISIONOS') {
        request.headers['user-agent'] = kYoutubeVisionOsUserAgent;
      } else if (c.startsWith('ANDROID')) {
        request.headers['user-agent'] = _androidUaFor(c);
      } else if (c == 'IOS') {
        request.headers['user-agent'] = _kYoutubeIosUa;
      }
      request.headers.remove('sec-ch-ua');
      request.headers.remove('sec-ch-ua-mobile');
      request.headers.remove('sec-ch-ua-platform');
      request.headers.remove('cookie');
    } else if (!uri.path.contains('/youtubei/') &&
        !request.headers.containsKey('user-agent')) {
      request.headers['user-agent'] = kMobileUserAgent;
    }

    return _rawClient.send(request);
  }

  static String _androidUaFor(String c) =>
      c == 'ANDROID_KIDS' ? kYoutubeKidsUserAgent : kYoutubeAndroidUserAgent;

  @override
  Stream<List<int>> getStream(
    StreamInfo streamInfo, {
    Map<String, String> headers = const {},
    bool validate = true,
    int start = 0,
    int errorCount = 0,
    required StreamClient streamClient,
  }) {
    if (streamInfo.fragments.isNotEmpty ||
        streamInfo is HlsMuxedStreamInfo ||
        streamInfo is HlsAudioStreamInfo ||
        streamInfo is HlsVideoStreamInfo) {
      return super.getStream(
        streamInfo,
        headers: headers,
        validate: validate,
        start: start,
        errorCount: errorCount,
        streamClient: streamClient,
      );
    }

    return _streamChunkedSafe(
      streamInfo,
      streamClient: streamClient,
      start: start,
    );
  }

  Stream<List<int>> _streamChunkedSafe(
    StreamInfo initialInfo, {
    required StreamClient streamClient,
    int start = 0,
  }) async* {
    const int chunkSize =
        4 * 1024 * 1024; // 4 MB chunks avoid CDN stalls & limits
    const int maxManifestRefreshes = 2;
    const int maxTransientErrors = 3;

    var currentInfo = initialInfo;
    var url = initialInfo.url;
    final totalBytes = initialInfo.size.totalBytes;
    var bytesCount = start;
    int manifestRefreshes = 0;
    int transientErrors = 0;

    while (!_isClosed &&
        !closed &&
        (totalBytes <= 0 || bytesCount < totalBytes)) {
      final from = bytesCount;
      final to = totalBytes > 0
          ? ((from + chunkSize < totalBytes)
                ? (from + chunkSize - 1)
                : (totalBytes - 1))
          : (from + chunkSize - 1);

      http.StreamedResponse? response;
      try {
        final c = url.queryParameters['c'] ?? '';
        final usesRangeHeader = c.startsWith('ANDROID');
        final cpn = c == 'VISIONOS'
            ? _cpnByVideoId[currentInfo.videoId.value]
            : null;

        final Uri reqUri = usesRangeHeader
            ? url
            : url.replace(
                queryParameters: {
                  ...url.queryParameters,
                  if (cpn != null && !url.queryParameters.containsKey('cpn'))
                    'cpn': cpn,
                  'range': '$from-$to',
                },
              );

        final req = http.Request('GET', reqUri);
        if (usesRangeHeader) {
          req.headers['Range'] = 'bytes=$from-$to';
          req.headers['user-agent'] = _androidUaFor(c);
        } else if (c == 'VISIONOS') {
          req.headers['user-agent'] = kYoutubeVisionOsUserAgent;
        } else if (c == 'IOS') {
          req.headers['user-agent'] = _kYoutubeIosUa;
        }

        response = await _rawClient
            .send(req)
            .timeout(const Duration(seconds: 20));

        if (response.statusCode >= 200 && response.statusCode < 300) {
          int chunkBytesReceived = 0;
          await for (final chunk in response.stream.timeout(
            const Duration(seconds: 25),
          )) {
            if (_isClosed || closed) break;
            bytesCount += chunk.length;
            chunkBytesReceived += chunk.length;
            yield chunk;
          }
          transientErrors = 0;

          if (totalBytes <= 0) {
            break;
          }
          if (chunkBytesReceived == 0 && bytesCount < totalBytes) {
            throw const SocketException('Empty stream chunk before EOF');
          }
          continue;
        }

        final statusCode = response.statusCode;
        await response.stream.drain<void>().catchError((_) {});

        if (statusCode == 403 || statusCode == 410) {
          manifestRefreshes++;
          if (manifestRefreshes > maxManifestRefreshes) {
            throw Exception(
              'YouTube bloqueó el acceso a este flujo (HTTP $statusCode). '
              'Prueba otra calidad o formato.',
            );
          }

          _visionOsVisitorData = null;
          final refreshed = await _refreshStreamInfo(
            streamClient,
            currentInfo,
            attempt: manifestRefreshes,
          );
          if (refreshed == null) {
            throw Exception(
              'El enlace de descarga expiró (HTTP $statusCode) y no pudo renovarse.',
            );
          }
          currentInfo = refreshed;
          url = refreshed.url;
          continue;
        }

        if (statusCode == 429 || statusCode >= 500) {
          transientErrors++;
          if (transientErrors > maxTransientErrors) {
            throw Exception(
              'YouTube limitó temporalmente la descarga (HTTP $statusCode).',
            );
          }
          await Future.delayed(Duration(milliseconds: 500 * transientErrors));
          continue;
        }

        throw Exception('Error HTTP $statusCode al descargar flujo multimedia');
      } on HttpClientClosedException {
        break;
      } catch (e) {
        if (e.toString().contains('YouTube bloqueó') ||
            e.toString().contains('expiró') ||
            e.toString().contains('Error HTTP')) {
          rethrow;
        }
        transientErrors++;
        if (transientErrors > maxTransientErrors) {
          rethrow;
        }
        await Future.delayed(Duration(milliseconds: 450 * transientErrors));
      }
    }
  }

  Future<StreamInfo?> _refreshStreamInfo(
    StreamClient streamClient,
    StreamInfo target, {
    required int attempt,
  }) async {
    final clients = attempt == 1
        ? const [
            [kYoutubeVisionOsClient],
            [kYoutubeKidsClient],
            [YoutubeApiClient.androidSdkless],
          ]
        : const [
            [YoutubeApiClient.androidSdkless],
            [kYoutubeVisionOsClient],
            [YoutubeApiClient.tv],
          ];

    for (final clientList in clients) {
      try {
        final manifest = await streamClient
            .getManifest(
              target.videoId,
              ytClients: clientList,
              requireWatchPage: false,
            )
            .timeout(const Duration(seconds: 10));
        for (final s in manifest.streams) {
          if (s.tag == target.tag) return s;
        }
      } catch (_) {}
    }
    return null;
  }

  @override
  void close() {
    _isClosed = true;
    _rawClient.close();
    super.close();
  }
}
