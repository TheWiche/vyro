part of '../settings_service.dart';

/// Allowed "Transición entre canciones" values in seconds (0 = gapless only).
const List<int> kCrossfadeOptionsSeconds = [0, 3, 6, 9, 12];

/// Snaps an arbitrary value to the closest allowed crossfade option.
int normalizeCrossfadeSeconds(int value) {
  var best = kCrossfadeOptionsSeconds.first;
  for (final option in kCrossfadeOptionsSeconds) {
    if ((option - value).abs() < (best - value).abs()) best = option;
  }
  return best;
}

/// Transition between songs. Gapless playback itself is always on; this only
/// controls the optional fade (default 0 = no fade). Reads are synchronous.
extension SettingsPlaybackX on SettingsService {
  int getCrossfadeSeconds() => normalizeCrossfadeSeconds(
    _pOrNull?.getInt(AppConstants.prefCrossfadeSeconds) ?? 0,
  );

  Future<void> setCrossfadeSeconds(int seconds) async {
    await initialize();
    await _prefs!.setInt(
      AppConstants.prefCrossfadeSeconds,
      normalizeCrossfadeSeconds(seconds),
    );
    _notifyChanged();
  }
}
