import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide VideoQuality;
import '../../../../../core/services/settings_service.dart';
import '../../models/download_task.dart';
import '../../models/media_metadata.dart';

ParsedManifestOptions buildOptionsFromManifest(
  StreamManifest manifest, {
  required bool allowAv1InMp4,
}) {
  final allAudio = manifest.audioOnly.toList()
    ..sort(
      (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
    );

  final aacStreams = allAudio.where((s) {
    final c = s.container.name.toLowerCase();
    final codec = s.audioCodec.toLowerCase();
    return c == 'mp4' &&
        (codec.contains('mp4a') || codec.contains('aac')) &&
        s.tag != 258 &&
        s.tag != 328 &&
        s.tag != 380;
  }).toList();

  final opusStreams = allAudio.where((s) {
    final c = s.container.name.toLowerCase();
    final codec = s.audioCodec.toLowerCase();
    return c == 'webm' && codec.contains('opus');
  }).toList();

  final defaultAac = aacStreams.isNotEmpty
      ? aacStreams.firstWhere(
          (s) => s.tag == 140,
          orElse: () => aacStreams.first,
        )
      : null;
  final defaultOpus = opusStreams.isNotEmpty
      ? opusStreams.firstWhere(
          (s) => s.tag == 251,
          orElse: () => opusStreams.first,
        )
      : null;

  final audioOptions = <AudioStreamOption>[];
  final seenAudioKeys = <String>{};

  void addAudioOption(
    AudioOnlyStreamInfo s,
    AudioFileFormat format,
    String ext,
  ) {
    final kbps = s.bitrate.kiloBitsPerSecond.round();
    final lang = s.audioTrack?.displayName;
    final isDefault = s.audioTrack?.audioIsDefault ?? true;
    final key = '${format.name}_${s.tag}_${lang ?? ''}';
    if (!seenAudioKeys.add(key)) return;

    final tier = audioTierLabel(kbps, format);
    final codecLabel = switch (format) {
      AudioFileFormat.mp3 => 'Audio MP3 compat.',
      AudioFileFormat.m4a =>
        s.audioCodec.contains('.5') ? 'HE-AAC (M4A)' : 'AAC-LC (M4A)',
      AudioFileFormat.webm => 'Opus (WebM)',
    };
    final note = switch (format) {
      AudioFileFormat.mp3 =>
        kbps <= 65
            ? 'Peso reducido · funciona en cualquier equipo'
            : 'Máxima compatibilidad (radios, TV y apps)',
      AudioFileFormat.m4a =>
        kbps >= 180
            ? 'AAC alta tasa · ideal para equipo de audio'
            : (kbps <= 65
                  ? 'HE-AAC compacto · ideal para voz y datos'
                  : 'Audio AAC nativo (Android, iOS y galería)'),
      AudioFileFormat.webm =>
        kbps >= 110
            ? 'Audio directo de YouTube · apps modernas'
            : 'Opus compacto · requiere app moderna',
    };

    audioOptions.add(
      AudioStreamOption(
        id: key,
        format: format,
        extension: ext,
        codecLabel: codecLabel,
        bitrateKbps: kbps,
        qualityTier: tier,
        sizeBytes: s.size.totalBytes,
        itag: s.tag,
        trackLanguage: lang,
        isDefaultTrack: isDefault,
        note: note,
      ),
    );
  }

  for (final s in aacStreams) {
    addAudioOption(s, AudioFileFormat.mp3, 'mp3');
    addAudioOption(s, AudioFileFormat.m4a, 'm4a');
  }
  for (final s in opusStreams) {
    addAudioOption(s, AudioFileFormat.webm, 'webm');
  }

  final videoOptions = <VideoStreamOption>[];
  final seenVideoKeys = <String>{};

  final sortedVideoOnly = manifest.videoOnly.sortByVideoQuality();
  for (final v in sortedVideoOnly) {
    final container = v.container.name.toLowerCase();
    final rawCodec = v.videoCodec.toLowerCase();
    final readableCodec = readableVideoCodec(rawCodec);

    if (readableCodec == 'AV1' && !allowAv1InMp4 && container == 'mp4') {
      continue;
    }

    final isWebm = container == 'webm';
    if (isWebm && readableCodec != 'VP9' && readableCodec != 'VP8') continue;
    if (!isWebm &&
        readableCodec != 'H.264' &&
        readableCodec != 'AV1' &&
        readableCodec != 'H.265') {
      continue;
    }

    final pairedAudio = isWebm ? (defaultOpus ?? defaultAac) : defaultAac;
    if (pairedAudio == null && manifest.muxed.isEmpty) continue;

    final height = v.videoResolution.height;
    final quality = VideoQualityExtension.fromHeight(height);
    final fps = v.framerate.framesPerSecond.round();
    final isHdr = v.qualityLabel.toUpperCase().contains('HDR');
    final fpsBucket = fps >= 48 ? 60 : 30;
    final key = '${height}_${fpsBucket}_${container}_${readableCodec}_$isHdr';
    if (!seenVideoKeys.add(key)) continue;

    final compatNote = switch (readableCodec) {
      'H.264' => 'Compatible con galería, TV y redes sociales',
      'VP9' =>
        height >= 1440
            ? 'Soporta 2K/4K/HDR · reproductor moderno'
            : 'Contenedor WebM con Opus · reproductor moderno',
      'AV1' => 'Códec moderno · Android 10+ (menor compat. TV)',
      _ => 'Video adaptativo en pistas separadas',
    };

    videoOptions.add(
      VideoStreamOption(
        id: '${v.tag}+${pairedAudio?.tag ?? 0}',
        quality: quality,
        height: height,
        width: v.videoResolution.width,
        fps: fps,
        container: isWebm ? 'webm' : 'mp4',
        videoCodec: readableCodec,
        rawVideoCodec: v.videoCodec,
        audioCodec: isWebm ? 'Opus' : 'AAC',
        videoItag: v.tag,
        audioItag: pairedAudio?.tag,
        isMuxed: false,
        isHdr: isHdr,
        videoSizeBytes: v.size.totalBytes,
        audioSizeBytes: pairedAudio?.size.totalBytes ?? 0,
        bitrateKbps: v.bitrate.kiloBitsPerSecond.round(),
        compatibilityNote: compatNote,
      ),
    );
  }

  for (final m in manifest.muxed.sortByVideoQuality()) {
    final height = m.videoResolution.height;
    final quality = VideoQualityExtension.fromHeight(height);
    final fps = m.framerate.framesPerSecond.round();
    final key = '${height}_muxed_${m.tag}';
    if (!seenVideoKeys.add(key)) continue;

    videoOptions.add(
      VideoStreamOption(
        id: '${m.tag}',
        quality: quality,
        height: height,
        width: m.videoResolution.width,
        fps: fps,
        container: 'mp4',
        videoCodec: 'H.264 Directo',
        rawVideoCodec: m.videoCodec,
        audioCodec: 'AAC',
        videoItag: m.tag,
        audioItag: null,
        isMuxed: true,
        videoSizeBytes: m.size.totalBytes,
        audioSizeBytes: 0,
        bitrateKbps: m.bitrate.kiloBitsPerSecond.round(),
        compatibilityNote: 'Descarga en 1 paso · listo sin combinar pistas',
      ),
    );
  }

  videoOptions.sort((a, b) {
    final h = b.height.compareTo(a.height);
    if (h != 0) return h;
    final f = b.fps.compareTo(a.fps);
    if (f != 0) return f;
    int codecRank(VideoStreamOption o) {
      if (o.isMuxed && o.height <= 360) return 0;
      if (o.videoCodec == 'H.264') return 1;
      if (o.videoCodec == 'VP9') return 2;
      if (o.videoCodec == 'AV1') return 3;
      return 4;
    }

    return codecRank(a).compareTo(codecRank(b));
  });

  final qualities = <VideoQuality>{VideoQuality.best};
  for (final opt in videoOptions) {
    qualities.add(opt.quality);
  }

  return ParsedManifestOptions(
    availableQualities: qualities.toList(),
    videoOptions: videoOptions,
    audioOptions: audioOptions,
    defaultAudioSizeBytes:
        defaultAac?.size.totalBytes ?? defaultOpus?.size.totalBytes,
    defaultVideoSizeBytes: videoOptions.isNotEmpty
        ? videoOptions.first.totalSizeBytes
        : null,
  );
}

String readableVideoCodec(String raw) {
  final c = raw.toLowerCase();
  if (c.contains('avc')) return 'H.264';
  if (c.contains('vp09') || c.contains('vp9')) return 'VP9';
  if (c.contains('vp8')) return 'VP8';
  if (c.contains('av01')) return 'AV1';
  if (c.contains('hev') || c.contains('hvc')) return 'H.265';
  return raw.toUpperCase();
}

String audioTierLabel(int kbps, AudioFileFormat format) {
  if (kbps >= 180) return 'Máxima';
  if (kbps >= 110) return 'Alta';
  if (kbps >= 65) return 'Media';
  return 'Ligera';
}

class ParsedManifestOptions {
  final List<VideoQuality> availableQualities;
  final List<VideoStreamOption> videoOptions;
  final List<AudioStreamOption> audioOptions;
  final int? defaultAudioSizeBytes;
  final int? defaultVideoSizeBytes;

  const ParsedManifestOptions({
    required this.availableQualities,
    required this.videoOptions,
    required this.audioOptions,
    this.defaultAudioSizeBytes,
    this.defaultVideoSizeBytes,
  });
}
