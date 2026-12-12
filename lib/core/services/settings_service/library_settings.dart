part of '../settings_service.dart';

/// Music library, equalizer, cache, playlists, radio and update preferences.
extension SettingsLibraryX on SettingsService {
  // ─── Internal Music Player Library ─────────────────────────────────────────

  List<String> getFavoriteTrackPaths() {
    return _pOrNull?.getStringList(AppConstants.prefFavoriteTrackPaths) ??
        const [];
  }

  Future<bool> toggleFavoriteTrackPath(String path) async {
    await initialize();
    final current = List<String>.from(getFavoriteTrackPaths());
    final isFav = current.contains(path);
    if (isFav) {
      current.remove(path);
    } else {
      current.add(path);
    }
    await _prefs!.setStringList(AppConstants.prefFavoriteTrackPaths, current);
    _notifyChanged();
    return !isFav;
  }

  List<String> getRecentTrackPaths() {
    return _pOrNull?.getStringList(AppConstants.prefRecentTrackPaths) ??
        const [];
  }

  Future<void> recordRecentTrackPath(String path) async {
    await initialize();
    final current = List<String>.from(getRecentTrackPaths());
    current.remove(path);
    current.insert(0, path);
    if (current.length > 30) {
      current.removeRange(30, current.length);
    }
    await _prefs!.setStringList(AppConstants.prefRecentTrackPaths, current);
    _notifyChanged();
  }

  // ─── Equalizer & Audio Effects ─────────────────────────────────────────────

  bool getEqualizerEnabled() =>
      _pOrNull?.getBool(AppConstants.prefEqEnabled) ?? false;

  Future<void> setEqualizerEnabled(bool value) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefEqEnabled, value);
    _notifyChanged();
  }

  String getEqualizerPreset() =>
      _pOrNull?.getString(AppConstants.prefEqPreset) ?? 'Plano';

  Future<void> setEqualizerPreset(String name) async {
    await initialize();
    await _prefs!.setString(AppConstants.prefEqPreset, name);
    _notifyChanged();
  }

  List<int> getEqualizerBandsMb() {
    final raw = _pOrNull?.getStringList(AppConstants.prefEqBands);
    if (raw == null || raw.isEmpty) return const [0, 0, 0, 0, 0];
    final parsed = raw.map((e) => int.tryParse(e) ?? 0).toList();
    return parsed.isEmpty ? const [0, 0, 0, 0, 0] : parsed;
  }

  Future<void> setEqualizerBandsMb(List<int> bandsMb) async {
    await initialize();
    await _prefs!.setStringList(
      AppConstants.prefEqBands,
      bandsMb.map((e) => e.toString()).toList(),
    );
    _notifyChanged();
  }

  int getBassBoostStrength() =>
      (_pOrNull?.getInt(AppConstants.prefEqBassBoost) ?? 0).clamp(0, 1000);

  Future<void> setBassBoostStrength(int strength) async {
    await initialize();
    await _prefs!.setInt(AppConstants.prefEqBassBoost, strength.clamp(0, 1000));
    _notifyChanged();
  }

  int getVirtualizerStrength() =>
      (_pOrNull?.getInt(AppConstants.prefEqVirtualizer) ?? 0).clamp(0, 1000);

  Future<void> setVirtualizerStrength(int strength) async {
    await initialize();
    await _prefs!.setInt(
      AppConstants.prefEqVirtualizer,
      strength.clamp(0, 1000),
    );
    _notifyChanged();
  }

  int getLoudnessGainMb() =>
      (_pOrNull?.getInt(AppConstants.prefEqLoudness) ?? 0).clamp(0, 1500);

  Future<void> setLoudnessGainMb(int gainMb) async {
    await initialize();
    await _prefs!.setInt(AppConstants.prefEqLoudness, gainMb.clamp(0, 1500));
    _notifyChanged();
  }

  double getPlaybackSpeed() =>
      (_pOrNull?.getDouble(AppConstants.prefPlaybackSpeed) ?? 1.0).clamp(
        0.5,
        2.0,
      );

  Future<void> setPlaybackSpeed(double speed) async {
    await initialize();
    await _prefs!.setDouble(
      AppConstants.prefPlaybackSpeed,
      speed.clamp(0.5, 2.0),
    );
    _notifyChanged();
  }

  // ─── YT Music Streaming & Offline Cache ────────────────────────────────────

  int getMusicCacheLimitMb() =>
      (_pOrNull?.getInt(AppConstants.prefMusicCacheLimitMb) ?? 500).clamp(
        100,
        4096,
      );

  Future<void> setMusicCacheLimitMb(int limitMb) async {
    await initialize();
    await _prefs!.setInt(
      AppConstants.prefMusicCacheLimitMb,
      limitMb.clamp(100, 4096),
    );
    _notifyChanged();
  }

  StreamingAudioQuality getStreamingQuality() {
    final raw = _pOrNull?.getString(AppConstants.prefStreamingQuality);
    return StreamingAudioQuality.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => StreamingAudioQuality.auto,
    );
  }

  Future<void> setStreamingQuality(StreamingAudioQuality quality) async {
    await initialize();
    await _prefs!.setString(AppConstants.prefStreamingQuality, quality.name);
    _notifyChanged();
  }

  Map<String, Map<String, dynamic>> getCachedYtMusicTracks() {
    final raw = _pOrNull?.getString(AppConstants.prefCachedYtMusicTracks);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final result = <String, Map<String, dynamic>>{};
      for (final entry in decoded.entries) {
        if (entry.key is String && entry.value is Map) {
          result[entry.key as String] = Map<String, dynamic>.from(
            entry.value as Map,
          );
        }
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  Future<void> saveCachedYtMusicTrack(
    String videoId,
    Map<String, dynamic> trackJson,
  ) async {
    if (videoId.trim().isEmpty) return;
    await initialize();
    final current = Map<String, Map<String, dynamic>>.from(
      getCachedYtMusicTracks(),
    );
    current[videoId] = {
      ...trackJson,
      'videoId': videoId,
      'isOnlineTrack': true,
      'isCachedOffline': true,
      if ((trackJson['modifiedMs'] as num? ?? 0) <= 0)
        'modifiedMs': DateTime.now().millisecondsSinceEpoch,
    };
    await _prefs!.setString(
      AppConstants.prefCachedYtMusicTracks,
      jsonEncode(current),
    );
    _notifyChanged();
  }

  Future<void> pruneCachedYtMusicTracks(
    Set<String> activeCachedVideoIds,
  ) async {
    await initialize();
    final current = Map<String, Map<String, dynamic>>.from(
      getCachedYtMusicTracks(),
    );
    final before = current.length;
    current.removeWhere((key, _) => !activeCachedVideoIds.contains(key));
    if (current.length != before) {
      await _prefs!.setString(
        AppConstants.prefCachedYtMusicTracks,
        jsonEncode(current),
      );
      _notifyChanged();
    }
  }

  Future<void> clearCachedYtMusicTracks() async {
    await initialize();
    await _prefs!.remove(AppConstants.prefCachedYtMusicTracks);
    _notifyChanged();
  }

  // ─── Local Custom Playlists ────────────────────────────────────────────────

  List<Map<String, dynamic>> getLocalPlaylists() {
    final raw = _pOrNull?.getString(AppConstants.prefLocalPlaylists);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveLocalPlaylists(List<Map<String, dynamic>> playlists) async {
    await initialize();
    await _prefs!.setString(
      AppConstants.prefLocalPlaylists,
      jsonEncode(playlists),
    );
    _notifyChanged();
  }

  // ─── Auto Radio / Similar Tracks ───────────────────────────────────────────

  bool getAutoRadioSimilar() {
    return _pOrNull?.getBool(AppConstants.prefAutoRadioSimilar) ?? true;
  }

  Future<void> setAutoRadioSimilar(bool enabled) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefAutoRadioSimilar, enabled);
    _notifyChanged();
  }

  // ─── App Updates (GitHub Releases) ─────────────────────────────────────────

  bool getAutoCheckUpdates() {
    return _pOrNull?.getBool(AppConstants.prefAutoCheckUpdates) ?? true;
  }

  Future<void> setAutoCheckUpdates(bool enabled) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefAutoCheckUpdates, enabled);
    _notifyChanged();
  }

  String getSkippedUpdateVersion() {
    return (_pOrNull?.getString(AppConstants.prefSkippedUpdateVersion) ?? '')
        .trim();
  }

  Future<void> setSkippedUpdateVersion(String version) async {
    await initialize();
    final trimmed = version.trim();
    if (trimmed.isEmpty) {
      await _prefs!.remove(AppConstants.prefSkippedUpdateVersion);
    } else {
      await _prefs!.setString(AppConstants.prefSkippedUpdateVersion, trimmed);
    }
    _notifyChanged();
  }
}
