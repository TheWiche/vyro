import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/services/storage_service.dart';
import '../../../downloader/data/models/download_task.dart';
import '../models/vyro_audio_track.dart';
import 'gapless_player_support.dart';

class NativePlayerStateEvent {
  final String? path;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final bool completed;

  /// True when the engine moved on by itself to the preloaded next item (the
  /// event's [path] is the new track). Dart must not call play again.
  final bool autoAdvanced;

  const NativePlayerStateEvent({
    this.path,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.completed = false,
    this.autoAdvanced = false,
  });

  factory NativePlayerStateEvent.fromMap(Map<dynamic, dynamic> map) {
    final posMs = (map['positionMs'] as num?)?.toInt() ?? 0;
    final durMs = (map['durationMs'] as num?)?.toInt() ?? 0;
    return NativePlayerStateEvent(
      path: map['path'] as String?,
      isPlaying: map['isPlaying'] as bool? ?? false,
      isBuffering: map['isBuffering'] as bool? ?? false,
      position: Duration(milliseconds: posMs < 0 ? 0 : posMs),
      duration: Duration(milliseconds: durMs < 0 ? 0 : durMs),
      completed: map['completed'] as bool? ?? false,
      autoAdvanced: map['autoAdvanced'] as bool? ?? false,
    );
  }
}

class MusicCacheStats {
  final int sizeBytes;
  final int limitMb;
  final int count;

  const MusicCacheStats({
    this.sizeBytes = 0,
    this.limitMb = 500,
    this.count = 0,
  });

  factory MusicCacheStats.fromMap(Map<dynamic, dynamic> map) {
    return MusicCacheStats(
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      limitMb: (map['limitMb'] as num?)?.toInt() ?? 500,
      count: (map['count'] as num?)?.toInt() ?? 0,
    );
  }
}

class EqualizerHardwareInfo {
  final bool supported;
  final bool bassSupported;
  final bool virtualizerSupported;
  final bool loudnessSupported;
  final bool enabled;
  final int numberOfBands;
  final int minLevelMb;
  final int maxLevelMb;
  final List<int> centerFreqsHz;
  final List<int> bandLevelsMb;
  final int bassStrength;
  final int virtualizerStrength;
  final int loudnessGainMb;
  final double playbackSpeed;

  const EqualizerHardwareInfo({
    this.supported = true,
    this.bassSupported = true,
    this.virtualizerSupported = true,
    this.loudnessSupported = true,
    this.enabled = false,
    this.numberOfBands = 5,
    this.minLevelMb = -1500,
    this.maxLevelMb = 1500,
    this.centerFreqsHz = const [60, 230, 910, 3600, 14000],
    this.bandLevelsMb = const [0, 0, 0, 0, 0],
    this.bassStrength = 0,
    this.virtualizerStrength = 0,
    this.loudnessGainMb = 0,
    this.playbackSpeed = 1.0,
  });

  factory EqualizerHardwareInfo.fromMap(Map<dynamic, dynamic> map) {
    final freqs =
        (map['centerFreqsHz'] as List<dynamic>?)
            ?.map((e) => (e as num).toInt())
            .toList() ??
        const [60, 230, 910, 3600, 14000];
    final bands =
        (map['bandLevelsMb'] as List<dynamic>?)
            ?.map((e) => (e as num).toInt())
            .toList() ??
        List.filled(freqs.length, 0);

    return EqualizerHardwareInfo(
      supported: map['supported'] as bool? ?? true,
      bassSupported: map['bassSupported'] as bool? ?? true,
      virtualizerSupported: map['virtualizerSupported'] as bool? ?? true,
      loudnessSupported: map['loudnessSupported'] as bool? ?? true,
      enabled: map['enabled'] as bool? ?? false,
      numberOfBands: (map['numberOfBands'] as num?)?.toInt() ?? freqs.length,
      minLevelMb: (map['minLevelMb'] as num?)?.toInt() ?? -1500,
      maxLevelMb: (map['maxLevelMb'] as num?)?.toInt() ?? 1500,
      centerFreqsHz: freqs,
      bandLevelsMb: bands,
      bassStrength: (map['bassStrength'] as num?)?.toInt() ?? 0,
      virtualizerStrength: (map['virtualizerStrength'] as num?)?.toInt() ?? 0,
      loudnessGainMb: (map['loudnessGainMb'] as num?)?.toInt() ?? 0,
      playbackSpeed: (map['playbackSpeed'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

/// Optional engine capabilities. Kept apart from [VyroAudioPlayerService] so
/// engines (and test fakes) that have nothing to warm up need not implement it.
abstract interface class VyroPlayerWarmable {
  /// Builds the expensive native pieces (song cache index, decoder/player
  /// classes) ahead of the first tap, off the UI thread where possible.
  Future<void> warmUp();

  /// Drops every cached byte of [videoId] so the next attempt fetches it again
  /// from scratch (used to self-heal a stale or corrupt cache entry).
  Future<void> purgeStreamCache(String videoId);
}

/// Optional: engines whose system media notification has a heart button.
abstract interface class VyroNotificationControls {
  Future<void> setNotificationFavorite(bool isFavorite);
}

abstract class VyroAudioPlayerService {
  Stream<NativePlayerStateEvent> get stateStream;
  Stream<String> get remoteCommandStream;
  Stream<String> get errorStream;

  Future<NativePlayerStateEvent> playFile(
    String path, {
    String? title,
    String? artist,
    String? album,
    String? artworkPath,
    int durationMs = 0,
  });

  Future<NativePlayerStateEvent> playStream({
    required String videoId,
    String? streamUrl,
    String? userAgent,
    String? title,
    String? artist,
    String? album,
    String? thumbnailUrl,
    int durationMs = 0,
  });

  Future<List<String>> getCachedVideoIds();
  Future<MusicCacheStats> getMusicCacheStats();

  /// Sets the audio cache limit. `0` disables caching of streamed songs
  /// (already cached songs keep playing; nothing new is written).
  Future<void> setMusicCacheLimitMb(int limitMb);
  Future<void> clearMusicCache();
  Future<void> prefetchStream({
    required String videoId,
    required String streamUrl,
    String? userAgent,
    int maxBytes = 196608,
  });

  Future<NativePlayerStateEvent> pause();
  Future<NativePlayerStateEvent> resume();
  Future<NativePlayerStateEvent> seekTo(Duration position);
  Future<NativePlayerStateEvent> stop();
  Future<List<VyroAudioTrack>> scanDirectories(List<String> directories);
  Future<VyroAudioTrack?> readMetadata(String path);

  Future<EqualizerHardwareInfo> getEqualizerInfo();
  Future<EqualizerHardwareInfo> setEqualizerEnabled(bool enabled);
  Future<EqualizerHardwareInfo> setEqualizerBand(int band, int levelMb);
  Future<EqualizerHardwareInfo> setAllEqualizerBands(List<int> levelsMb);
  Future<EqualizerHardwareInfo> setBassBoost(int strength);
  Future<EqualizerHardwareInfo> setVirtualizer(int strength);
  Future<EqualizerHardwareInfo> setLoudnessGain(int gainMb);
  Future<void> setPlaybackSpeed(double speed);

  void dispose();
}

class NativeAndroidAudioPlayerService
    with NativeGaplessChannelMixin
    implements
        VyroAudioPlayerService,
        VyroPlayerWarmable,
        VyroNotificationControls {
  NativeAndroidAudioPlayerService() {
    _channel.setMethodCallHandler(_handleCallback);
  }

  static const MethodChannel _channel = MethodChannel(
    'com.vyro.app/audio_player',
  );

  @override
  MethodChannel get gaplessChannel => _channel;

  final StreamController<NativePlayerStateEvent> _stateController =
      StreamController<NativePlayerStateEvent>.broadcast();
  final StreamController<String> _remoteCommandController =
      StreamController<String>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  @override
  Stream<NativePlayerStateEvent> get stateStream => _stateController.stream;

  @override
  Stream<String> get remoteCommandStream => _remoteCommandController.stream;

  @override
  Stream<String> get errorStream => _errorController.stream;

  Future<dynamic> _handleCallback(MethodCall call) async {
    if (call.method == 'onPlayerStateChanged' && call.arguments is Map) {
      final event = NativePlayerStateEvent.fromMap(call.arguments as Map);
      if (!_stateController.isClosed) {
        _stateController.add(event);
      }
    } else if (call.method == 'onRemoteCommand' && call.arguments is String) {
      if (!_remoteCommandController.isClosed) {
        _remoteCommandController.add(call.arguments as String);
      }
    } else if (call.method == 'onPlayerError' && call.arguments is String) {
      if (!_errorController.isClosed) {
        _errorController.add(call.arguments as String);
      }
    }
    return null;
  }

  @override
  Future<NativePlayerStateEvent> playFile(
    String path, {
    String? title,
    String? artist,
    String? album,
    String? artworkPath,
    int durationMs = 0,
  }) async {
    if (!Platform.isAndroid) {
      return NativePlayerStateEvent(path: path, isPlaying: true);
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('playFile', {
      'path': path,
      'title': title,
      'artist': artist,
      'album': album,
      'artworkPath': artworkPath,
      'durationMs': durationMs,
    });
    return res != null
        ? NativePlayerStateEvent.fromMap(res)
        : NativePlayerStateEvent(path: path);
  }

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
  }) async {
    final virtualPath = 'ytm://$videoId';
    if (!Platform.isAndroid) {
      return NativePlayerStateEvent(path: virtualPath, isPlaying: true);
    }
    final res = await _channel
        .invokeMethod<Map<dynamic, dynamic>>('playStream', {
          'videoId': videoId,
          'streamUrl': streamUrl,
          'userAgent': userAgent,
          'title': title,
          'artist': artist,
          'album': album,
          'thumbnailUrl': thumbnailUrl,
          'durationMs': durationMs,
        });
    return res != null
        ? NativePlayerStateEvent.fromMap(res)
        : NativePlayerStateEvent(path: virtualPath);
  }

  @override
  Future<void> setNotificationFavorite(bool isFavorite) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setNotificationFavorite', {
        'isFavorite': isFavorite,
      });
    } catch (_) {}
  }

  @override
  Future<void> warmUp() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('warmUp');
    } catch (_) {}
  }

  @override
  Future<void> purgeStreamCache(String videoId) async {
    if (!Platform.isAndroid || videoId.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('purgeStreamCache', {
        'videoId': videoId,
      });
    } catch (_) {}
  }

  @override
  Future<List<String>> getCachedVideoIds() async {
    if (!Platform.isAndroid) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'getCachedVideoIds',
      );
      if (raw == null) return const [];
      return raw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<MusicCacheStats> getMusicCacheStats() async {
    if (!Platform.isAndroid) return const MusicCacheStats();
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getMusicCacheStats',
      );
      return raw != null
          ? MusicCacheStats.fromMap(raw)
          : const MusicCacheStats();
    } catch (_) {
      return const MusicCacheStats();
    }
  }

  @override
  Future<void> setMusicCacheLimitMb(int limitMb) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setMusicCacheLimitMb', {
        'limitMb': limitMb,
      });
    } catch (_) {}
  }

  @override
  Future<void> clearMusicCache() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('clearMusicCache');
    } catch (_) {}
  }

  @override
  Future<void> prefetchStream({
    required String videoId,
    required String streamUrl,
    String? userAgent,
    int maxBytes = 196608,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('prefetchStream', {
        'videoId': videoId,
        'streamUrl': streamUrl,
        'userAgent': userAgent,
        'maxBytes': maxBytes,
      });
    } catch (_) {}
  }

  @override
  Future<NativePlayerStateEvent> pause() async {
    if (!Platform.isAndroid) {
      return const NativePlayerStateEvent(isPlaying: false);
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('pause');
    return res != null
        ? NativePlayerStateEvent.fromMap(res)
        : const NativePlayerStateEvent();
  }

  @override
  Future<NativePlayerStateEvent> resume() async {
    if (!Platform.isAndroid) {
      return const NativePlayerStateEvent(isPlaying: true);
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('resume');
    return res != null
        ? NativePlayerStateEvent.fromMap(res)
        : const NativePlayerStateEvent();
  }

  @override
  Future<NativePlayerStateEvent> seekTo(Duration position) async {
    if (!Platform.isAndroid) {
      return NativePlayerStateEvent(position: position);
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('seekTo', {
      'positionMs': position.inMilliseconds,
    });
    return res != null
        ? NativePlayerStateEvent.fromMap(res)
        : NativePlayerStateEvent(position: position);
  }

  @override
  Future<NativePlayerStateEvent> stop() async {
    if (!Platform.isAndroid) {
      return const NativePlayerStateEvent();
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('stop');
    return res != null
        ? NativePlayerStateEvent.fromMap(res)
        : const NativePlayerStateEvent();
  }

  @override
  Future<EqualizerHardwareInfo> getEqualizerInfo() async {
    if (!Platform.isAndroid) return const EqualizerHardwareInfo();
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getEqualizerInfo',
      );
      return res != null
          ? EqualizerHardwareInfo.fromMap(res)
          : const EqualizerHardwareInfo();
    } catch (_) {
      return const EqualizerHardwareInfo();
    }
  }

  @override
  Future<EqualizerHardwareInfo> setEqualizerEnabled(bool enabled) async {
    if (!Platform.isAndroid) return EqualizerHardwareInfo(enabled: enabled);
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'setEqualizerEnabled',
      {'enabled': enabled},
    );
    return res != null
        ? EqualizerHardwareInfo.fromMap(res)
        : EqualizerHardwareInfo(enabled: enabled);
  }

  @override
  Future<EqualizerHardwareInfo> setEqualizerBand(int band, int levelMb) async {
    if (!Platform.isAndroid) return const EqualizerHardwareInfo();
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'setEqualizerBand',
      {'band': band, 'levelMb': levelMb},
    );
    return res != null
        ? EqualizerHardwareInfo.fromMap(res)
        : const EqualizerHardwareInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setAllEqualizerBands(List<int> levelsMb) async {
    if (!Platform.isAndroid) {
      return EqualizerHardwareInfo(bandLevelsMb: levelsMb);
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'setAllEqualizerBands',
      {'levelsMb': levelsMb},
    );
    return res != null
        ? EqualizerHardwareInfo.fromMap(res)
        : EqualizerHardwareInfo(bandLevelsMb: levelsMb);
  }

  @override
  Future<EqualizerHardwareInfo> setBassBoost(int strength) async {
    if (!Platform.isAndroid) {
      return EqualizerHardwareInfo(bassStrength: strength);
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'setBassBoost',
      {'strength': strength},
    );
    return res != null
        ? EqualizerHardwareInfo.fromMap(res)
        : EqualizerHardwareInfo(bassStrength: strength);
  }

  @override
  Future<EqualizerHardwareInfo> setVirtualizer(int strength) async {
    if (!Platform.isAndroid) {
      return EqualizerHardwareInfo(virtualizerStrength: strength);
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'setVirtualizer',
      {'strength': strength},
    );
    return res != null
        ? EqualizerHardwareInfo.fromMap(res)
        : EqualizerHardwareInfo(virtualizerStrength: strength);
  }

  @override
  Future<EqualizerHardwareInfo> setLoudnessGain(int gainMb) async {
    if (!Platform.isAndroid) {
      return EqualizerHardwareInfo(loudnessGainMb: gainMb);
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'setLoudnessGain',
      {'gainMb': gainMb},
    );
    return res != null
        ? EqualizerHardwareInfo.fromMap(res)
        : EqualizerHardwareInfo(loudnessGainMb: gainMb);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setPlaybackSpeed', {'speed': speed});
    } catch (_) {}
  }

  @override
  Future<List<VyroAudioTrack>> scanDirectories(List<String> directories) async {
    if (!Platform.isAndroid) {
      return const [];
    }
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('scanAudioFiles', {
        'directories': directories,
      });
      if (raw == null) return const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(VyroAudioTrack.fromNativeMap)
          .where((t) => t.path.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<VyroAudioTrack?> readMetadata(String path) async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'readAudioMetadata',
        {'path': path},
      );
      if (raw == null) return null;
      return VyroAudioTrack.fromNativeMap(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    if (!_stateController.isClosed) {
      _stateController.close();
    }
    if (!_remoteCommandController.isClosed) {
      _remoteCommandController.close();
    }
    if (!_errorController.isClosed) {
      _errorController.close();
    }
  }
}

class LocalAudioLibraryScanner {
  LocalAudioLibraryScanner._();

  static const Set<String> _audioExtensions = {
    'mp3',
    'm4a',
    'aac',
    'opus',
    'webm',
    'ogg',
    'wav',
    'flac',
  };

  static Future<List<String>> collectAudioDirectories({
    List<DownloadTask> completedAudioTasks = const [],
  }) async {
    final dirs = <String>{};

    final customAudio = SettingsService.instance.getAudioDownloadPath();
    if (customAudio != null && customAudio.isNotEmpty) {
      dirs.add(customAudio);
    }

    if (Platform.isAndroid) {
      dirs.add(
        '/storage/emulated/0/Download/${AppConstants.appDownloadFolderName}/${AppConstants.defaultAudioSubfolder}',
      );
      dirs.add(
        '/storage/emulated/0/Download/${AppConstants.legacyDownloadFolderName}/${AppConstants.defaultAudioSubfolder}',
      );
    } else if (Platform.isWindows) {
      final profile = Platform.environment['USERPROFILE'];
      if (profile != null && profile.isNotEmpty) {
        final winCandidate = Directory(
          '$profile${Platform.pathSeparator}Downloads${Platform.pathSeparator}${AppConstants.appDownloadFolderName}${Platform.pathSeparator}${AppConstants.defaultAudioSubfolder}',
        );
        if (winCandidate.existsSync()) {
          dirs.add(winCandidate.path);
        }
      } else {
        try {
          final winDefault = await StorageService.instance.getDownloadDirectory(
            MediaType.audio,
          );
          dirs.add(winDefault.path);
        } catch (_) {}
      }
    }

    for (final task in completedAudioTasks) {
      final saved = task.savedPath;
      if (saved != null && saved.isNotEmpty) {
        final parent = File(saved).parent.path;
        if (parent.isNotEmpty) dirs.add(parent);
      }
    }

    return dirs.toList();
  }

  static Future<List<VyroAudioTrack>> loadLibrary({
    required VyroAudioPlayerService playerService,
    List<DownloadTask> completedAudioTasks = const [],
  }) async {
    final dirs = await collectAudioDirectories(
      completedAudioTasks: completedAudioTasks,
    );
    final scanned = await playerService.scanDirectories(dirs);

    final byPath = <String, VyroAudioTrack>{for (final t in scanned) t.path: t};

    for (final task in completedAudioTasks) {
      if (task.mediaType != MediaType.audio) continue;
      final saved = task.savedPath;
      if (saved == null || saved.isEmpty) continue;

      final existing = byPath[saved];
      if (existing != null) {
        byPath[saved] = existing.copyWith(
          title: existing.title.isNotEmpty ? existing.title : task.title,
          artist: (existing.artist != null && existing.artist!.isNotEmpty)
              ? existing.artist
              : task.author,
          thumbnailUrl: task.thumbnailUrl,
        );
      } else {
        final file = File(saved);
        if (await file.exists()) {
          final ext = saved.split('.').last.toLowerCase();
          if (_audioExtensions.contains(ext)) {
            byPath[saved] = VyroAudioTrack(
              path: saved,
              title: task.title,
              artist: task.author,
              sizeBytes: task.totalBytes > 0
                  ? task.totalBytes
                  : await file.length(),
              modifiedMs: (await file.lastModified()).millisecondsSinceEpoch,
              thumbnailUrl: task.thumbnailUrl,
            );
          }
        }
      }
    }

    final merged = byPath.values.toList()
      ..sort((a, b) => b.modifiedMs.compareTo(a.modifiedMs));
    return merged;
  }
}
