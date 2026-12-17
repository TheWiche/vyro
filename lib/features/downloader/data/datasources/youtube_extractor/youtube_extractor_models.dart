import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide VideoQuality;

class ResolvedStream {
  final StreamInfo streamInfo;
  final Stream<List<int>> stream;
  final StreamInfo? secondaryAudioInfo;
  final Stream<List<int>>? secondaryAudioStream;
  final int totalBytes;
  final int containerTotalBytes;
  final int secondaryAudioBytes;
  final String extension;
  final bool requiresAudioExtraction;
  final bool requiresVideoAudioMux;

  ResolvedStream({
    required this.streamInfo,
    required this.stream,
    this.secondaryAudioInfo,
    this.secondaryAudioStream,
    required this.totalBytes,
    int? containerTotalBytes,
    this.secondaryAudioBytes = 0,
    required this.extension,
    this.requiresAudioExtraction = false,
    this.requiresVideoAudioMux = false,
  }) : containerTotalBytes = containerTotalBytes ?? totalBytes;

  bool get isDualAdaptive =>
      requiresVideoAudioMux &&
      secondaryAudioInfo != null &&
      secondaryAudioStream != null;
}

class PlaybackStreamInfo {
  final String videoId;
  final String streamUrl;
  final String userAgent;
  final int sizeBytes;

  /// How much louder than YouTube's reference level this audio is, in dB.
  /// Null when YouTube did not say.
  final double? loudnessDb;

  const PlaybackStreamInfo({
    required this.videoId,
    required this.streamUrl,
    required this.userAgent,
    this.sizeBytes = 0,
    this.loudnessDb,
  });
}

class YoutubeSearchMatch {
  final String url;
  final String title;
  final String author;
  final Duration? duration;

  const YoutubeSearchMatch({
    required this.url,
    required this.title,
    required this.author,
    this.duration,
  });
}

class ManifestFetchResult {
  final StreamManifest manifest;
  final YoutubeApiClient client;
  const ManifestFetchResult({required this.manifest, required this.client});
}
