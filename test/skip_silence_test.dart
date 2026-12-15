import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/music_player/data/datasources/gapless_player_support.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab/settings_skip_silence_tile.dart';

import 'support/vyro_test_fakes.dart';

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
  });

  group('silenceRemoveFilter (mpv af entry)', () {
    test('null when disabled', () {
      expect(silenceRemoveFilter(enabled: false), isNull);
    });

    test('single lavfi silenceremove with conservative thresholds', () {
      final f = silenceRemoveFilter(enabled: true)!;
      expect(f, startsWith('lavfi=[silenceremove='));
      expect(f, endsWith(']'));
      expect(f, contains('start_periods=1'));
      expect(f, contains('start_threshold=-50dB'));
      expect(f, contains('stop_periods=-1'));
      expect(f, contains('stop_duration=2'));
      expect(f, contains('stop_threshold=-55dB'));
      expect(f, contains('detection=peak'));
      // Must be one filter: a comma would split the mpv af chain.
      expect(f.contains(','), isFalse);
    });
  });

  group('audio filter errors never stop a song', () {
    test('mpv af failures are recognised', () {
      expect(isAudioFilterError('Audio filter initialization failed'), isTrue);
      expect(isAudioFilterError('Error initializing audio filter'), isTrue);
      expect(isAudioFilterError('Failed to open https://x/audio'), isFalse);
    });

    test('raw player text never leaks URLs or paths', () {
      final url = friendlyPlayerError(
        'Failed to open https://rr1---sn.googlevideo.com/videoplayback?expire=1',
      );
      expect(url, isNot(contains('http')));
      expect(url, isNot(contains('googlevideo')));
      expect(friendlyPlayerError(r'C:\Users\x\a.mp3 broke'), isNot(contains('Users')));
      expect(friendlyPlayerError('HTTP error 403 Forbidden'), contains('venció'));
      expect(friendlyPlayerError('Sin red'), 'Sin red');
    });
  });

  group('setting', () {
    test('defaults to ON and persists', () async {
      expect(SettingsService.instance.getSkipSilenceBetweenTracks(), isTrue);
      await SettingsService.instance.setSkipSilenceBetweenTracks(false);
      expect(SettingsService.instance.getSkipSilenceBetweenTracks(), isFalse);
      await SettingsService.instance.reload();
      expect(SettingsService.instance.getSkipSilenceBetweenTracks(), isFalse);
      await SettingsService.instance.setSkipSilenceBetweenTracks(true);
      expect(SettingsService.instance.getSkipSilenceBetweenTracks(), isTrue);
    });

    test('settings row is searchable by its title', () {
      const tile = SettingsSkipSilenceTile();
      expect(tile.title, 'Omitir silencios entre canciones');
      expect(tile.subtitle, isNotEmpty);
    });
  });

  group('cubit', () {
    late VyroFakePlayerService fake;
    late MusicPlayerCubit cubit;

    setUp(() {
      fake = VyroFakePlayerService();
      cubit = MusicPlayerCubit(
        playerService: fake,
        preloadDelay: Duration.zero,
      );
    });

    tearDown(() async => cubit.close());

    test('persisted value (default ON) is applied at startup', () async {
      await _settle();
      expect(fake.skipSilenceCalls, [true]);
    });

    test('persisted OFF is applied at startup', () async {
      await cubit.close();
      await SettingsService.instance.setSkipSilenceBetweenTracks(false);
      fake = VyroFakePlayerService();
      cubit = MusicPlayerCubit(
        playerService: fake,
        preloadDelay: Duration.zero,
      );
      await _settle();
      expect(fake.skipSilenceCalls, [false]);
    });

    test('setSkipSilenceBetweenTracks applies live and persists', () async {
      await _settle();
      await cubit.setSkipSilenceBetweenTracks(false);
      expect(fake.skipSilenceCalls.last, isFalse);
      expect(SettingsService.instance.getSkipSilenceBetweenTracks(), isFalse);
      await cubit.setSkipSilenceBetweenTracks(true);
      expect(fake.skipSilenceCalls.last, isTrue);
      expect(SettingsService.instance.getSkipSilenceBetweenTracks(), isTrue);
    });
  });
}
