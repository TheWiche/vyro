part of '../settings_service.dart';

/// "Omitir silencios entre canciones": shortens long dead air at the start or
/// end of songs (and hidden-track gaps) so the next song follows fluidly.
/// Default ON on every platform. Reads are synchronous.
extension SettingsSkipSilenceX on SettingsService {
  bool getSkipSilenceBetweenTracks() =>
      _pOrNull?.getBool(AppConstants.prefSkipSilence) ?? true;

  Future<void> setSkipSilenceBetweenTracks(bool enabled) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefSkipSilence, enabled);
    _notifyChanged();
  }

  /// "Nivelar volumen entre canciones". Default ON.
  bool getNormalizeVolume() =>
      _pOrNull?.getBool(AppConstants.prefNormalizeVolume) ?? true;

  Future<void> setNormalizeVolume(bool enabled) async {
    await initialize();
    await _prefs!.setBool(AppConstants.prefNormalizeVolume, enabled);
    _notifyChanged();
  }
}
