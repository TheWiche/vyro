import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide VideoQuality;
import '../../../../../core/services/settings_service.dart';
import '../../models/download_task.dart';
import 'youtube_extractor_models.dart';

ResolvedStream buildAdaptiveVideoPlan(
  StreamClient streamsClient,
  StreamManifest manifest,
  VideoOnlyStreamInfo video, {
  int? requestedAudioItag,
  String? audioLanguage,
}) {
  final container = video.container.name.toLowerCase();
  final isWebm = container == 'webm';

  AudioOnlyStreamInfo? audio;
  if (requestedAudioItag != null) {
    final exact = manifest.audioOnly
        .where((s) => s.tag == requestedAudioItag)
        .toList();
    if (exact.isNotEmpty) {
      final candidate = exact.first;
      final candidateWebm = candidate.container.name.toLowerCase() == 'webm';
      if (candidateWebm == isWebm) {
        audio = candidate;
      }
    }
  }

  audio ??= pickAudioStream(
    manifest,
    audioExtension: isWebm ? 'webm' : 'm4a',
    audioLanguage: audioLanguage,
  );

  if (audio == null && manifest.audioOnly.isNotEmpty) {
    audio = manifest.audioOnly.withHighestBitrate();
  }

  if (audio != null) {
    final vBytes = video.size.totalBytes;
    final aBytes = audio.size.totalBytes;
    return ResolvedStream(
      streamInfo: video,
      stream: streamsClient.get(video),
      secondaryAudioInfo: audio,
      secondaryAudioStream: streamsClient.get(audio),
      totalBytes: vBytes + aBytes,
      containerTotalBytes: vBytes,
      secondaryAudioBytes: aBytes,
      extension: isWebm ? 'webm' : 'mp4',
      requiresAudioExtraction: false,
      requiresVideoAudioMux: true,
    );
  }

  return ResolvedStream(
    streamInfo: video,
    stream: streamsClient.get(video),
    totalBytes: video.size.totalBytes,
    containerTotalBytes: video.size.totalBytes,
    extension: isWebm ? 'webm' : 'mp4',
    requiresVideoAudioMux: false,
  );
}

AudioOnlyStreamInfo? pickAudioStream(
  StreamManifest manifest, {
  required String audioExtension,
  int? requestedItag,
  String? audioLanguage,
}) {
  final audioStreams = manifest.audioOnly.toList()
    ..sort(
      (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
    );
  if (audioStreams.isEmpty) return null;

  if (requestedItag != null) {
    final exact = audioStreams.where((s) => s.tag == requestedItag).toList();
    if (exact.isNotEmpty) return exact.first;
  }

  final wantWebm = audioExtension.toLowerCase() == 'webm';
  final filtered = audioStreams.where((s) {
    final c = s.container.name.toLowerCase();
    final codec = s.audioCodec.toLowerCase();
    if (wantWebm) return c == 'webm' && codec.contains('opus');
    return c == 'mp4' &&
        (codec.contains('mp4a') || codec.contains('aac')) &&
        s.tag != 258 &&
        s.tag != 328 &&
        s.tag != 380;
  }).toList();

  final pool = filtered.isNotEmpty ? filtered : audioStreams;

  if (audioLanguage != null && audioLanguage.isNotEmpty) {
    final langMatches = pool
        .where((s) => s.audioTrack?.displayName == audioLanguage)
        .toList();
    if (langMatches.isNotEmpty) {
      return langMatches.firstWhere(
        (s) => wantWebm ? s.tag == 251 : s.tag == 140,
        orElse: () => langMatches.first,
      );
    }
  }

  return pool.firstWhere(
    (s) => wantWebm ? s.tag == 251 : s.tag == 140,
    orElse: () => pool.first,
  );
}

VideoOnlyStreamInfo? pickVideoOnlyStream(
  StreamManifest manifest, {
  required VideoQuality quality,
  required VideoFormatPreference preference,
  required bool allowAv1InMp4,
}) {
  final all = manifest.videoOnly.sortByVideoQuality();
  if (all.isEmpty) return null;

  final targetHeight = quality.heightPixels;
  final heightFiltered = (targetHeight == null || quality == VideoQuality.best)
      ? all
      : all.where((s) => s.videoResolution.height <= targetHeight).toList();

  final pool = heightFiltered.isNotEmpty ? heightFiltered : all;

  final topHeight = pool.first.videoResolution.height;
  final topCandidates = pool
      .where((s) => s.videoResolution.height == topHeight)
      .toList();

  bool isH264(VideoOnlyStreamInfo s) =>
      s.videoCodec.toLowerCase().contains('avc');
  bool isVp9(VideoOnlyStreamInfo s) =>
      s.container.name.toLowerCase() == 'webm' &&
      s.videoCodec.toLowerCase().contains('vp9');
  bool isAv1(VideoOnlyStreamInfo s) =>
      allowAv1InMp4 && s.videoCodec.toLowerCase().contains('av01');

  if (preference == VideoFormatPreference.mp4) {
    return topCandidates.firstWhere(
      isH264,
      orElse: () => topCandidates.firstWhere(
        isAv1,
        orElse: () =>
            pool.firstWhere(isH264, orElse: () => topCandidates.first),
      ),
    );
  }

  if (preference == VideoFormatPreference.webm) {
    return topCandidates.firstWhere(
      isVp9,
      orElse: () => pool.firstWhere(isVp9, orElse: () => topCandidates.first),
    );
  }

  if (topHeight >= 1440) {
    return topCandidates.firstWhere(
      isVp9,
      orElse: () =>
          topCandidates.firstWhere(isAv1, orElse: () => topCandidates.first),
    );
  }

  return topCandidates.firstWhere(
    isH264,
    orElse: () =>
        topCandidates.firstWhere(isVp9, orElse: () => topCandidates.first),
  );
}
