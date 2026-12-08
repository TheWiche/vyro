import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../../features/downloader/data/models/download_task.dart';

enum ShareBehavior {
  modal,
  autoDownload,
  openApp,
}

enum AudioFileFormat {
  mp3,
  m4a,
  webm,
}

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

enum VideoFormatPreference {
  auto,
  mp4,
  webm,
}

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

enum DuplicateFilePolicy {
  rename,
  overwrite,
}

enum StreamingAudioQuality {
  auto,
  high,
  medium,
  low,
}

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

/// SettingsService — singleton wrapper around SharedPreferences.
/// Stores and retrieves user-facing app preferences across isolates.
class SettingsService {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  SharedPreferences? _prefs;

  /// Increments whenever any preference changes so listeners stay synced.
  final ValueNotifier<int> changesNotifier = ValueNotifier<int>(0);

  Future<void> initialize() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  /// Reloads preferences from disk (essential when reading from background Isolate).
  Future<void> reload() async {
    await initialize();
    await _prefs?.reload();
  }

  bool get isInitialized => _prefs != null;

  SharedPreferences? get _pOrNull => _prefs;

  void _notifyChanged() {
    changesNotifier.value++;
  }

  // ─── Theme, AMOLED & Animations ────────────────────────────────────────────

  ThemeMode getThemeMode() {
    final raw = _pOrNull?.getString(AppConstants.prefThemeMode);
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await initialize();
    final raw = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs!.setString(AppConstants.prefThemeMode, raw);
    _notifyChanged();
  }

  bool getAmoledDark() {
    return _pOrNull?.getBool(AppConstants.prefAmoledDark) ?? false;
  }

  Future<void> setAmoledDark(bool value) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefAmoledDark, value);
    _notifyChanged();
  }

  bool getReduceAnimations() {
    return _pOrNull?.getBool(AppConstants.prefReduceAnimations) ?? false;
  }

  Future<void> setReduceAnimations(bool value) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefReduceAnimations, value);
    _notifyChanged();
  }

  // ─── Preferred Media Players ───────────────────────────────────────────────

  String? getAudioPlayerPackage() {
    final val = _pOrNull?.getString(AppConstants.prefAudioPlayerPackage)?.trim();
    return (val == null || val.isEmpty) ? null : val;
  }

  String? getAudioPlayerName() {
    final val = _pOrNull?.getString(AppConstants.prefAudioPlayerName)?.trim();
    return (val == null || val.isEmpty) ? null : val;
  }

  Future<void> setAudioPlayer({String? packageName, String? appName}) async {
    await initialize();
    if (packageName == null || packageName.trim().isEmpty) {
      await _prefs!.remove(AppConstants.prefAudioPlayerPackage);
      await _prefs!.remove(AppConstants.prefAudioPlayerName);
    } else {
      await _prefs!.setString(
        AppConstants.prefAudioPlayerPackage,
        packageName.trim(),
      );
      if (appName != null && appName.trim().isNotEmpty) {
        await _prefs!.setString(
          AppConstants.prefAudioPlayerName,
          appName.trim(),
        );
      }
    }
    _notifyChanged();
  }

  String? getVideoPlayerPackage() {
    final val = _pOrNull?.getString(AppConstants.prefVideoPlayerPackage)?.trim();
    return (val == null || val.isEmpty) ? null : val;
  }

  String? getVideoPlayerName() {
    final val = _pOrNull?.getString(AppConstants.prefVideoPlayerName)?.trim();
    return (val == null || val.isEmpty) ? null : val;
  }

  Future<void> setVideoPlayer({String? packageName, String? appName}) async {
    await initialize();
    if (packageName == null || packageName.trim().isEmpty) {
      await _prefs!.remove(AppConstants.prefVideoPlayerPackage);
      await _prefs!.remove(AppConstants.prefVideoPlayerName);
    } else {
      await _prefs!.setString(
        AppConstants.prefVideoPlayerPackage,
        packageName.trim(),
      );
      if (appName != null && appName.trim().isNotEmpty) {
        await _prefs!.setString(
          AppConstants.prefVideoPlayerName,
          appName.trim(),
        );
      }
    }
    _notifyChanged();
  }

  // ─── Default Format & Quality ──────────────────────────────────────────────

  MediaType getDefaultMediaType() {
    final raw = _pOrNull?.getString(AppConstants.prefDefaultMediaType);
    return switch (raw) {
      'video' => MediaType.video,
      'audio' => MediaType.audio,
      _ => MediaType.audio,
    };
  }

  Future<void> setDefaultMediaType(MediaType type) async {
    await initialize();
    final raw = type == MediaType.video ? 'video' : 'audio';
    await _prefs!.setString(AppConstants.prefDefaultMediaType, raw);
    _notifyChanged();
  }

  VideoQuality getDefaultQuality() {
    final raw = _pOrNull?.getString(AppConstants.prefDefaultQuality);
    return switch (raw) {
      'best' => VideoQuality.best,
      'p2160' => VideoQuality.p2160,
      'p1440' => VideoQuality.p1440,
      'p1080' => VideoQuality.p1080,
      'p720' => VideoQuality.p720,
      'p480' => VideoQuality.p480,
      'p360' => VideoQuality.p360,
      'p240' => VideoQuality.p240,
      'p144' => VideoQuality.p144,
      _ => VideoQuality.best,
    };
  }

  Future<void> setDefaultQuality(VideoQuality quality) async {
    await initialize();
    await _prefs!.setString(AppConstants.prefDefaultQuality, quality.name);
    _notifyChanged();
  }

  VideoFormatPreference getDefaultVideoFormat() {
    final raw = _pOrNull?.getString(AppConstants.prefDefaultVideoFormat);
    return switch (raw) {
      'mp4' => VideoFormatPreference.mp4,
      'webm' => VideoFormatPreference.webm,
      _ => VideoFormatPreference.auto,
    };
  }

  Future<void> setDefaultVideoFormat(VideoFormatPreference format) async {
    await initialize();
    await _prefs!.setString(AppConstants.prefDefaultVideoFormat, format.name);
    _notifyChanged();
  }

  // ─── Share Modal Behavior ──────────────────────────────────────────────────

  ShareBehavior getShareBehavior() {
    final raw = _pOrNull?.getString(AppConstants.prefShareBehavior);
    return switch (raw) {
      'auto_download' => ShareBehavior.autoDownload,
      'open_app' => ShareBehavior.openApp,
      _ => ShareBehavior.modal,
    };
  }

  Future<void> setShareBehavior(ShareBehavior behavior) async {
    await initialize();
    final raw = switch (behavior) {
      ShareBehavior.modal => 'modal',
      ShareBehavior.autoDownload => 'auto_download',
      ShareBehavior.openApp => 'open_app',
    };
    await _prefs!.setString(AppConstants.prefShareBehavior, raw);
    _notifyChanged();
  }

  bool getAutoCloseShareModal() {
    return _pOrNull?.getBool(AppConstants.prefAutoCloseShareModal) ?? true;
  }

  Future<void> setAutoCloseShareModal(bool value) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefAutoCloseShareModal, value);
    _notifyChanged();
  }

  // ─── Download Directories (Separate Audio & Video) ─────────────────────────

  String? getAudioDownloadPath() {
    final path = _pOrNull?.getString(AppConstants.prefAudioDownloadPath)?.trim();
    return (path == null || path.isEmpty) ? null : path;
  }

  Future<void> setAudioDownloadPath(String? path) async {
    await initialize();
    if (path == null || path.trim().isEmpty) {
      await _prefs!.remove(AppConstants.prefAudioDownloadPath);
    } else {
      await _prefs!.setString(AppConstants.prefAudioDownloadPath, path.trim());
    }
    _notifyChanged();
  }

  String? getVideoDownloadPath() {
    final path = _pOrNull?.getString(AppConstants.prefVideoDownloadPath)?.trim();
    return (path == null || path.isEmpty) ? null : path;
  }

  Future<void> setVideoDownloadPath(String? path) async {
    await initialize();
    if (path == null || path.trim().isEmpty) {
      await _prefs!.remove(AppConstants.prefVideoDownloadPath);
    } else {
      await _prefs!.setString(AppConstants.prefVideoDownloadPath, path.trim());
    }
    _notifyChanged();
  }

  // ─── File & Naming Options ─────────────────────────────────────────────────

  AudioFileFormat getAudioFormat() {
    final raw = _pOrNull?.getString(AppConstants.prefAudioFormat);
    return switch (raw) {
      'm4a' => AudioFileFormat.m4a,
      'webm' || 'opus' => AudioFileFormat.webm,
      _ => AudioFileFormat.mp3,
    };
  }

  Future<void> setAudioFormat(AudioFileFormat format) async {
    await initialize();
    await _prefs!.setString(AppConstants.prefAudioFormat, format.name);
    _notifyChanged();
  }

  DuplicateFilePolicy getDuplicatePolicy() {
    final raw = _pOrNull?.getString(AppConstants.prefDuplicatePolicy);
    return raw == 'overwrite'
        ? DuplicateFilePolicy.overwrite
        : DuplicateFilePolicy.rename;
  }

  Future<void> setDuplicatePolicy(DuplicateFilePolicy policy) async {
    await initialize();
    await _prefs!.setString(
      AppConstants.prefDuplicatePolicy,
      policy == DuplicateFilePolicy.overwrite ? 'overwrite' : 'rename',
    );
    _notifyChanged();
  }

  bool getIncludeAuthorInFilename() {
    return _pOrNull?.getBool(AppConstants.prefIncludeAuthorInFilename) ?? false;
  }

  Future<void> setIncludeAuthorInFilename(bool value) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefIncludeAuthorInFilename, value);
    _notifyChanged();
  }

  bool getScanMediaLibrary() {
    return _pOrNull?.getBool(AppConstants.prefScanMediaLibrary) ?? true;
  }

  Future<void> setScanMediaLibrary(bool value) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefScanMediaLibrary, value);
    _notifyChanged();
  }

  // ─── Queue, Network & History ──────────────────────────────────────────────

  bool getWifiOnly() {
    return _pOrNull?.getBool(AppConstants.prefWifiOnly) ?? false;
  }

  Future<void> setWifiOnly(bool value) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefWifiOnly, value);
    _notifyChanged();
  }

  int getMaxConcurrentDownloads() {
    final val = _pOrNull?.getInt(AppConstants.prefMaxConcurrentDownloads) ??
        AppConstants.defaultMaxConcurrentDownloads;
    return val.clamp(1, 4);
  }

  Future<void> setMaxConcurrentDownloads(int value) async {
    await initialize();
    await _prefs!.setInt(AppConstants.prefMaxConcurrentDownloads, value.clamp(1, 4));
    _notifyChanged();
  }

  bool getSaveDownloadHistory() {
    return _pOrNull?.getBool(AppConstants.prefSaveDownloadHistory) ?? true;
  }

  Future<void> setSaveDownloadHistory(bool value) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefSaveDownloadHistory, value);
    _notifyChanged();
  }

  // ─── Music Recognition (ShazamAPI / Proxy) ─────────────────────────────────

  static const String _envShazamRapidApiKey = String.fromEnvironment(
    'SHAZAM_RAPIDAPI_KEY',
  );
  static const String _envShazamProxyUrl = String.fromEnvironment(
    'SHAZAM_PROXY_URL',
  );

  bool get hasCompileTimeShazamKey => _envShazamRapidApiKey.trim().isNotEmpty;

  bool get hasCompileTimeShazamProxy => _envShazamProxyUrl.trim().isNotEmpty;

  ShazamApiProvider getShazamProvider() {
    if (hasCompileTimeShazamProxy && !hasCompileTimeShazamKey) {
      return ShazamApiProvider.customProxy;
    }
    final raw = _pOrNull?.getString(AppConstants.prefShazamProvider);
    return switch (raw) {
      'rapidApiShazamFree' => ShazamApiProvider.rapidApiShazamFree,
      'rapidApiShazamCore' => ShazamApiProvider.rapidApiShazamCore,
      'customProxy' => ShazamApiProvider.customProxy,
      _ => ShazamApiProvider.rapidApiShazam,
    };
  }

  Future<void> setShazamProvider(ShazamApiProvider provider) async {
    await initialize();
    await _prefs!.setString(AppConstants.prefShazamProvider, provider.name);
    _notifyChanged();
  }

  String? getStoredShazamApiKey() {
    final raw = _pOrNull?.getString(AppConstants.prefShazamRapidApiKey)?.trim();
    return (raw == null || raw.isEmpty) ? null : raw;
  }

  /// Resolves RapidAPI key from `--dart-define` first, then user settings.
  String? getEffectiveShazamApiKey() {
    final envKey = _envShazamRapidApiKey.trim();
    if (envKey.isNotEmpty) return envKey;
    return getStoredShazamApiKey();
  }

  Future<void> setShazamApiKey(String? key) async {
    await initialize();
    final trimmed = key?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _prefs!.remove(AppConstants.prefShazamRapidApiKey);
    } else {
      await _prefs!.setString(AppConstants.prefShazamRapidApiKey, trimmed);
    }
    _notifyChanged();
  }

  String? getShazamProxyUrl() {
    final stored = _pOrNull?.getString(AppConstants.prefShazamProxyUrl)?.trim();
    if (stored != null && stored.isNotEmpty) return stored;
    final envProxy = _envShazamProxyUrl.trim();
    return envProxy.isEmpty ? null : envProxy;
  }

  Future<void> setShazamProxyUrl(String? url) async {
    await initialize();
    final trimmed = url?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _prefs!.remove(AppConstants.prefShazamProxyUrl);
    } else {
      await _prefs!.setString(AppConstants.prefShazamProxyUrl, trimmed);
    }
    _notifyChanged();
  }

  bool hasValidRecognitionConfig() {
    final provider = getShazamProvider();
    if (provider == ShazamApiProvider.customProxy) {
      final proxy = getShazamProxyUrl();
      return proxy != null && proxy.startsWith('http');
    }
    final key = getEffectiveShazamApiKey();
    return key != null && key.isNotEmpty;
  }

  String _currentYearMonth([DateTime? now]) {
    final d = now ?? DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  }

  int getRecognitionUsageCount([DateTime? now]) {
    final currentMonth = _currentYearMonth(now);
    final savedMonth = _pOrNull?.getString(AppConstants.prefRecognitionUsageMonth);
    if (savedMonth != currentMonth) return 0;
    return _pOrNull?.getInt(AppConstants.prefRecognitionUsageCount) ?? 0;
  }

  Future<int> incrementRecognitionUsage([DateTime? now]) async {
    await initialize();
    final currentMonth = _currentYearMonth(now);
    final savedMonth = _prefs!.getString(AppConstants.prefRecognitionUsageMonth);
    final nextCount =
        (savedMonth == currentMonth ? (_prefs!.getInt(AppConstants.prefRecognitionUsageCount) ?? 0) : 0) + 1;
    await _prefs!.setString(AppConstants.prefRecognitionUsageMonth, currentMonth);
    await _prefs!.setInt(AppConstants.prefRecognitionUsageCount, nextCount);
    _notifyChanged();
    return nextCount;
  }

  Future<void> resetRecognitionUsage() async {
    await initialize();
    await _prefs!.setString(
      AppConstants.prefRecognitionUsageMonth,
      _currentYearMonth(),
    );
    await _prefs!.setInt(AppConstants.prefRecognitionUsageCount, 0);
    _notifyChanged();
  }

  List<String> getRecognitionHistoryRaw() {
    return _pOrNull?.getStringList(AppConstants.prefRecognitionHistory) ??
        const [];
  }

  Future<void> setRecognitionHistoryRaw(List<String> items) async {
    await initialize();
    await _prefs!.setStringList(AppConstants.prefRecognitionHistory, items);
    _notifyChanged();
  }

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
    await _prefs!
        .setInt(AppConstants.prefEqVirtualizer, strength.clamp(0, 1000));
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
      (_pOrNull?.getDouble(AppConstants.prefPlaybackSpeed) ?? 1.0)
          .clamp(0.5, 2.0);

  Future<void> setPlaybackSpeed(double speed) async {
    await initialize();
    await _prefs!.setDouble(AppConstants.prefPlaybackSpeed, speed.clamp(0.5, 2.0));
    _notifyChanged();
  }

  // ─── YT Music Streaming & Offline Cache ────────────────────────────────────

  int getMusicCacheLimitMb() =>
      (_pOrNull?.getInt(AppConstants.prefMusicCacheLimitMb) ?? 500)
          .clamp(100, 4096);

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
          result[entry.key as String] =
              Map<String, dynamic>.from(entry.value as Map);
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

  Future<void> pruneCachedYtMusicTracks(Set<String> activeCachedVideoIds) async {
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
