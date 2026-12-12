part of 'windows_audio_player_service.dart';

/// The preloaded next item queued in mpv's playlist.
class _WindowsPendingNext {
  final String path;
  final Media media;
  final int indexAtPreload;
  final int durationMs;
  final String? videoId;
  final String? streamUrl;
  final String? userAgent;

  const _WindowsPendingNext({
    required this.path,
    required this.media,
    required this.indexAtPreload,
    required this.durationMs,
    this.videoId,
    this.streamUrl,
    this.userAgent,
  });
}

/// Gapless hand-over and fade between songs for the Windows (media_kit)
/// backend. The next item is appended to the mpv playlist; with
/// `prefetch-playlist` + `gapless-audio` mpv opens and decodes it ahead of
/// time and switches without a gap.
extension _WindowsGapless on WindowsAudioPlayerService {
  Future<void> _configureGaplessProperties(Player player) async {
    final native = player.platform;
    if (native == null) return;
    const props = {'gapless-audio': 'yes', 'prefetch-playlist': 'yes'};
    for (final entry in props.entries) {
      try {
        await (native as dynamic).setProperty(entry.key, entry.value);
      } catch (_) {}
    }
  }

  Future<void> _removePendingFromPlaylist(Player player) async {
    final pending = _pendingNext;
    _pendingNext = null;
    if (pending == null) return;
    try {
      final playlist = player.state.playlist;
      for (var i = playlist.medias.length - 1; i > playlist.index; i--) {
        if (playlist.medias[i].uri == pending.media.uri) {
          await player.remove(i);
          break;
        }
      }
    } catch (_) {}
  }

  Future<bool> _preloadNextImpl({
    String? videoId,
    String? filePath,
    String? streamUrl,
    String? userAgent,
    int durationMs = 0,
  }) async {
    final player = _player;
    if (player == null ||
        _disposed ||
        _completed ||
        _activeLogicalPath == null) {
      return false;
    }
    Media? media;
    String? logical;
    if (filePath != null && filePath.isNotEmpty) {
      if (!await File(filePath).exists()) return false;
      media = Media(filePath);
      logical = filePath;
    } else if (videoId != null && videoId.isNotEmpty) {
      logical = 'ytm://$videoId';
      final cached = await _findCachedFile(videoId);
      if (cached != null) {
        media = Media(cached.path);
      } else if (streamUrl != null && streamUrl.isNotEmpty) {
        media = Media(
          streamUrl,
          httpHeaders: {
            if (userAgent != null && userAgent.isNotEmpty)
              'User-Agent': userAgent,
          },
        );
      }
    }
    if (media == null || logical == null || logical == _activeLogicalPath) {
      return false;
    }
    try {
      await _removePendingFromPlaylist(player);
      final indexAtPreload = player.state.playlist.index;
      await player.add(media);
      _pendingNext = _WindowsPendingNext(
        path: logical,
        media: media,
        indexAtPreload: indexAtPreload,
        durationMs: durationMs,
        videoId: videoId,
        streamUrl: streamUrl,
        userAgent: userAgent,
      );
      return true;
    } catch (_) {
      _pendingNext = null;
      return false;
    }
  }

  Future<void> _clearPreloadedNextImpl() async {
    final player = _player;
    if (player == null) {
      _pendingNext = null;
      return;
    }
    await _removePendingFromPlaylist(player);
  }

  /// mpv switched to the preloaded item by itself.
  void _onPlaylistChanged(Playlist playlist) {
    final pending = _pendingNext;
    if (pending == null || _manualSkipping) return;
    final index = playlist.index;
    if (index <= pending.indexAtPreload || index >= playlist.medias.length) {
      return;
    }
    if (playlist.medias[index].uri != pending.media.uri) return;
    _promotePending(autoAdvanced: true);
  }

  void _promotePending({required bool autoAdvanced}) {
    final pending = _pendingNext;
    if (pending == null) return;
    _pendingNext = null;
    _activeLogicalPath = pending.path;
    _completed = false;
    _position = Duration.zero;
    _duration = pending.durationMs > 0
        ? Duration(milliseconds: pending.durationMs)
        : Duration.zero;
    _isBuffering = false;
    _isPlaying = !_userPaused;
    _advancedAt = DateTime.now();
    _fadeInFromStart = autoAdvanced && _crossfadeSeconds > 0;
    final player = _player;
    if (autoAdvanced &&
        player != null &&
        !_userPaused &&
        !player.state.playing) {
      unawaited(player.play());
    }
    final videoId = pending.videoId;
    final url = pending.streamUrl;
    if (videoId != null && url != null && url.isNotEmpty) {
      unawaited(
        _cacheStreamToDisk(
          videoId: videoId,
          streamUrl: url,
          userAgent: pending.userAgent,
        ),
      );
    }
    if (autoAdvanced && !_stateController.isClosed && !_disposed) {
      _stateController.add(_snapshotEvent(autoAdvanced: true));
    }
  }

  Future<NativePlayerStateEvent?> _skipToPreloadedImpl({
    bool fade = false,
  }) async {
    final player = _player;
    if (player == null || _pendingNext == null || _disposed) return null;
    final shortFade = fade && _crossfadeSeconds > 0;
    _manualSkipping = true;
    try {
      if (shortFade) {
        await _rampVolume(player, 0, const Duration(milliseconds: 150));
      }
      _promotePending(autoAdvanced: false);
      _fadeInFromStart = false;
      await player.next();
      if (!_userPaused && !player.state.playing) await player.play();
      if (shortFade) {
        unawaited(_rampVolume(player, 100, const Duration(milliseconds: 150)));
      }
      return _snapshotEvent();
    } catch (_) {
      return null;
    } finally {
      _manualSkipping = false;
    }
  }

  Future<void> _rampVolume(Player player, double target, Duration total) async {
    const steps = 5;
    final from = _lastVolume;
    final stepDelay = Duration(milliseconds: total.inMilliseconds ~/ steps);
    for (var i = 1; i <= steps; i++) {
      final v = from + (target - from) * i / steps;
      _lastVolume = v;
      try {
        await player.setVolume(v);
      } catch (_) {}
      if (i < steps) await Future<void>.delayed(stepDelay);
    }
  }

  Future<void> _setCrossfadeImpl(int seconds) async {
    _crossfadeSeconds = seconds.clamp(0, 12);
    if (_crossfadeSeconds == 0) {
      _fadeInFromStart = false;
      await _restoreFullVolume();
    }
  }

  Future<void> _restoreFullVolume() async {
    if (_lastVolume == 100) return;
    _lastVolume = 100;
    try {
      await _player?.setVolume(100);
    } catch (_) {}
  }

  /// Drives the fade-out/fade-in volume ramp from the position stream.
  void _applyCrossfadeVolume() {
    final player = _player;
    if (player == null || _crossfadeSeconds <= 0 || _manualSkipping) return;
    final gain = crossfadeGain(
      position: _position,
      duration: _duration,
      crossfadeSeconds: _crossfadeSeconds,
      nextPreloaded: _pendingNext != null,
      fadeInFromStart: _fadeInFromStart,
    );
    if (_fadeInFromStart &&
        _position.inMilliseconds >= _crossfadeSeconds * 500) {
      _fadeInFromStart = false;
    }
    final volume = gain * 100;
    if ((volume - _lastVolume).abs() < 2 && volume < 99.9) return;
    _lastVolume = volume;
    unawaited(player.setVolume(volume).catchError((_) {}));
  }
}
