import 'dart:async';

import 'package:vyro/features/music_player/data/datasources/vyro_audio_player_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_recognition/data/datasources/audio_capture_service.dart';
import 'package:vyro/features/music_recognition/data/models/recognized_track.dart';

/// Shared fakes for widget tests (no platform channels, no network).
class VyroFakePlayerService implements VyroAudioPlayerService {
  final _stateCtrl = StreamController<NativePlayerStateEvent>.broadcast();
  final _remoteCtrl = StreamController<String>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();

  @override
  Stream<NativePlayerStateEvent> get stateStream => _stateCtrl.stream;
  @override
  Stream<String> get remoteCommandStream => _remoteCtrl.stream;
  @override
  Stream<String> get errorStream => _errCtrl.stream;

  @override
  Future<NativePlayerStateEvent> playFile(
    String path, {
    String? title,
    String? artist,
    String? album,
    String? artworkPath,
    int durationMs = 0,
  }) async => NativePlayerStateEvent(path: path, isPlaying: true);

  @override
  Future<NativePlayerStateEvent> playStream({
    required String videoId,
    String? streamUrl,
    String? userAgent,
    String? title,
    String? artist,
    String? album,
    String? thumbnailUrl,
    int durationMs = 0,
  }) async => NativePlayerStateEvent(path: 'ytm://$videoId', isPlaying: true);

  @override
  Future<List<String>> getCachedVideoIds() async => const [];
  @override
  Future<MusicCacheStats> getMusicCacheStats() async => const MusicCacheStats();
  @override
  Future<void> setMusicCacheLimitMb(int limitMb) async {}
  @override
  Future<void> clearMusicCache() async {}
  @override
  Future<void> prefetchStream({
    required String videoId,
    required String streamUrl,
    String? userAgent,
    int maxBytes = 196608,
  }) async {}
  @override
  Future<NativePlayerStateEvent> pause() async =>
      const NativePlayerStateEvent(isPlaying: false);
  @override
  Future<NativePlayerStateEvent> resume() async =>
      const NativePlayerStateEvent(isPlaying: true);
  @override
  Future<NativePlayerStateEvent> seekTo(Duration position) async =>
      NativePlayerStateEvent(position: position, isPlaying: true);
  @override
  Future<NativePlayerStateEvent> stop() async => const NativePlayerStateEvent();
  @override
  Future<List<VyroAudioTrack>> scanDirectories(
    List<String> directories,
  ) async => const [];
  @override
  Future<VyroAudioTrack?> readMetadata(String path) async => null;
  @override
  Future<EqualizerHardwareInfo> getEqualizerInfo() async =>
      const EqualizerHardwareInfo();
  @override
  Future<EqualizerHardwareInfo> setEqualizerEnabled(bool enabled) async =>
      EqualizerHardwareInfo(enabled: enabled);
  @override
  Future<EqualizerHardwareInfo> setEqualizerBand(int band, int levelMb) async =>
      const EqualizerHardwareInfo();
  @override
  Future<EqualizerHardwareInfo> setAllEqualizerBands(
    List<int> levelsMb,
  ) async => EqualizerHardwareInfo(bandLevelsMb: levelsMb);
  @override
  Future<EqualizerHardwareInfo> setBassBoost(int strength) async =>
      EqualizerHardwareInfo(bassStrength: strength);
  @override
  Future<EqualizerHardwareInfo> setVirtualizer(int strength) async =>
      EqualizerHardwareInfo(virtualizerStrength: strength);
  @override
  Future<EqualizerHardwareInfo> setLoudnessGain(int gainMb) async =>
      EqualizerHardwareInfo(loudnessGainMb: gainMb);
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
  @override
  void dispose() {
    _stateCtrl.close();
    _remoteCtrl.close();
    _errCtrl.close();
  }
}

class VyroDummyCapture implements AudioCaptureService {
  @override
  Stream<double> get amplitudeStream => const Stream.empty();
  @override
  Stream<Map<String, dynamic>> get floatingCaptureStream =>
      const Stream.empty();
  @override
  Future<bool> canDrawOverlays() async => false;
  @override
  Future<void> cancelCapture() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<bool> isFloatingBubbleActive() async => false;
  @override
  Future<CapturedAudioClip> readCapturedPcmFile(Map<String, dynamic> info) =>
      throw UnimplementedError();
  @override
  Future<bool> requestOverlayPermission() async => false;
  @override
  Future<void> startCapture({int sampleRate = 44100}) async {}
  @override
  Future<bool> startFloatingBubble({bool minimizeApp = true}) async => false;
  @override
  Future<CapturedAudioClip> stopCapture() => throw UnimplementedError();
  @override
  Future<void> stopFloatingBubble() async {}
  @override
  Future<void> updateFloatingBubbleResult({
    required String title,
    required String artist,
    String? youtubeUrl,
    String? error,
  }) async {}
}
