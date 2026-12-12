part of '../settings_service.dart';

const String _envShazamRapidApiKey = String.fromEnvironment(
  'SHAZAM_RAPIDAPI_KEY',
);
const String _envShazamProxyUrl = String.fromEnvironment('SHAZAM_PROXY_URL');

/// Music recognition (ShazamAPI / proxy) preferences.
extension SettingsRecognitionX on SettingsService {
  // ─── Music Recognition (ShazamAPI / Proxy) ─────────────────────────────────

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
    final savedMonth = _pOrNull?.getString(
      AppConstants.prefRecognitionUsageMonth,
    );
    if (savedMonth != currentMonth) return 0;
    return _pOrNull?.getInt(AppConstants.prefRecognitionUsageCount) ?? 0;
  }

  Future<int> incrementRecognitionUsage([DateTime? now]) async {
    await initialize();
    final currentMonth = _currentYearMonth(now);
    final savedMonth = _prefs!.getString(
      AppConstants.prefRecognitionUsageMonth,
    );
    final nextCount =
        (savedMonth == currentMonth
            ? (_prefs!.getInt(AppConstants.prefRecognitionUsageCount) ?? 0)
            : 0) +
        1;
    await _prefs!.setString(
      AppConstants.prefRecognitionUsageMonth,
      currentMonth,
    );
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
}
