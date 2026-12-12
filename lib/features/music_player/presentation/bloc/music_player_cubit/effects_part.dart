part of '../music_player_cubit.dart';

/// Playback speed, sleep timer and equalizer/audio effects.
mixin _EffectsMixin on _MusicPlayerCubitBase {
  // ── Playback Speed & Sleep Timer ────────────────────────────────────────────

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    await _playerService.setPlaybackSpeed(clamped);
    await SettingsService.instance.setPlaybackSpeed(clamped);
    if (!isClosed) {
      emit(state.copyWith(playbackSpeed: clamped));
    }
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;

    if (duration == null || duration.inSeconds <= 0) {
      emit(
        state.copyWith(clearSleepTimer: true, sleepAfterCurrentTrack: false),
      );
      return;
    }

    emit(
      state.copyWith(
        sleepTimerRemainingSeconds: duration.inSeconds,
        sleepAfterCurrentTrack: false,
      ),
    );

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (isClosed) {
        timer.cancel();
        return;
      }
      final current = state.sleepTimerRemainingSeconds ?? 0;
      if (current <= 1) {
        timer.cancel();
        _sleepTimer = null;
        if (state.isPlaying) {
          unawaited(togglePlayPause());
        }
        emit(state.copyWith(clearSleepTimer: true));
      } else {
        emit(state.copyWith(sleepTimerRemainingSeconds: current - 1));
      }
    });
  }

  void setSleepAfterCurrentTrack(bool enabled) {
    if (enabled) {
      _sleepTimer?.cancel();
      _sleepTimer = null;
    }
    emit(
      state.copyWith(clearSleepTimer: enabled, sleepAfterCurrentTrack: enabled),
    );
    // "Stop after this track" must not roll into a preloaded next item.
    _refreshPreload();
  }

  // ── Equalizer & Hardware AudioFX ────────────────────────────────────────────

  Future<void> setEqualizerEnabled(bool enabled) async {
    await _playerService.setEqualizerEnabled(enabled);
    await SettingsService.instance.setEqualizerEnabled(enabled);
    if (!isClosed) {
      emit(state.copyWith(equalizerEnabled: enabled));
    }
  }

  Future<void> applyEqualizerPreset(VyroEqPreset preset) async {
    final bandsCount = state.eqCenterFreqsHz.length;
    final mapped = List<int>.generate(bandsCount, (i) {
      final srcIdx = bandsCount <= 1
          ? 0
          : ((i / (bandsCount - 1)) * (preset.gainsDb.length - 1)).round();
      final db = preset.gainsDb[srcIdx];
      return (db * 100).round().clamp(state.eqMinLevelMb, state.eqMaxLevelMb);
    });

    await _playerService.setEqualizerEnabled(true);
    await _playerService.setAllEqualizerBands(mapped);
    await _playerService.setBassBoost(preset.recommendedBass);
    await _playerService.setVirtualizer(preset.recommendedVirtualizer);

    await SettingsService.instance.setEqualizerEnabled(true);
    await SettingsService.instance.setEqualizerPreset(preset.name);
    await SettingsService.instance.setEqualizerBandsMb(mapped);
    await SettingsService.instance.setBassBoostStrength(preset.recommendedBass);
    await SettingsService.instance.setVirtualizerStrength(
      preset.recommendedVirtualizer,
    );

    if (!isClosed) {
      emit(
        state.copyWith(
          equalizerEnabled: true,
          equalizerPresetName: preset.name,
          eqBandLevelsMb: mapped,
          bassBoostStrength: preset.recommendedBass,
          virtualizerStrength: preset.recommendedVirtualizer,
        ),
      );
    }
  }

  Future<void> setEqualizerBand(int index, int levelMb) async {
    final clamped = levelMb.clamp(state.eqMinLevelMb, state.eqMaxLevelMb);
    final updated = List<int>.from(state.eqBandLevelsMb);
    if (index < 0 || index >= updated.length) return;
    updated[index] = clamped;

    emit(
      state.copyWith(
        equalizerEnabled: true,
        equalizerPresetName: 'Personalizado',
        eqBandLevelsMb: updated,
      ),
    );

    unawaited(_playerService.setEqualizerEnabled(true));
    unawaited(_playerService.setEqualizerBand(index, clamped));
    _scheduleEqPersist();
  }

  Future<void> setBassBoost(int strength) async {
    final clamped = strength.clamp(0, 1000);
    emit(state.copyWith(equalizerEnabled: true, bassBoostStrength: clamped));
    unawaited(_playerService.setEqualizerEnabled(true));
    unawaited(_playerService.setBassBoost(clamped));
    _scheduleEqPersist();
  }

  Future<void> setVirtualizer(int strength) async {
    final clamped = strength.clamp(0, 1000);
    emit(state.copyWith(equalizerEnabled: true, virtualizerStrength: clamped));
    unawaited(_playerService.setEqualizerEnabled(true));
    unawaited(_playerService.setVirtualizer(clamped));
    _scheduleEqPersist();
  }

  Future<void> setLoudnessGain(int gainMb) async {
    final clamped = gainMb.clamp(0, 1500);
    emit(state.copyWith(equalizerEnabled: true, loudnessGainMb: clamped));
    unawaited(_playerService.setEqualizerEnabled(true));
    unawaited(_playerService.setLoudnessGain(clamped));
    _scheduleEqPersist();
  }

  void _scheduleEqPersist() {
    _eqPersistTimer?.cancel();
    _eqPersistTimer = Timer(const Duration(milliseconds: 160), () {
      if (isClosed) return;
      unawaited(
        SettingsService.instance.setEqualizerEnabled(state.equalizerEnabled),
      );
      unawaited(
        SettingsService.instance.setEqualizerPreset(state.equalizerPresetName),
      );
      unawaited(
        SettingsService.instance.setEqualizerBandsMb(state.eqBandLevelsMb),
      );
      unawaited(
        SettingsService.instance.setBassBoostStrength(state.bassBoostStrength),
      );
      unawaited(
        SettingsService.instance.setVirtualizerStrength(
          state.virtualizerStrength,
        ),
      );
      unawaited(
        SettingsService.instance.setLoudnessGainMb(state.loudnessGainMb),
      );
    });
  }

  Future<void> resetEqualizer() async {
    final flat = List<int>.filled(state.eqCenterFreqsHz.length, 0);
    await _playerService.setAllEqualizerBands(flat);
    await _playerService.setBassBoost(0);
    await _playerService.setVirtualizer(0);
    await _playerService.setLoudnessGain(0);

    await SettingsService.instance.setEqualizerPreset('Plano');
    await SettingsService.instance.setEqualizerBandsMb(flat);
    await SettingsService.instance.setBassBoostStrength(0);
    await SettingsService.instance.setVirtualizerStrength(0);
    await SettingsService.instance.setLoudnessGainMb(0);

    if (!isClosed) {
      emit(
        state.copyWith(
          equalizerPresetName: 'Plano',
          eqBandLevelsMb: flat,
          bassBoostStrength: 0,
          virtualizerStrength: 0,
          loudnessGainMb: 0,
        ),
      );
    }
  }
}
