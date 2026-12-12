part of '../settings_service.dart';

/// Master "Usar caché de canciones" switch.
///
/// Covers only the on-disk cache of streamed songs (listen offline) and the
/// byte prefetch that fills it. Songs the user saved to the library are NOT
/// cache.
///
/// Default: off on Android TV (little storage), on elsewhere. An explicit
/// user choice always wins and is persisted. Reads are synchronous.
extension SettingsCacheX on SettingsService {
  /// The default applied while the user has not chosen explicitly.
  static bool get defaultCacheEnabled => !VyroDevice.isTv;

  bool isCacheEnabled() =>
      _pOrNull?.getBool(AppConstants.prefCacheEnabled) ?? defaultCacheEnabled;

  /// True once the user (or a migration) stored an explicit value.
  bool get hasExplicitCacheChoice =>
      _pOrNull?.containsKey(AppConstants.prefCacheEnabled) ?? false;

  Future<void> setCacheEnabled(bool enabled) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefCacheEnabled, enabled);
    _notifyChanged();
  }

  /// Limit handed to the player services: 0 means "do not cache".
  int getEffectiveMusicCacheLimitMb() =>
      isCacheEnabled() ? getMusicCacheLimitMb() : 0;
}
