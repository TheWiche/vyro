import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import '../../../../core/services/audio_tags.dart';
import '../models/vyro_audio_track.dart';
import 'gapless_player_support.dart';
import 'vyro_audio_player_service.dart';

part 'windows_gapless_part.dart';

/// Desktop Windows backend for [VyroAudioPlayerService] powered by `media_kit`
/// (libmpv) with real-time FFmpeg `equalizer`/`bass`/`volume` DSP filters,
/// speed control, local library scanning, and an LRU offline cache folder.
class WindowsAudioPlayerService
    implements VyroAudioPlayerService, VyroGaplessPlayer {
  Player? _player;
  final List<StreamSubscription<dynamic>> _playerSubs = [];

  final StreamController<NativePlayerStateEvent> _stateController =
      StreamController<NativePlayerStateEvent>.broadcast();
  final StreamController<String> _remoteCommandController =
      StreamController<String>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  String? _activeLogicalPath;
  bool _isPlaying = false;
  bool _isBuffering = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _completed = false;
  bool _disposed = false;

  // Gapless hand-over + fade between songs (windows_gapless_part.dart).
  _WindowsPendingNext? _pendingNext;
  int _crossfadeSeconds = 0;
  bool _fadeInFromStart = false;
  bool _userPaused = false;
  bool _manualSkipping = false;
  double _lastVolume = 100;
  bool _skipSilence = true;
  DateTime? _advancedAt;

  int _cacheLimitMb = 500;
  bool _cacheEnabled = true;
  final Set<String> _inflightCacheDownloads = <String>{};
  final Set<String> _inflightPrefetches = <String>{};

  bool _eqEnabled = false;
  final List<int> _bandLevelsMb = List<int>.filled(5, 0);
  int _bassStrength = 0;
  int _virtualizerStrength = 0;
  int _loudnessGainMb = 0;
  double _playbackSpeed = 1.0;

  static const List<int> _bandFreqsHz = [60, 230, 910, 3600, 14000];
  static const Set<String> _audioExtensions = {
    '.mp3',
    '.m4a',
    '.aac',
    '.ogg',
    '.opus',
    '.wav',
    '.flac',
  };

  @override
  Stream<NativePlayerStateEvent> get stateStream => _stateController.stream;

  @override
  Stream<String> get remoteCommandStream => _remoteCommandController.stream;

  @override
  Stream<String> get errorStream => _errorController.stream;

  Future<Player?> _ensurePlayer() async {
    if (_disposed) return null;
    if (_player != null) return _player;
    try {
      MediaKit.ensureInitialized();
      final player = Player(
        configuration: const PlayerConfiguration(
          title: 'VYRO',
        ),
      );
      _player = player;
      _attachPlayerStreams(player);
      await _applyDspFiltersToPlayer();
      await _configureGaplessProperties(player);
      return player;
    } catch (e) {
      debugPrint('[WindowsAudioPlayerService] Player init failed: $e');
      return null;
    }
  }

  void _attachPlayerStreams(Player player) {
    _playerSubs.add(
      player.stream.playing.listen((playing) {
        // mpv reports a transient stop at the end of a file that is handed
        // over gaplessly to the preloaded one: not a real pause.
        if (!playing && _pendingNext != null && !_userPaused) return;
        _isPlaying = playing;
        if (playing) _completed = false;
        _emitCurrentState();
      }),
    );
    _playerSubs.add(
      player.stream.buffering.listen((buffering) {
        _isBuffering = buffering;
        _emitCurrentState();
      }),
    );
    _playerSubs.add(
      player.stream.position.listen((pos) {
        _position = pos;
        _applyCrossfadeVolume();
        _emitCurrentState();
      }),
    );
    _playerSubs.add(
      player.stream.duration.listen((dur) {
        if (dur > Duration.zero) {
          _duration = dur;
          _emitCurrentState();
        }
      }),
    );
    _playerSubs.add(
      player.stream.completed.listen((done) {
        if (!done) return;
        // End of a file with a preloaded successor: mpv advances by itself.
        if (_pendingNext != null) return;
        final advancedAt = _advancedAt;
        if (advancedAt != null &&
            DateTime.now().difference(advancedAt) <
                const Duration(milliseconds: 1500)) {
          return;
        }
        _completed = true;
        _isPlaying = false;
        _emitCurrentState();
      }),
    );
    _playerSubs.add(player.stream.playlist.listen(_onPlaylistChanged));
    _playerSubs.add(
      player.stream.error.listen((err) {
        if (err.trim().isEmpty || _errorController.isClosed) return;
        // mpv reports a rejected `af` chain asynchronously. It is a DSP
        // problem, never a song problem: shed filters and carry on.
        if (isAudioFilterError(err)) {
          unawaited(_recoverFromAudioFilterError());
          return;
        }
        // A failing preloaded item must not swallow the real end-of-track.
        if (_pendingNext != null) unawaited(_clearPreloadedNextImpl());
        _errorController.add(err);
      }),
    );
  }

  NativePlayerStateEvent _snapshotEvent({bool autoAdvanced = false}) {
    return NativePlayerStateEvent(
      autoAdvanced: autoAdvanced,
      path: _activeLogicalPath,
      isPlaying: _isPlaying,
      isBuffering: _isBuffering,
      position: _position,
      duration: _duration,
      completed: _completed,
    );
  }

  void _emitCurrentState() {
    if (_disposed || _stateController.isClosed) return;
    _stateController.add(_snapshotEvent());
  }

  Future<Directory> _getAudioCacheDir({bool create = true}) async {
    Directory? baseDir;
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null && localAppData.isNotEmpty) {
      baseDir = Directory('$localAppData${Platform.pathSeparator}VYRO');
    } else {
      try {
        baseDir = await getApplicationSupportDirectory();
      } catch (_) {
        baseDir = Directory.systemTemp;
      }
    }
    final cacheDir =
        Directory('${baseDir.path}${Platform.pathSeparator}audio_cache');
    if (create && !await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    return cacheDir;
  }

  String _safeCacheKey(String videoId) =>
      videoId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  Future<File?> _findCachedFile(String videoId) async {
    final safe = _safeCacheKey(videoId);
    if (safe.isEmpty) return null;
    try {
      final dir = await _getAudioCacheDir();
      final candidate =
          File('${dir.path}${Platform.pathSeparator}$safe.cache');
      if (await candidate.exists() && await candidate.length() > 16384) {
        return candidate;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _pruneCacheIfNeeded(Directory dir) async {
    try {
      if (_cacheLimitMb <= 0) return;
      final maxBytes = _cacheLimitMb * 1024 * 1024;
      final entries = <({File file, int size, DateTime modified})>[];
      var total = 0;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        if (!entity.path.endsWith('.cache')) continue;
        final stat = await entity.stat();
        total += stat.size;
        entries.add((file: entity, size: stat.size, modified: stat.modified));
      }
      if (total <= maxBytes) return;
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final item in entries) {
        if (total <= maxBytes) break;
        try {
          await item.file.delete();
          total -= item.size;
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _cacheStreamToDisk({
    required String videoId,
    required String streamUrl,
    String? userAgent,
    int? maxBytes,
  }) async {
    if (!_cacheEnabled) return;
    final safe = _safeCacheKey(videoId);
    if (safe.isEmpty || _inflightCacheDownloads.contains(safe)) return;
    final existing = await _findCachedFile(videoId);
    if (existing != null) return;

    _inflightCacheDownloads.add(safe);
    final client = http.Client();
    IOSink? sink;
    File? partFile;
    try {
      final dir = await _getAudioCacheDir();
      final finalFile =
          File('${dir.path}${Platform.pathSeparator}$safe.cache');
      partFile = File('${dir.path}${Platform.pathSeparator}$safe.part');

      final req = http.Request('GET', Uri.parse(streamUrl));
      if (userAgent != null && userAgent.isNotEmpty) {
        req.headers['User-Agent'] = userAgent;
      }
      if (maxBytes != null && maxBytes > 0) {
        req.headers['Range'] = 'bytes=0-${maxBytes - 1}';
      }
      final resp = await client.send(req).timeout(const Duration(seconds: 25));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return;

      sink = partFile.openWrite();
      var received = 0;
      await for (final chunk in resp.stream) {
        if (_disposed) break;
        sink.add(chunk);
        received += chunk.length;
        if (maxBytes != null && received >= maxBytes) break;
      }
      await sink.flush();
      await sink.close();
      sink = null;

      // Promote to permanent offline `.cache` only on full stream download.
      if (maxBytes == null && !_disposed && received > 16384) {
        if (await finalFile.exists()) {
          await finalFile.delete();
        }
        await partFile.rename(finalFile.path);
        await _pruneCacheIfNeeded(dir);
      } else if (await partFile.exists()) {
        await partFile.delete();
      }
    } catch (_) {
      await sink?.close();
      if (partFile != null && await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
    } finally {
      _inflightCacheDownloads.remove(safe);
      client.close();
    }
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
    _activeLogicalPath = path;
    _completed = false;
    _position = Duration.zero;
    _duration = durationMs > 0 ? Duration(milliseconds: durationMs) : Duration.zero;
    _isBuffering = true;

    final player = await _ensurePlayer();
    if (player == null) {
      throw StateError('No se pudo inicializar el motor de audio en Windows.');
    }

    await _resetGaplessStateForNewTrack();
    await player.open(Media(path), play: true);
    if (_playbackSpeed != 1.0) {
      await player.setRate(_playbackSpeed);
    }
    _isPlaying = true;
    _isBuffering = false;
    return _snapshotEvent();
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
    _activeLogicalPath = 'ytm://$videoId';
    _completed = false;
    _position = Duration.zero;
    _duration = durationMs > 0 ? Duration(milliseconds: durationMs) : Duration.zero;
    _isBuffering = true;

    final player = await _ensurePlayer();
    if (player == null) {
      throw StateError('No se pudo inicializar el motor de audio en Windows.');
    }

    await _resetGaplessStateForNewTrack();
    final cachedFile = await _findCachedFile(videoId);
    if (cachedFile != null) {
      await player.open(Media(cachedFile.path), play: true);
    } else if (streamUrl != null && streamUrl.isNotEmpty) {
      final headers = <String, String>{
        if (userAgent != null && userAgent.isNotEmpty) 'User-Agent': userAgent,
      };
      await player.open(
        Media(streamUrl, httpHeaders: headers),
        play: true,
      );
      unawaited(
        _cacheStreamToDisk(
          videoId: videoId,
          streamUrl: streamUrl,
          userAgent: userAgent,
        ),
      );
    } else {
      throw StateError('NOT_CACHED');
    }

    if (_playbackSpeed != 1.0) {
      await player.setRate(_playbackSpeed);
    }
    _isPlaying = true;
    _isBuffering = false;
    return _snapshotEvent();
  }

  @override
  Future<List<String>> getCachedVideoIds() async {
    try {
      final dir = await _getAudioCacheDir(create: false);
      if (!dir.existsSync()) return const [];
      final ids = <String>[];
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.cache')) {
          final fileName =
              entity.uri.pathSegments.isNotEmpty ? entity.uri.pathSegments.last : '';
          final name = fileName.endsWith('.cache')
              ? fileName.substring(0, fileName.length - 6)
              : '';
          if (name.isNotEmpty) ids.add(name);
        }
      }
      return ids;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<MusicCacheStats> getMusicCacheStats() async {
    try {
      final dir = await _getAudioCacheDir(create: false);
      if (!dir.existsSync()) return MusicCacheStats(limitMb: _cacheLimitMb);
      var count = 0;
      var total = 0;
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.cache')) {
          final len = entity.lengthSync();
          if (len > 0) {
            count++;
            total += len;
          }
        }
      }
      return MusicCacheStats(
        sizeBytes: total,
        limitMb: _cacheLimitMb,
        count: count,
      );
    } catch (_) {
      return MusicCacheStats(limitMb: _cacheLimitMb);
    }
  }

  @override
  Future<void> setMusicCacheLimitMb(int limitMb) async {
    // 0 (or less) turns streaming cache writes off; existing files still play.
    _cacheEnabled = limitMb > 0;
    if (!_cacheEnabled) return;
    _cacheLimitMb = limitMb.clamp(50, 8192);
    final dir = await _getAudioCacheDir();
    await _pruneCacheIfNeeded(dir);
  }

  @override
  Future<void> clearMusicCache() async {
    try {
      final dir = await _getAudioCacheDir();
      await for (final entity in dir.list()) {
        if (entity is File) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  @override
  Future<void> prefetchStream({
    required String videoId,
    required String streamUrl,
    String? userAgent,
    int maxBytes = 196608,
  }) async {
    if (_inflightPrefetches.contains(videoId)) return;
    _inflightPrefetches.add(videoId);
    try {
      await _cacheStreamToDisk(
        videoId: videoId,
        streamUrl: streamUrl,
        userAgent: userAgent,
        maxBytes: null,
      );
    } finally {
      _inflightPrefetches.remove(videoId);
    }
  }

  @override
  Future<NativePlayerStateEvent> pause() async {
    _userPaused = true;
    await _player?.pause();
    _isPlaying = false;
    return _snapshotEvent();
  }

  @override
  Future<NativePlayerStateEvent> resume() async {
    _userPaused = false;
    await _player?.play();
    _isPlaying = true;
    return _snapshotEvent();
  }

  @override
  Future<NativePlayerStateEvent> seekTo(Duration position) async {
    await _player?.seek(position);
    _position = position;
    return _snapshotEvent();
  }

  @override
  Future<NativePlayerStateEvent> stop() async {
    _pendingNext = null;
    _userPaused = false;
    await _player?.stop();
    _isPlaying = false;
    _position = Duration.zero;
    return _snapshotEvent();
  }

  @override
  Future<List<VyroAudioTrack>> scanDirectories(List<String> directories) async {
    final seenPaths = <String>{};
    final tracks = <VyroAudioTrack>[];

    for (final rawDir in directories) {
      if (rawDir.trim().isEmpty) continue;
      final dir = Directory(rawDir);
      if (!await dir.exists()) continue;
      try {
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is! File) continue;
          final dotIdx = entity.path.lastIndexOf('.');
          final ext = dotIdx >= 0
              ? entity.path.substring(dotIdx).toLowerCase()
              : '';
          if (!_audioExtensions.contains(ext)) continue;
          if (!seenPaths.add(entity.path)) continue;

          final stat = await entity.stat();
          if (stat.size <= 1024) continue;

          final parsed = _parseTrackFromFilename(entity.path, stat);
          tracks.add(await _withFileTags(parsed));
        }
      } catch (_) {}
    }

    tracks.sort((a, b) => b.modifiedMs.compareTo(a.modifiedMs));
    return tracks;
  }

  VyroAudioTrack _parseTrackFromFilename(String filePath, FileStat stat) {
    final segments = File(filePath).uri.pathSegments;
    final rawFile = segments.isNotEmpty ? segments.last : filePath;
    final dotIdx = rawFile.lastIndexOf('.');
    final baseName =
        (dotIdx > 0 ? rawFile.substring(0, dotIdx) : rawFile).trim();
    String title = baseName;
    String? artist;
    final sepIdx = baseName.indexOf(' - ');
    if (sepIdx > 0 && sepIdx + 3 < baseName.length) {
      artist = baseName.substring(0, sepIdx).trim();
      title = baseName.substring(sepIdx + 3).trim();
    }
    return VyroAudioTrack(
      path: filePath,
      title: title.isEmpty ? baseName : title,
      artist: artist,
      sizeBytes: stat.size,
      modifiedMs: stat.modified.millisecondsSinceEpoch,
    );
  }

  @override
  Future<VyroAudioTrack?> readMetadata(String path) async {
    final file = File(path);
    if (!await file.exists()) return null;
    final stat = await file.stat();
    if (stat.size <= 0) return null;
    return _withFileTags(_parseTrackFromFilename(path, stat));
  }

  /// Name, artist and cover as written inside the file, when it has them. The
  /// cover is unpacked to a temp file so it shows without internet.
  Future<VyroAudioTrack> _withFileTags(VyroAudioTrack track) async {
    final tags = await readAudioTags(File(track.path));
    if (tags == null) return track;
    String? artworkPath;
    final cover = tags.cover;
    if (cover != null) {
      try {
        final key = md5
            .convert(
              utf8.encode(
                '${track.path}|${track.sizeBytes}|${track.modifiedMs}',
              ),
            )
            .toString();
        final art = File(
          '${Directory.systemTemp.path}${Platform.pathSeparator}vyro_art'
          '${Platform.pathSeparator}$key.jpg',
        );
        if (!await art.exists()) {
          await art.parent.create(recursive: true);
          await art.writeAsBytes(cover, flush: true);
        }
        artworkPath = art.path;
      } catch (_) {}
    }
    return track.copyWith(
      title: tags.title,
      artist: tags.artist,
      album: tags.album,
      artworkPath: artworkPath,
    );
  }

  EqualizerHardwareInfo _buildEqInfo() {
    return EqualizerHardwareInfo(
      supported: true,
      bassSupported: true,
      virtualizerSupported: false,
      loudnessSupported: true,
      enabled: _eqEnabled,
      numberOfBands: _bandFreqsHz.length,
      minLevelMb: -1500,
      maxLevelMb: 1500,
      centerFreqsHz: _bandFreqsHz,
      bandLevelsMb: List<int>.from(_bandLevelsMb),
      bassStrength: _bassStrength,
      virtualizerStrength: _virtualizerStrength,
      loudnessGainMb: _loudnessGainMb,
      playbackSpeed: _playbackSpeed,
    );
  }

  /// Filters this mpv build rejected. Silence trimming goes first (it is the
  /// default-on one); if the chain still fails, every DSP filter is dropped.
  bool _silenceFilterBroken = false;
  bool _dspFiltersBroken = false;
  bool _recoveringFilters = false;

  @visibleForTesting
  bool get debugSilenceFilterBroken => _silenceFilterBroken;
  @visibleForTesting
  bool get debugDspFiltersBroken => _dspFiltersBroken;

  Future<void> _recoverFromAudioFilterError() async {
    if (_recoveringFilters || _disposed) return;
    _recoveringFilters = true;
    try {
      if (_skipSilence && !_silenceFilterBroken) {
        _silenceFilterBroken = true;
      } else {
        _dspFiltersBroken = true;
      }
      await _applyDspFiltersToPlayer();
      final player = _player;
      if (player == null) return;
      // The failed chain can leave the current file without audio output:
      // reopen it where it was.
      final medias = player.state.playlist.medias;
      final index = player.state.playlist.index;
      if (index < 0 || index >= medias.length) return;
      final resumeAt = _position;
      final wasPlaying = _isPlaying || !_userPaused;
      await player.open(medias[index], play: wasPlaying);
      if (resumeAt > const Duration(seconds: 1)) {
        await player.seek(resumeAt);
      }
    } catch (_) {
      // Best effort: never surface a DSP failure to the user.
    } finally {
      _recoveringFilters = false;
    }
  }

  Future<void> _applyDspFiltersToPlayer() async {
    final player = _player;
    if (player == null) return;
    try {
      final filters = <String>[];
      final silenceFilter = _dspFiltersBroken || _silenceFilterBroken
          ? null
          : silenceRemoveFilter(enabled: _skipSilence);
      if (silenceFilter != null) filters.add(silenceFilter);
      if (_eqEnabled && !_dspFiltersBroken) {
        const widths = [60, 180, 700, 2600, 8000];
        for (var i = 0; i < _bandFreqsHz.length; i++) {
          final db = (_bandLevelsMb[i] / 100.0).clamp(-15.0, 15.0);
          if (db.abs() >= 0.2) {
            filters.add(
              'lavfi=[equalizer=f=${_bandFreqsHz[i]}:t=h:w=${widths[i]}:g=${db.toStringAsFixed(1)}]',
            );
          }
        }
        if (_bassStrength > 0) {
          final bassDb = (_bassStrength / 1000.0 * 9.0).clamp(0.0, 9.0);
          filters.add('lavfi=[bass=g=${bassDb.toStringAsFixed(1)}:f=85]');
        }
        if (_loudnessGainMb > 0) {
          final gainDb = (_loudnessGainMb / 100.0).clamp(0.0, 12.0);
          filters.add('lavfi=[volume=${gainDb.toStringAsFixed(1)}dB]');
        }
      }
      final nativePlatform = player.platform;
      if (nativePlatform != null) {
        try {
          await (nativePlatform as dynamic).setProperty(
            'af',
            filters.join(','),
          );
        } catch (_) {
          // Fail safe: if this mpv build rejects the silence filter, keep the
          // equalizer chain working without it.
          if (silenceFilter == null) rethrow;
          filters.remove(silenceFilter);
          await (nativePlatform as dynamic).setProperty(
            'af',
            filters.join(','),
          );
        }
      }
    } catch (_) {}
  }

  @override
  Future<EqualizerHardwareInfo> getEqualizerInfo() async => _buildEqInfo();

  @override
  Future<EqualizerHardwareInfo> setEqualizerEnabled(bool enabled) async {
    _eqEnabled = enabled;
    await _applyDspFiltersToPlayer();
    return _buildEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setEqualizerBand(int band, int levelMb) async {
    if (band >= 0 && band < _bandLevelsMb.length) {
      _bandLevelsMb[band] = levelMb.clamp(-1500, 1500);
      await _applyDspFiltersToPlayer();
    }
    return _buildEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setAllEqualizerBands(List<int> levelsMb) async {
    for (var i = 0; i < _bandLevelsMb.length && i < levelsMb.length; i++) {
      _bandLevelsMb[i] = levelsMb[i].clamp(-1500, 1500);
    }
    await _applyDspFiltersToPlayer();
    return _buildEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setBassBoost(int strength) async {
    _bassStrength = strength.clamp(0, 1000);
    await _applyDspFiltersToPlayer();
    return _buildEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setVirtualizer(int strength) async {
    _virtualizerStrength = strength.clamp(0, 1000);
    return _buildEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setLoudnessGain(int gainMb) async {
    _loudnessGainMb = gainMb.clamp(0, 2000);
    await _applyDspFiltersToPlayer();
    return _buildEqInfo();
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed.clamp(0.5, 2.0);
    await _player?.setRate(_playbackSpeed);
  }

  Future<void> _resetGaplessStateForNewTrack() async {
    _pendingNext = null;
    _fadeInFromStart = false;
    _userPaused = false;
    _advancedAt = null;
    await _restoreFullVolume();
  }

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
  }) => _preloadNextImpl(
    videoId: videoId,
    filePath: filePath,
    streamUrl: streamUrl,
    userAgent: userAgent,
    durationMs: durationMs,
  );

  @override
  Future<void> clearPreloadedNext() => _clearPreloadedNextImpl();

  @override
  Future<void> setCrossfadeSeconds(int seconds) => _setCrossfadeImpl(seconds);

  @override
  Future<void> setSkipSilenceBetweenTracks(bool enabled) async {
    if (_skipSilence == enabled) return;
    _skipSilence = enabled;
    await _applyDspFiltersToPlayer();
  }

  @override
  Future<NativePlayerStateEvent?> skipToPreloaded({bool fade = false}) =>
      _skipToPreloadedImpl(fade: fade);

  @override
  void dispose() {
    _disposed = true;
    for (final sub in _playerSubs) {
      sub.cancel();
    }
    _playerSubs.clear();
    _player?.dispose();
    _player = null;
    _stateController.close();
    _remoteCommandController.close();
    _errorController.close();
  }
}
