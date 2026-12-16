part of '../settings_service.dart';

/// "Reproducción automática": when the queue runs out, VYRO keeps playing
/// similar music. Default ON. Reads are synchronous.
extension SettingsAutoplayX on SettingsService {
  bool getAutoplayEnabled() =>
      _pOrNull?.getBool(AppConstants.prefAutoplayEnabled) ?? true;

  Future<void> setAutoplayEnabled(bool enabled) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefAutoplayEnabled, enabled);
    _notifyChanged();
  }

  String? getRadioTasteJson() => _pOrNull?.getString(AppConstants.prefRadioTaste);

  Future<void> setRadioTasteJson(String json) async {
    await initialize();
    await _prefs!.setString(AppConstants.prefRadioTaste, json);
  }
}
