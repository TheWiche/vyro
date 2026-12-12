part of '../settings_service.dart';

const String _prefOnboardingState = 'pref_vyro_onboarding_v1';
const String _onboardingPending = 'pending';
const String _onboardingDone = 'done';

/// First-run welcome flow state.
///
/// Stored as a single string key: `pending` (fresh install, flow shown but not
/// finished) or `done`. Upgrade vs. fresh install is decided conservatively:
/// if ANY preference already exists when the key is first resolved, the user
/// is an existing user and the flow is marked done silently.
extension SettingsOnboardingX on SettingsService {
  /// Resolves (and persists) whether the welcome flow must be shown now.
  /// Call once at startup, before other services write preferences.
  Future<bool> resolveOnboardingNeeded() async {
    await initialize();
    final prefs = _prefs!;
    final state = prefs.getString(_prefOnboardingState);
    if (state == _onboardingDone) return false;
    if (state == _onboardingPending) return true;
    if (prefs.getKeys().isNotEmpty) {
      await prefs.setString(_prefOnboardingState, _onboardingDone);
      return false;
    }
    await prefs.setString(_prefOnboardingState, _onboardingPending);
    return true;
  }

  bool get isOnboardingDone =>
      _pOrNull?.getString(_prefOnboardingState) == _onboardingDone;

  Future<void> setOnboardingDone() async {
    await initialize();
    await _prefs!.setString(_prefOnboardingState, _onboardingDone);
  }
}
