enum ShareBehavior { modal, autoDownload, openApp }

enum AudioFileFormat { mp3, m4a, webm }

extension AudioFileFormatExtension on AudioFileFormat {
  String get shortLabel => switch (this) {
    AudioFileFormat.mp3 => 'MP3',
    AudioFileFormat.m4a => 'M4A',
    AudioFileFormat.webm => 'OPUS',
  };

  String get extensionName => name; // 'mp3', 'm4a', 'webm'

  String get description => switch (this) {
    AudioFileFormat.mp3 => 'Compatible en todos los reproductores',
    AudioFileFormat.m4a => 'AAC nativo para Android e iOS',
    AudioFileFormat.webm => 'Opus directo de YouTube (apps modernas)',
  };
}

enum VideoFormatPreference { auto, mp4, webm }

extension VideoFormatPreferenceExtension on VideoFormatPreference {
  String get label => switch (this) {
    VideoFormatPreference.auto => 'Auto (óptimo según resolución)',
    VideoFormatPreference.mp4 => 'MP4 (H.264 / AV1 · más compatible)',
    VideoFormatPreference.webm => 'WEBM (VP9 + Opus · reproductor moderno)',
  };

  String get shortLabel => switch (this) {
    VideoFormatPreference.auto => 'Auto',
    VideoFormatPreference.mp4 => 'MP4',
    VideoFormatPreference.webm => 'WEBM',
  };
}

enum DuplicateFilePolicy { rename, overwrite }

enum StreamingAudioQuality { auto, high, medium, low }

extension StreamingAudioQualityExtension on StreamingAudioQuality {
  String get label => switch (this) {
    StreamingAudioQuality.auto => 'Automática',
    StreamingAudioQuality.high => 'Alta (máximo bitrate)',
    StreamingAudioQuality.medium => 'Equilibrada (ahorro moderado)',
    StreamingAudioQuality.low => 'Ahorro de datos (bajo bitrate)',
  };

  String get shortLabel => switch (this) {
    StreamingAudioQuality.auto => 'Auto',
    StreamingAudioQuality.high => 'Alta',
    StreamingAudioQuality.medium => 'Media',
    StreamingAudioQuality.low => 'Baja',
  };
}

enum ShazamApiProvider {
  rapidApiShazam,
  rapidApiShazamFree,
  rapidApiShazamCore,
  customProxy,
}

extension ShazamApiProviderExtension on ShazamApiProvider {
  String get label => switch (this) {
    ShazamApiProvider.rapidApiShazamFree => 'Shazam API Free (RapidAPI)',
    ShazamApiProvider.rapidApiShazam => 'Shazam APIDojo (RapidAPI)',
    ShazamApiProvider.rapidApiShazamCore => 'Shazam Core (RapidAPI)',
    ShazamApiProvider.customProxy => 'Backend / Proxy propio',
  };

  String get defaultHost => switch (this) {
    ShazamApiProvider.rapidApiShazamFree => 'shazam-api-free.p.rapidapi.com',
    ShazamApiProvider.rapidApiShazam => 'shazam.p.rapidapi.com',
    ShazamApiProvider.rapidApiShazamCore => 'shazam-core.p.rapidapi.com',
    ShazamApiProvider.customProxy => '',
  };

  String get subtitle => switch (this) {
    ShazamApiProvider.rapidApiShazamFree =>
      'shazam-api-free.p.rapidapi.com · 100/día gratis (WAV)',
    ShazamApiProvider.rapidApiShazam =>
      'shazam.p.rapidapi.com · 500/mes gratis (PCM)',
    ShazamApiProvider.rapidApiShazamCore =>
      'shazam-core.p.rapidapi.com · Multipart WAV',
    ShazamApiProvider.customProxy =>
      'Envía el clip a tu propio servidor seguro',
  };
}
