import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide VideoQuality;
import '../../../../core/services/native_platform_service.dart';
import '../../../../core/services/settings_service.dart';
import '../models/download_task.dart';
import '../models/media_metadata.dart';
import '../models/playlist_preview.dart';
import 'youtube_extractor/youtube_error_mapper.dart';
import 'youtube_extractor/youtube_extractor_models.dart';
import 'youtube_extractor/youtube_http_clients.dart';
import 'youtube_extractor/youtube_manifest_options.dart';
import 'youtube_extractor/youtube_playback_resolver.dart';
import 'youtube_extractor/youtube_playlist_streamer.dart';
import 'youtube_extractor/youtube_search_helpers.dart';
import 'youtube_extractor/youtube_stream_selection.dart';

export 'youtube_extractor/youtube_extractor_models.dart'
    show ResolvedStream, PlaybackStreamInfo, YoutubeSearchMatch;
export 'youtube_extractor/youtube_http_clients.dart'
    show
        kMobileUserAgent,
        kYoutubeVisionOsClient,
        MobileHttpClient,
        AuraYoutubeHttpClient;

class YoutubeExtractor {
  final YoutubeExplode _yt;
  final http.Client _httpClient;

  YoutubeExtractor({YoutubeExplode? yt, http.Client? httpClient})
    : _httpClient = httpClient ?? MobileHttpClient(),
      _yt = yt ?? YoutubeExplode(httpClient: AuraYoutubeHttpClient());

  /// Extracts the 11-character YouTube video ID from any recognized URL format,
  /// including youtu.be short links, /shorts/, /embed/, and ?si= tracking params.
  static String? extractVideoId(String rawUrl) {
    final url = rawUrl.trim();
    final regex = RegExp(
      r'(?:youtube\.com\/(?:watch\?(?:.*&)?v=|embed\/|shorts\/|live\/|v\/)|youtu\.be\/)([a-zA-Z0-9_-]{11})',
      caseSensitive: false,
    );
    final match = regex.firstMatch(url);
    return match?.group(1);
  }

  /// Extracts a YouTube playlist ID from `list=...` query parameter if present.
  static String? extractPlaylistId(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final uriMatch = RegExp(
      r'https?:\/\/[^\s]+',
      caseSensitive: false,
    ).firstMatch(trimmed)?.group(0);
    final candidate = uriMatch ?? trimmed;
    final uri = Uri.tryParse(candidate);
    final listParam = uri?.queryParameters['list']?.trim();
    if (listParam != null && listParam.isNotEmpty) {
      return listParam;
    }
    final regex = RegExp(r'[?&]list=([a-zA-Z0-9_-]+)', caseSensitive: false);
    return regex.firstMatch(trimmed)?.group(1);
  }

  static bool isPlaylistUrl(String rawUrl) => extractPlaylistId(rawUrl) != null;

  static bool hasBothVideoAndPlaylist(String rawUrl) {
    final vid = extractVideoId(rawUrl);
    final list = extractPlaylistId(rawUrl);
    return vid != null && vid.length == 11 && list != null && list.isNotEmpty;
  }

  /// Cleans and returns a canonical YouTube watch URL without tracking garbage.
  static String cleanUrl(String rawUrl) {
    final videoId = extractVideoId(rawUrl);
    if (videoId != null && videoId.length == 11) {
      return 'https://www.youtube.com/watch?v=$videoId';
    }
    final listId = extractPlaylistId(rawUrl);
    if (listId != null && listId.isNotEmpty) {
      return 'https://www.youtube.com/playlist?list=$listId';
    }
    return rawUrl.trim();
  }

  /// Check if the URL is a recognized YouTube URL (video or playlist)
  static bool isYoutubeUrl(String url) {
    if (extractVideoId(url) != null || extractPlaylistId(url) != null) {
      return true;
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host.contains('youtube.com') ||
        host.contains('youtu.be') ||
        host.contains('music.youtube.com');
  }

  /// Awaits complete metadata and stream options (compatible with existing callers/tests).
  Future<MediaMetadata> fetchMetadata(String url) {
    return fetchMetadataProgressive(url, onProgress: (_) {});
  }

  /// Progressive multi-stage extraction:
  /// - Stage 0 (`instant`, 0 ms): Video ID, canonical URL & immediate HQ thumbnail.
  /// - Stage 1A (`basicInfo`, ~250-400 ms): oEmbed title, author, thumbnail.
  /// - Stage 1B (`streamsReady`, ~300-600 ms in parallel): Innertube `androidVr`
  ///   manifest with full resolutions (up to 4K60), codecs & audio bitrates.
  /// - Stage 2 (`enriching` -> `complete`): duration + complementary fallback merge.
  Future<MediaMetadata> fetchMetadataProgressive(
    String url, {
    required void Function(MediaMetadata partial) onProgress,
  }) async {
    try {
      final videoIdStr = extractVideoId(url) ?? url.trim();
      final videoId = VideoId(videoIdStr);
      final canonicalUrl = cleanUrl(url);
      final defaultThumb =
          'https://i.ytimg.com/vi/${videoId.value}/hqdefault.jpg';

      var snapshot = MediaMetadata(
        url: canonicalUrl,
        title: 'Cargando video de YouTube...',
        author: 'YouTube',
        thumbnailUrl: defaultThumb,
        platform: 'YouTube',
        availableQualities: const [VideoQuality.best],
        analysisStage: AnalysisStage.instant,
      );
      onProgress(snapshot);

      final sdkInt = await NativePlatformService.instance.getAndroidSdkInt();
      final allowAv1InMp4 = sdkInt >= 29;

      final oembedFuture = _fetchOembed(videoId.value)
          .then((data) {
            if (data == null) return false;
            final title = (data['title'] as String?)?.trim();
            final author = (data['author_name'] as String?)?.trim();
            final thumb = (data['thumbnail_url'] as String?)?.trim();

            final nextStage = snapshot.analysisStage.hasStreams
                ? snapshot.analysisStage
                : AnalysisStage.basicInfo;

            snapshot = snapshot.copyWith(
              title: (title != null && title.isNotEmpty)
                  ? title
                  : snapshot.title,
              author: (author != null && author.isNotEmpty)
                  ? author
                  : snapshot.author,
              thumbnailUrl: (thumb != null && thumb.isNotEmpty)
                  ? thumb
                  : snapshot.thumbnailUrl,
              analysisStage: nextStage,
            );
            onProgress(snapshot);
            return true;
          })
          .catchError((_) => false);

      final watchDetailsFuture = _yt.videos
          .get(videoId)
          .timeout(const Duration(seconds: 5))
          .then<Video?>((video) {
            final nextStage = snapshot.analysisStage;
            snapshot = snapshot.copyWith(
              title:
                  video.title.isNotEmpty &&
                      snapshot.title == 'Cargando video de YouTube...'
                  ? video.title
                  : (video.title.isNotEmpty &&
                            !snapshot.analysisStage.hasBasicInfo
                        ? video.title
                        : snapshot.title),
              author: video.author.isNotEmpty ? video.author : snapshot.author,
              duration: video.duration ?? snapshot.duration,
              analysisStage: nextStage,
            );
            onProgress(snapshot);
            return video;
          })
          .catchError((_) => null);

      final manifestResult = await _getFastManifest(videoId);
      final manifest = manifestResult.manifest;

      var parsed = buildOptionsFromManifest(
        manifest,
        allowAv1InMp4: allowAv1InMp4,
      );

      if (snapshot.title == 'Cargando video de YouTube...') {
        await oembedFuture.timeout(
          const Duration(milliseconds: 250),
          onTimeout: () => false,
        );
      }

      final resolvedTitle = snapshot.title == 'Cargando video de YouTube...'
          ? 'Video de YouTube (${videoId.value})'
          : snapshot.title;

      snapshot = snapshot.copyWith(
        title: resolvedTitle,
        availableQualities: parsed.availableQualities,
        videoOptions: parsed.videoOptions,
        audioOptions: parsed.audioOptions,
        audioSizeBytes: parsed.defaultAudioSizeBytes,
        videoSizeBytes: parsed.defaultVideoSizeBytes,
        analysisStage: AnalysisStage.streamsReady,
      );
      onProgress(snapshot);

      final needsFallbackMerge =
          parsed.videoOptions.every((v) => v.height <= 360) ||
          parsed.audioOptions.length <= 1;

      if (needsFallbackMerge &&
          manifestResult.client != YoutubeApiClient.androidSdkless) {
        snapshot = snapshot.copyWith(analysisStage: AnalysisStage.enriching);
        onProgress(snapshot);

        try {
          final secondary = await _yt.videos.streamsClient
              .getManifest(
                videoId,
                ytClients: const [YoutubeApiClient.androidSdkless],
                requireWatchPage: false,
              )
              .timeout(const Duration(seconds: 6));
          final mergedStreams = <StreamInfo>[
            ...manifest.streams,
            ...secondary.streams,
          ];
          parsed = buildOptionsFromManifest(
            StreamManifest(mergedStreams),
            allowAv1InMp4: allowAv1InMp4,
          );
          snapshot = snapshot.copyWith(
            availableQualities: parsed.availableQualities,
            videoOptions: parsed.videoOptions,
            audioOptions: parsed.audioOptions,
            audioSizeBytes: parsed.defaultAudioSizeBytes,
            videoSizeBytes: parsed.defaultVideoSizeBytes,
          );
          onProgress(snapshot);
        } catch (_) {}
      }

      await Future.wait([oembedFuture, watchDetailsFuture]);

      final finalTitle = snapshot.title == 'Cargando video de YouTube...'
          ? 'Video de YouTube (${videoId.value})'
          : snapshot.title;

      snapshot = snapshot.copyWith(
        title: finalTitle,
        analysisStage: AnalysisStage.complete,
      );
      onProgress(snapshot);
      return snapshot;
    } on SocketException {
      throw Exception('Error de red: Comprueba tus datos móviles o Wi-Fi');
    } on VideoUnavailableException {
      throw Exception('El video no está disponible o es privado.');
    } on VideoUnplayableException {
      throw Exception(
        'El video tiene restricciones de edad o está bloqueado por YouTube',
      );
    } on TransientFailureException {
      throw Exception(
        'El video tiene restricciones de edad o está bloqueado por YouTube',
      );
    } on RequestLimitExceededException {
      throw Exception(
        'YouTube ha limitado las solicitudes temporalmente. '
        'Espera unos minutos e inténtalo de nuevo.',
      );
    } catch (e) {
      throw mapFriendlyYoutubeException(e);
    }
  }

  /// Resolves either a single stream (muxed video, WebM Opus, M4A/MP3 audio)
  /// or a dual adaptive pair (high-res videoOnly + compatible audioOnly) to mux natively.
  Future<ResolvedStream> resolveStream({
    required String url,
    required MediaType mediaType,
    VideoQuality quality = VideoQuality.best,
    String audioExtension = 'mp3',
    VideoFormatPreference preferredVideoFormat = VideoFormatPreference.auto,
    int? videoItag,
    int? audioItag,
    String? audioLanguage,
    bool forceMuxedFallback = false,
  }) async {
    try {
      final videoIdStr = extractVideoId(url) ?? url.trim();
      final videoId = VideoId(videoIdStr);
      final manifestResult = await _getFastManifest(
        videoId,
        requireMuxed: forceMuxedFallback,
      );
      var manifest = manifestResult.manifest;
      final sdkInt = await NativePlatformService.instance.getAndroidSdkInt();

      if (mediaType == MediaType.audio) {
        if (!forceMuxedFallback && manifest.audioOnly.isNotEmpty) {
          final selectedAudio = pickAudioStream(
            manifest,
            audioExtension: audioExtension,
            requestedItag: audioItag,
            audioLanguage: audioLanguage,
          );

          if (selectedAudio != null) {
            final isWebm =
                audioExtension.toLowerCase() == 'webm' ||
                selectedAudio.container.name.toLowerCase() == 'webm';

            final effectiveExt = isWebm
                ? 'webm'
                : (audioExtension.toLowerCase() == 'm4a' ? 'm4a' : 'mp3');

            return ResolvedStream(
              streamInfo: selectedAudio,
              stream: _yt.videos.streamsClient.get(selectedAudio),
              totalBytes: selectedAudio.size.totalBytes,
              containerTotalBytes: selectedAudio.size.totalBytes,
              extension: effectiveExt,
              requiresAudioExtraction: !isWebm,
              requiresVideoAudioMux: false,
            );
          }
        }

        // Fallback: ensure muxed itag 18 is present (visionOS doesn't emit muxed)
        if (manifest.muxed.isEmpty) {
          try {
            manifest = (await _getFastManifest(
              videoId,
              requireMuxed: true,
            )).manifest;
          } catch (_) {}
        }
        final muxedStreams = manifest.muxed.sortByVideoQuality();
        if (muxedStreams.isNotEmpty) {
          final selectedStream = muxedStreams.firstWhere(
            (s) => s.tag == 18,
            orElse: () => muxedStreams.last,
          );
          final audioStreams = manifest.audioOnly;
          final estimatedAudioBytes = audioStreams.isNotEmpty
              ? audioStreams.withHighestBitrate().size.totalBytes
              : (selectedStream.size.totalBytes * 0.18).round();

          return ResolvedStream(
            streamInfo: selectedStream,
            stream: _yt.videos.streamsClient.get(selectedStream),
            totalBytes: estimatedAudioBytes,
            containerTotalBytes: selectedStream.size.totalBytes,
            extension: audioExtension == 'webm' ? 'm4a' : audioExtension,
            requiresAudioExtraction: true,
            requiresVideoAudioMux: false,
          );
        }

        throw Exception('No se encontraron pistas de audio disponibles');
      }

      // ─── VIDEO RESOLUTION ────────────────────────────────────────────────
      if (videoItag != null) {
        final muxedMatch = manifest.muxed
            .where((s) => s.tag == videoItag)
            .toList();
        if (muxedMatch.isNotEmpty) {
          final m = muxedMatch.first;
          return ResolvedStream(
            streamInfo: m,
            stream: _yt.videos.streamsClient.get(m),
            totalBytes: m.size.totalBytes,
            containerTotalBytes: m.size.totalBytes,
            extension: 'mp4',
          );
        }

        final videoOnlyMatch = manifest.videoOnly
            .where((s) => s.tag == videoItag)
            .toList();
        if (videoOnlyMatch.isNotEmpty) {
          final v = videoOnlyMatch.first;
          return buildAdaptiveVideoPlan(
            _yt.videos.streamsClient,
            manifest,
            v,
            requestedAudioItag: audioItag,
            audioLanguage: audioLanguage,
          );
        }
      }

      if (!forceMuxedFallback && manifest.videoOnly.isNotEmpty) {
        final bestVideoOnly = pickVideoOnlyStream(
          manifest,
          quality: quality,
          preference: preferredVideoFormat,
          allowAv1InMp4: sdkInt >= 29,
        );

        if (bestVideoOnly != null) {
          final is360Mp4 =
              quality == VideoQuality.p360 &&
              preferredVideoFormat != VideoFormatPreference.webm &&
              manifest.muxed.any((m) => m.videoResolution.height == 360);
          if (!is360Mp4) {
            return buildAdaptiveVideoPlan(
              _yt.videos.streamsClient,
              manifest,
              bestVideoOnly,
              requestedAudioItag: audioItag,
              audioLanguage: audioLanguage,
            );
          }
        }
      }

      final muxedStreams = manifest.muxed.sortByVideoQuality();
      if (muxedStreams.isNotEmpty) {
        final targetHeight = quality.heightPixels;
        final selectedStream =
            (targetHeight == null || quality == VideoQuality.best)
            ? muxedStreams.first
            : muxedStreams.firstWhere(
                (s) => s.videoResolution.height <= targetHeight,
                orElse: () => muxedStreams.last,
              );

        return ResolvedStream(
          streamInfo: selectedStream,
          stream: _yt.videos.streamsClient.get(selectedStream),
          totalBytes: selectedStream.size.totalBytes,
          containerTotalBytes: selectedStream.size.totalBytes,
          extension: selectedStream.container.name.toLowerCase(),
        );
      }

      throw Exception('No se encontraron pistas de video disponibles');
    } on SocketException {
      throw Exception('Error de red: Comprueba tus datos móviles o Wi-Fi');
    } on VideoUnplayableException {
      throw Exception(
        'El video tiene restricciones de edad o está bloqueado por YouTube',
      );
    } on TransientFailureException {
      throw Exception(
        'El video tiene restricciones de edad o está bloqueado por YouTube',
      );
    } on RequestLimitExceededException {
      throw Exception(
        'YouTube ha limitado las solicitudes temporalmente. '
        'Espera unos minutos e inténtalo de nuevo.',
      );
    } catch (e) {
      final mapped = mapFriendlyYoutubeException(e);
      if (mapped == e) rethrow;
      throw mapped;
    }
  }

  Future<Map<String, dynamic>?> _fetchOembed(String videoId) async {
    try {
      final uri = Uri.parse(
        'https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=$videoId&format=json',
      );
      final res = await _httpClient
          .get(uri)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  Future<ManifestFetchResult> _getFastManifest(
    VideoId videoId, {
    bool requireMuxed = false,
  }) async {
    final clients = requireMuxed
        ? const [
            YoutubeApiClient.androidSdkless,
            YoutubeApiClient.androidVr,
            YoutubeApiClient.tv,
          ]
        : const [
            kYoutubeVisionOsClient,
            kYoutubeKidsClient,
            YoutubeApiClient.androidVr,
            YoutubeApiClient.androidSdkless,
            YoutubeApiClient.tv,
          ];
    for (final client in clients) {
      try {
        final manifest = await _yt.videos.streamsClient
            .getManifest(videoId, ytClients: [client], requireWatchPage: false)
            .timeout(const Duration(seconds: 9));
        if (requireMuxed && manifest.muxed.isEmpty) {
          continue;
        }
        if (manifest.streams.isNotEmpty) {
          return ManifestFetchResult(manifest: manifest, client: client);
        }
      } catch (e) {
        if (client == clients.last) rethrow;
      }
    }
    throw VideoUnavailableException('No streams available for $videoId');
  }

  static String normalizeSearchText(String input) =>
      normalizeYoutubeSearchText(input);

  static String extractCoreTrackTitle(String rawTitle) =>
      extractYoutubeCoreTrackTitle(rawTitle);

  static String extractPrimaryArtist(String rawArtist) =>
      extractYoutubePrimaryArtist(rawArtist);

  /// Searches YouTube for the best official audio/video match for [artist] and [title].
  Future<YoutubeSearchMatch?> searchTrackOnYoutube(
    String artist,
    String title, {
    Duration? duration,
  }) async {
    final cleanArtist = normalizeSearchText(artist);
    final cleanTitle = normalizeSearchText(title);
    if (cleanTitle.isEmpty && cleanArtist.isEmpty) return null;

    final primaryArtist = extractPrimaryArtist(cleanArtist);
    final coreTitle = extractCoreTrackTitle(cleanTitle);

    final queries = <String>[
      if (primaryArtist.isNotEmpty)
        '$primaryArtist - $coreTitle Official Audio'
      else
        '$coreTitle Official Audio',
      if (primaryArtist.isNotEmpty) '$primaryArtist $coreTitle' else coreTitle,
      if (cleanArtist.isNotEmpty &&
          (cleanArtist != primaryArtist || cleanTitle != coreTitle))
        '$cleanArtist $cleanTitle',
    ];
    final dedupedQueries = <String>[];
    for (final q in queries) {
      final norm = normalizeSearchText(q);
      if (norm.isNotEmpty && !dedupedQueries.contains(norm)) {
        dedupedQueries.add(norm);
      }
    }

    // 1. Fast Innertube JSON search (avoids mobile HTML scraping returning 0 results)
    for (final query in dedupedQueries) {
      final candidates = await _searchInnertubeCandidates(query);
      if (candidates.isNotEmpty) {
        return pickBestYoutubeSearchMatch(
          candidates,
          cleanArtist: cleanArtist,
          cleanTitle: cleanTitle,
          coreTitle: coreTitle,
          expectedDuration: duration,
        );
      }
    }

    // 2. Fallback via youtube_explode_dart SearchClient
    final fallbackSearch = dedupedQueries.length >= 2
        ? dedupedQueries[1]
        : dedupedQueries.first;
    try {
      final results = await _yt.search
          .search(fallbackSearch)
          .timeout(const Duration(seconds: 8));
      final candidates = results
          .where((v) => !v.isLive)
          .take(10)
          .map(
            (v) => YoutubeSearchMatch(
              url: 'https://www.youtube.com/watch?v=${v.id.value}',
              title: v.title,
              author: v.author,
              duration: v.duration,
            ),
          )
          .toList();
      if (candidates.isNotEmpty) {
        return pickBestYoutubeSearchMatch(
          candidates,
          cleanArtist: cleanArtist,
          cleanTitle: cleanTitle,
          coreTitle: coreTitle,
        expectedDuration: duration,
        );
      }
    } catch (_) {}

    return null;
  }

  Future<List<YoutubeSearchMatch>> _searchInnertubeCandidates(
    String query,
  ) async {
    try {
      final res = await _httpClient
          .post(
            Uri.parse(
              'https://www.youtube.com/youtubei/v1/search?prettyPrint=false',
            ),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://www.youtube.com',
              'Referer': 'https://www.youtube.com/',
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB',
                  'clientVersion': '2.20241126.01.00',
                  'hl': 'es',
                  'gl': 'US',
                },
              },
              'query': query,
            }),
          )
          .timeout(const Duration(seconds: 7));

      if (res.statusCode != 200 || res.body.isEmpty) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) return const [];
      return parseInnertubeSearchResults(decoded);
    } catch (_) {
      return const [];
    }
  }

  /// Extracts video candidates from YouTube's Innertube `/youtubei/v1/search` JSON.
  static List<YoutubeSearchMatch> parseInnertubeSearchResults(
    Map<String, dynamic> root,
  ) => parseYoutubeInnertubeSearchResults(root);

  /// Streams a YouTube / YouTube Music playlist progressively so tracks appear
  /// live in the UI immediately instead of blocking until the entire list finishes.
  Stream<PlaylistPreview> streamPlaylist(String rawUrl) =>
      streamYoutubePlaylist(_yt, rawUrl, extractPlaylistId(rawUrl));

  /// Opens a persistent HTTP/TLS socket to youtubei.googleapis.com in advance
  /// so the very first track tap pays zero TCP/TLS handshake cost.
  static void warmUpConnections() =>
      YoutubePlaybackResolver.warmUpConnections();

  /// Returns a valid in-memory cached stream if resolved within the last 90 minutes.
  PlaybackStreamInfo? getCachedPlaybackStream(
    String videoIdOrUrl, {
    StreamingAudioQuality quality = StreamingAudioQuality.auto,
  }) {
    final vid = extractVideoId(videoIdOrUrl) ?? videoIdOrUrl.trim();
    return YoutubePlaybackResolver.lookup(vid, quality);
  }

  /// Drops the in-memory playback URL of a video (stale/rejected URL).
  void invalidatePlaybackStream(String videoIdOrUrl) {
    final vid = extractVideoId(videoIdOrUrl) ?? videoIdOrUrl.trim();
    YoutubePlaybackResolver.invalidate(vid);
  }

  /// Resolves a direct streamable audio URL + matching User-Agent for Media3
  /// ExoPlayer streaming & automatic offline caching.
  /// Uses a fast direct Innertube ANDROID_VR request (~350-450ms) with
  /// keep-alive + in-memory caching, falling back to full manifest only if needed.
  Future<PlaybackStreamInfo> resolveAudioStreamForPlayback(
    String videoIdOrUrl, {
    StreamingAudioQuality quality = StreamingAudioQuality.auto,
  }) {
    final videoIdStr = extractVideoId(videoIdOrUrl) ?? videoIdOrUrl.trim();

    final hit = getCachedPlaybackStream(videoIdStr, quality: quality);
    if (hit != null) return Future<PlaybackStreamInfo>.value(hit);

    return YoutubePlaybackResolver.resolveAndCache(
      videoIdStr,
      quality,
      _getFastManifest,
    );
  }

  void close() {
    _yt.close();
    _httpClient.close();
  }
}
