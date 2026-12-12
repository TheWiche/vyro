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

  /// Manual "next" onto the preloaded item. Returns the new state, or null when
  /// nothing is preloaded (caller falls back to playing from scratch).
  /// [fade] requests the short (~150 ms) manual-skip fade.
  Future<NativePlayerStateEvent?> skipToPreloaded({bool fade = false});
}

/// Method-channel implementation of [VyroGaplessPlayer] for the Android engine.
mixin NativeGaplessChannelMixin implements VyroGaplessPlayer {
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
