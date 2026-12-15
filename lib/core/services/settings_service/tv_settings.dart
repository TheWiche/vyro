part of '../settings_service.dart';

/// Android TV only: how much screen edge stays clear of content.
extension SettingsTvX on SettingsService {
  VyroTvMargin getTvMargin() =>
      VyroTvMargin.parse(_pOrNull?.getString(AppConstants.prefTvMargin));

  Future<void> setTvMargin(VyroTvMargin margin) async {
    await initialize();
    await _prefs!.setString(AppConstants.prefTvMargin, margin.name);
    VyroDevice.tvMargin = margin;
    _notifyChanged();
  }
}
