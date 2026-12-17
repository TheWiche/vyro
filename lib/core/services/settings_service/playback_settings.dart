part of '../settings_service.dart';

/// Allowed "Transición entre canciones" values in seconds (0 = gapless only).
const List<int> kCrossfadeOptionsSeconds = [0, 3, 6, 9, 12];

/// Mix length used until the listener picks another one.
const int kDefaultCrossfadeSeconds = 12;

/// Snaps an arbitrary value to the closest allowed crossfade option.
int normalizeCrossfadeSeconds(int value) {
  var best = kCrossfadeOptionsSeconds.first;
  for (final option in kCrossfadeOptionsSeconds) {
    if ((option - value).abs() < (best - value).abs()) best = option;
  }
  return best;
}

/// Transition between songs. Gapless playback itself is always on; this only
/// controls how far songs overlap (default 12 s, "Sin fundido" = 0 stays
/// available and is respected once chosen). Reads are synchronous.
extension SettingsPlaybackX on SettingsService {
  int getCrossfadeSeconds() => normalizeCrossfadeSeconds(
    _pOrNull?.getInt(AppConstants.prefCrossfadeSeconds) ??
        kDefaultCrossfadeSeconds,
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
