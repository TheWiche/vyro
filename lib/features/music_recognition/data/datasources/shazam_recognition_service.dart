import '../../../../core/utils/friendly_error.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../../../../core/services/settings_service.dart';
import '../../../downloader/data/datasources/youtube_extractor.dart';
import '../models/recognized_track.dart';

/// Identifies recorded audio clips via RapidAPI ShazamAPI (or user-hosted proxy)
/// and guarantees a playable YouTube `watch?v=...` URL for Aura's downloader.
class ShazamRecognitionService {
  final http.Client _httpClient;
  final YoutubeExtractor _youtubeExtractor;
  final SettingsService _settings;

  ShazamRecognitionService({
    http.Client? httpClient,
    YoutubeExtractor? youtubeExtractor,
    SettingsService? settings,
  })  : _httpClient = httpClient ?? http.Client(),
        _youtubeExtractor = youtubeExtractor ?? YoutubeExtractor(),
        _settings = settings ?? SettingsService.instance;

  Future<RecognizedTrack> recognizeAudio(
    CapturedAudioClip clip, {
    ShazamApiProvider? providerOverride,
    String? apiKeyOverride,
    String? proxyUrlOverride,
    void Function(String statusLabel)? onStageChanged,
  }) async {
    if (clip.isEmpty || clip.isTooShort) {
      throw const RecognitionException(
        RecognitionErrorType.tooShort,
        'La grabación fue demasiado corta. Mantén escuchando al menos 3 segundos.',
      );
    }

    if (clip.isSilent) {
      throw const RecognitionException(
        RecognitionErrorType.silentAudio,
        'No se detectó sonido suficiente. Acerca el micrófono a la fuente de música.',
      );
    }

    final provider = providerOverride ?? _settings.getShazamProvider();
    final apiKey = (apiKeyOverride ?? _settings.getEffectiveShazamApiKey())?.trim();
    final proxyUrl = (proxyUrlOverride ?? _settings.getShazamProxyUrl())?.trim();

    if (provider == ShazamApiProvider.customProxy) {
      if (proxyUrl == null || !proxyUrl.startsWith('http')) {
        throw const RecognitionException(
          RecognitionErrorType.missingApiKey,
          'Configura la URL de tu servidor proxy en Ajustes para identificar canciones.',
        );
      }
    } else if (apiKey == null || apiKey.isEmpty) {
      throw const RecognitionException(
        RecognitionErrorType.missingApiKey,
        'Falta tu API Key de RapidAPI (ShazamAPI). Configúrala para comenzar a identificar canciones.',
      );
    }

    onStageChanged?.call('Identificando canción...');

    final Map<String, dynamic> decodedJson;
    try {
      decodedJson = switch (provider) {
        ShazamApiProvider.rapidApiShazamFree =>
          await _callRapidApiShazamFree(clip, apiKey!),
        ShazamApiProvider.rapidApiShazam =>
          await _callRapidApiShazamDetect(clip, apiKey!),
        ShazamApiProvider.rapidApiShazamCore =>
          await _callRapidApiShazamCore(clip, apiKey!),
        ShazamApiProvider.customProxy =>
          await _callCustomProxy(clip, proxyUrl!, apiKey),
      };
    } on RecognitionException {
      rethrow;
    } on SocketException {
      throw const RecognitionException(
        RecognitionErrorType.networkError,
        'Sin conexión a internet. Verifica tu red e inténtalo de nuevo.',
      );
    } on TimeoutException {
      throw const RecognitionException(
        RecognitionErrorType.networkError,
        'La conexión tardó demasiado. Inténtalo de nuevo.',
      );
    } catch (e) {
      final lower = e.toString().toLowerCase();
      if (lower.contains('socket') ||
          lower.contains('host lookup') ||
          lower.contains('network')) {
        throw const RecognitionException(
          RecognitionErrorType.networkError,
          'Sin conexión a internet. Verifica tu red e inténtalo de nuevo.',
        );
      }
      throw RecognitionException(
        RecognitionErrorType.unknown,
        friendlyError(e, fallback: 'No se pudo analizar el audio.'),
      );
    }

    await _settings.incrementRecognitionUsage();

    final parsed = parseShazamResponse(decodedJson);
    if (parsed == null) {
      throw const RecognitionException(
        RecognitionErrorType.noMatch,
        'No se pudo identificar la canción, intenta acercar el micrófono.',
      );
    }
    var track = parsed;

    if (!track.hasYoutubeUrl) {
      onStageChanged?.call('Buscando enlace en YouTube...');
      try {
        final ytMatch = await _youtubeExtractor.searchTrackOnYoutube(
          track.artist,
          track.title,
        );
        if (ytMatch != null) {
          track = track.copyWith(
            youtubeUrl: ytMatch.url,
            youtubeVideoTitle: ytMatch.title,
            source: 'youtube_search',
          );
        }
      } catch (_) {
        // Keep track metadata even if YouTube search temporarily fails.
      }
    } else {
      track = track.copyWith(
        youtubeUrl: YoutubeExtractor.cleanUrl(track.youtubeUrl!),
        source: 'shazam_direct',
      );
    }

    return track;
  }

  Future<Map<String, dynamic>> _callRapidApiShazamFree(
    CapturedAudioClip clip,
    String apiKey,
  ) async {
    final wavBytes = clip.toWavBytes(maxPcmBytes: 480000);
    final uri = Uri.parse(
      'https://shazam-api-free.p.rapidapi.com/shazam/recognize/',
    );

    final request = http.MultipartRequest('POST', uri)
      ..headers['x-rapidapi-key'] = apiKey
      ..headers['x-rapidapi-host'] = 'shazam-api-free.p.rapidapi.com'
      ..files.add(
        http.MultipartFile.fromBytes(
          'upload_file',
          wavBytes,
          filename: 'clip.wav',
        ),
      );

    final streamed =
        await _httpClient.send(request).timeout(const Duration(seconds: 22));
    final response = await http.Response.fromStream(streamed);
    return _decodeAndValidateResponse(response);
  }

  Future<Map<String, dynamic>> _callRapidApiShazamDetect(
    CapturedAudioClip clip,
    String apiKey,
  ) async {
    final pcmPayload = clip.trimmedPcmForShazam(maxBytes: 480000);
    final base64Audio = base64Encode(pcmPayload);

    final uri = Uri.parse(
      'https://shazam.p.rapidapi.com/songs/v2/detect?timezone=America/New_York&locale=es-ES',
    );
    final response = await _httpClient
        .post(
          uri,
          headers: {
            'content-type': 'text/plain',
            'x-rapidapi-key': apiKey,
            'x-rapidapi-host': 'shazam.p.rapidapi.com',
          },
          body: base64Audio,
        )
        .timeout(const Duration(seconds: 20));

    return _decodeAndValidateResponse(response);
  }

  Future<Map<String, dynamic>> _callRapidApiShazamCore(
    CapturedAudioClip clip,
    String apiKey,
  ) async {
    final wavBytes = clip.toWavBytes(maxPcmBytes: 600000);
    final uri = Uri.parse(
      'https://shazam-core.p.rapidapi.com/v1/tracks/recognize',
    );

    final request = http.MultipartRequest('POST', uri)
      ..headers['x-rapidapi-key'] = apiKey
      ..headers['x-rapidapi-host'] = 'shazam-core.p.rapidapi.com'
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          wavBytes,
          filename: 'clip.wav',
        ),
      );

    final streamed =
        await _httpClient.send(request).timeout(const Duration(seconds: 22));
    final response = await http.Response.fromStream(streamed);
    return _decodeAndValidateResponse(response);
  }

  Future<Map<String, dynamic>> _callCustomProxy(
    CapturedAudioClip clip,
    String proxyUrl,
    String? apiKey,
  ) async {
    final wavBytes = clip.toWavBytes(maxPcmBytes: 480000);
    final uri = Uri.parse(proxyUrl);

    final request = http.MultipartRequest('POST', uri)
      ..files.add(
        http.MultipartFile.fromBytes(
          'audio',
          wavBytes,
          filename: 'clip.wav',
        ),
      );
    if (apiKey != null && apiKey.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $apiKey';
    }

    final streamed =
        await _httpClient.send(request).timeout(const Duration(seconds: 22));
    final response = await http.Response.fromStream(streamed);
    return _decodeAndValidateResponse(response);
  }

  Map<String, dynamic> _decodeAndValidateResponse(http.Response response) {
    final status = response.statusCode;

    if (status == 401 || status == 403) {
      throw const RecognitionException(
        RecognitionErrorType.invalidApiKey,
        'API Key inválida o sin suscripción activa en RapidAPI.',
      );
    }

    if (status == 429) {
      throw const RecognitionException(
        RecognitionErrorType.quotaExceeded,
        'Se alcanzó el límite mensual/diario gratuito de peticiones en RapidAPI.',
      );
    }

    if (status < 200 || status >= 300) {
      throw RecognitionException(
        RecognitionErrorType.unknown,
        'El servicio de reconocimiento respondió con error HTTP $status.',
      );
    }

    if (response.body.trim().isEmpty) {
      throw const RecognitionException(
        RecognitionErrorType.noMatch,
        'No se pudo identificar la canción, intenta acercar el micrófono.',
      );
    }

    final dynamic decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const RecognitionException(
        RecognitionErrorType.noMatch,
        'Respuesta inesperada del servicio de reconocimiento.',
      );
    }
    return decoded;
  }

  /// Parses JSON from ShazamAPI (`shazam.p.rapidapi.com`), `shazam-core`, or custom proxies.
  static RecognizedTrack? parseShazamResponse(Map<String, dynamic> json) {
    // 1. Custom proxy flat shape: { "title": "...", "artist": "...", "youtubeUrl": "..." }
    if (json['track'] == null &&
        json['result'] == null &&
        json['title'] is String &&
        (json['artist'] is String || json['subtitle'] is String)) {
      final title = (json['title'] as String).trim();
      final artist = ((json['artist'] ?? json['subtitle']) as String).trim();
      if (title.isEmpty) return null;
      final yt = _extractValidYoutubeWatchUrl(json['youtubeUrl'] as String?);
      return RecognizedTrack(
        title: title,
        artist: artist.isNotEmpty ? artist : 'Artista desconocido',
        album: json['album'] as String?,
        coverArtUrl: json['coverArtUrl'] as String?,
        youtubeUrl: yt,
        shazamUrl: json['shazamUrl'] as String?,
        genre: json['genre'] as String?,
        recognizedAt: DateTime.now(),
      );
    }

    // 2. Standard Shazam / Shazam-Core / Shazam-API-Free shapes
    dynamic rawTrack = json['track'];
    if (rawTrack == null && json['result'] is Map<String, dynamic>) {
      final resultObj = json['result'] as Map<String, dynamic>;
      rawTrack = resultObj['track'] ??
          (resultObj['title'] != null ? resultObj : null);
    }
    if (rawTrack == null && json['data'] is Map<String, dynamic>) {
      final dataObj = json['data'] as Map<String, dynamic>;
      rawTrack = dataObj['track'] ??
          (dataObj['title'] != null ? dataObj : null);
    }
    if (rawTrack == null && json['matches'] is List) {
      final matches = json['matches'] as List;
      if (matches.isNotEmpty && matches.first is Map<String, dynamic>) {
        final firstMatch = matches.first as Map<String, dynamic>;
        rawTrack = firstMatch['track'] ??
            (firstMatch['title'] != null ? firstMatch : null);
      }
    }
    if (rawTrack == null && json['results'] is List) {
      final results = json['results'] as List;
      if (results.isNotEmpty && results.first is Map<String, dynamic>) {
        final firstRes = results.first as Map<String, dynamic>;
        rawTrack = firstRes['track'] ??
            (firstRes['title'] != null ? firstRes : null);
      }
    }
    if (rawTrack is! Map<String, dynamic>) {
      return null;
    }

    final title = (rawTrack['title'] as String?)?.trim() ?? '';
    final artist = (rawTrack['subtitle'] as String?)?.trim() ?? '';
    if (title.isEmpty) return null;

    // Cover art extraction
    String? coverUrl;
    final images = rawTrack['images'];
    if (images is Map<String, dynamic>) {
      coverUrl = (images['coverarthq'] as String?) ??
          (images['coverart'] as String?) ??
          (images['background'] as String?);
    }
    final share = rawTrack['share'];
    String? shazamUrl;
    if (share is Map<String, dynamic>) {
      coverUrl ??= share['image'] as String?;
      shazamUrl = share['href'] as String?;
    }

    // Genre & Album from sections metadata
    String? genre;
    final genres = rawTrack['genres'];
    if (genres is Map<String, dynamic>) {
      genre = genres['primary'] as String?;
    }

    String? album;
    String? directYoutubeUrl;
    String? youtubeCaption;

    final ytNode = rawTrack['youtubeurl'];
    if (ytNode is Map<String, dynamic>) {
      youtubeCaption = ytNode['caption'] as String?;
      final actions = ytNode['actions'];
      if (actions is List) {
        for (final action in actions) {
          if (action is Map<String, dynamic>) {
            final uri = action['uri'] as String?;
            final valid = _extractValidYoutubeWatchUrl(uri);
            if (valid != null) {
              directYoutubeUrl = valid;
              break;
            }
          }
        }
      }
    }

    final sections = rawTrack['sections'];
    if (sections is List) {
      for (final sec in sections) {
        if (sec is! Map<String, dynamic>) continue;
        if (sec['type'] == 'VIDEO' && directYoutubeUrl == null) {
          final valid = _extractValidYoutubeWatchUrl(sec['youtubeurl'] as String?);
          if (valid != null) {
            directYoutubeUrl = valid;
          }
        }
        final metadata = sec['metadata'];
        if (metadata is List && album == null) {
          for (final entry in metadata) {
            if (entry is Map<String, dynamic> &&
                (entry['title'] as String?)?.toLowerCase() == 'album') {
              album = (entry['text'] as String?)?.trim();
              break;
            }
          }
        }
      }
    }

    // Check `hub.providers` or `providers` only for direct watch links (skip search links).
    if (directYoutubeUrl == null) {
      final providers = rawTrack['providers'];
      if (providers is List) {
        for (final p in providers) {
          if (p is Map<String, dynamic>) {
            final valid = _extractValidYoutubeWatchUrl(p['uri'] as String?);
            if (valid != null) {
              directYoutubeUrl = valid;
              break;
            }
          }
        }
      }
    }

    return RecognizedTrack(
      title: title,
      artist: artist.isNotEmpty ? artist : 'Artista desconocido',
      album: album,
      coverArtUrl: coverUrl,
      youtubeUrl: directYoutubeUrl,
      youtubeVideoTitle: youtubeCaption,
      shazamUrl: shazamUrl ?? (rawTrack['url'] as String?),
      genre: genre,
      recognizedAt: DateTime.now(),
    );
  }

  static String? _extractValidYoutubeWatchUrl(String? rawUri) {
    if (rawUri == null || rawUri.trim().isEmpty) return null;
    final id = YoutubeExtractor.extractVideoId(rawUri);
    if (id == null || id.length != 11) return null;
    return 'https://www.youtube.com/watch?v=$id';
  }
}
