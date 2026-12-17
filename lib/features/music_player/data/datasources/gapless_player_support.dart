import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'vyro_audio_player_service.dart';

/// Optional capability of a player backend: prepare the NEXT track while the
/// current one plays so the hand-over is instant and gapless, plus an optional
/// fade between songs.
///
/// Kept separate from [VyroAudioPlayerService] so existing implementations and
/// test fakes keep compiling; the cubit feature-detects it with `is`.
abstract class VyroGaplessPlayer {
  /// Hands the engine the next track (same descriptor fields as `playStream` /
  /// `playFile`; give [filePath] for local files, [videoId] for streams).
  /// Replaces any previously preloaded item. Returns whether the engine
  /// accepted it; `false` means "play it from scratch when the time comes".
  Future<bool> preloadNext({
    String? videoId,
    String? filePath,
    String? streamUrl,
    String? userAgent,
    String? title,
    String? artist,
    String? album,
    String? thumbnailUrl,
    String? artworkPath,
    int durationMs = 0,
  });

  /// Drops the preloaded next item (queue changed, repeat-one, ...).
  Future<void> clearPreloadedNext();

  /// Fade length between songs, 0 = gapless only (0-12).
  Future<void> setCrossfadeSeconds(int seconds);

  /// "Omitir silencios entre canciones": shorten long dead air (intro/outro
  /// silences, hidden-track gaps) so the hand-over is fluid. Default ON.
  Future<void> setSkipSilenceBetweenTracks(bool enabled);

  /// Manual "next" onto the preloaded item. Returns the new state, or null when
  /// nothing is preloaded (caller falls back to playing from scratch).
  /// [fade] requests the short (~150 ms) manual-skip fade.
  Future<NativePlayerStateEvent?> skipToPreloaded({bool fade = false});
}

/// Optional capability: level the volume between songs.
abstract class VyroLoudnessPlayer {
  /// Volume (0.1..1) to apply while the stream [videoId] plays.
  Future<void> setStreamGain(String videoId, double gain);

  /// "Nivelar volumen entre canciones".
  Future<void> setNormalizeVolume(bool enabled);
}

/// Volume (0.1..1) that brings a loud song down to YouTube's reference level.
/// Quieter songs are left as they are: boosting them would clip.
double volumeGainFor(double? loudnessDb) {
  if (loudnessDb == null || loudnessDb <= 0) return 1.0;
  return math.max(0.1, math.pow(10, -loudnessDb / 20).toDouble());
}

/// Method-channel implementation of [VyroGaplessPlayer] for the Android engine.
mixin NativeGaplessChannelMixin
    implements VyroGaplessPlayer, VyroLoudnessPlayer {
  MethodChannel get gaplessChannel;

  @override
  Future<bool> preloadNext({
    String? videoId,
    String? filePath,
    String? streamUrl,
    String? userAgent,
    String? title,
    String? artist,
    String? album,
    String? thumbnailUrl,
    String? artworkPath,
    int durationMs = 0,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await gaplessChannel.invokeMethod<bool>('preloadNext', {
        'videoId': videoId,
        'path': filePath,
        'streamUrl': streamUrl,
        'userAgent': userAgent,
        'title': title,
        'artist': artist,
        'album': album,
        'thumbnailUrl': thumbnailUrl,
        'artworkPath': artworkPath,
        'durationMs': durationMs,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> clearPreloadedNext() async {
    if (!Platform.isAndroid) return;
    try {
      await gaplessChannel.invokeMethod<bool>('clearPreloadedNext');
    } catch (_) {}
  }

  @override
  Future<void> setCrossfadeSeconds(int seconds) async {
    if (!Platform.isAndroid) return;
    try {
      await gaplessChannel.invokeMethod<bool>('setCrossfadeSeconds', {
        'seconds': seconds,
      });
    } catch (_) {}
  }

  @override
  Future<void> setSkipSilenceBetweenTracks(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await gaplessChannel.invokeMethod<bool>('setSkipSilence', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  @override
  Future<void> setStreamGain(String videoId, double gain) async {
    if (!Platform.isAndroid) return;
    try {
      await gaplessChannel.invokeMethod<bool>('setStreamGain', {
        'videoId': videoId,
        'gain': gain,
      });
    } catch (_) {}
  }

  @override
  Future<void> setNormalizeVolume(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await gaplessChannel.invokeMethod<bool>('setNormalizeVolume', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  @override
  Future<NativePlayerStateEvent?> skipToPreloaded({bool fade = false}) async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await gaplessChannel.invokeMethod<Map<dynamic, dynamic>>(
        'skipToPreloaded',
        {'fade': fade},
      );
      return res == null ? null : NativePlayerStateEvent.fromMap(res);
    } catch (_) {
      return null;
    }
  }
}

/// Volume (0..1) for the "fundido" between songs.
///
/// The transition is a volume dip around the track boundary: the outgoing
/// track fades out over the last `crossfadeSeconds / 2` seconds (only when the
/// next track is preloaded) and the incoming one fades in over the first
/// `crossfadeSeconds / 2` seconds (only when it began by automatic advance).
/// Manual skips never use it. Uses an equal-power (sine) curve.
double crossfadeGain({
  required Duration position,
  required Duration duration,
  required int crossfadeSeconds,
  required bool nextPreloaded,
  required bool fadeInFromStart,
}) {
  if (crossfadeSeconds <= 0) return 1.0;
  final halfMs = crossfadeSeconds * 500.0;
  var gain = 1.0;
  if (nextPreloaded && duration > Duration.zero) {
    final remainingMs = (duration - position).inMilliseconds.toDouble();
    if (remainingMs < halfMs) {
      gain = math.min(gain, _equalPower(remainingMs / halfMs));
    }
  }
  if (fadeInFromStart) {
    final posMs = position.inMilliseconds.toDouble();
    if (posMs < halfMs) gain = math.min(gain, _equalPower(posMs / halfMs));
  }
  return gain.clamp(0.0, 1.0);
}

double _equalPower(double t) => math.sin(t.clamp(0.0, 1.0) * math.pi / 2);

/// mpv `af` entry that drops dead air for the Windows backend, or null when
/// disabled. A single ffmpeg `silenceremove` instance: leading silence of
/// 0.2 s or more below -50 dB (peak) is cut once at the start of the stream,
/// and any later silence of 2 s or more below -55 dB (stop_periods=-1 means
/// "every occurrence") is removed, which covers outro silences and hidden-track
/// gaps. Shorter musical pauses are never touched.
String? silenceRemoveFilter({required bool enabled}) {
  if (!enabled) return null;
  return 'lavfi=[silenceremove='
      'start_periods=1:start_duration=0.2:start_threshold=-50dB:'
      'detection=peak:'
      'stop_periods=-1:stop_duration=2:stop_threshold=-55dB]';
}

/// True when an mpv error is about the `af` (audio filter) chain rather than
/// the media itself, e.g. "Audio filter initialization failed" or
/// "Error initializing audio filter". Those must never stop the song.
bool isAudioFilterError(String message) {
  final m = message.toLowerCase();
  return m.contains('audio filter') ||
      m.contains('audio-filter') ||
      m.contains('af_') ||
      (m.contains('lavfi') && m.contains('audio'));
}

/// Turns a raw player error (mpv / platform text, often with a signed stream
/// URL) into a short sentence that is safe and useful to show.
String friendlyPlayerError(String raw) {
  final m = raw.toLowerCase();
  if (m.contains('403') || m.contains('forbidden') || m.contains('expired')) {
    return 'El enlace de esta canción venció. Prueba de nuevo.';
  }
  if (m.contains('404') || m.contains('not found')) {
    return 'No se encontró esta canción.';
  }
  if (m.contains('timed out') ||
      m.contains('timeout') ||
      m.contains('network') ||
      m.contains('resolve') ||
      m.contains('connection') ||
      m.contains('tls') ||
      m.contains('ssl')) {
    return 'Sin conexión estable. Revisa tu internet e inténtalo otra vez.';
  }
  if (m.contains('failed to open') ||
      m.contains('failed to recognize') ||
      m.contains('http') ||
      m.contains('://')) {
    return 'No se pudo abrir esta canción. Prueba otra o inténtalo de nuevo.';
  }
  if (m.contains('source error') || m.contains('error_code')) {
    return 'No se pudo abrir esta canción. Inténtalo de nuevo.';
  }
  // Unknown text: keep it only when it is short and carries no URL or path.
  final looksTechnical =
      raw.length > 120 || raw.contains('\\') || raw.contains('/');
  return looksTechnical ? 'No se pudo reproducir esta canción.' : raw;
}
