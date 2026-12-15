part of '../settings_service.dart';

/// Desktop window behaviour. Reads are synchronous.
extension SettingsWindowX on SettingsService {
  /// Ask "¿Cerrar VYRO?" before the window closes. Default ON.
  bool getConfirmClose() =>
      _pOrNull?.getBool(AppConstants.prefConfirmClose) ?? true;

  Future<void> setConfirmClose(bool enabled) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefConfirmClose, enabled);
    _notifyChanged();
  }
}
