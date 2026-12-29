import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/constants/app_constants.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';

import 'support/vyro_test_fakes.dart';

class _RecordingPlayer extends VyroFakePlayerService {
  final List<String> prefetched = [];
  final List<int> limits = [];

  @override
  Future<void> setMusicCacheLimitMb(int limitMb) async => limits.add(limitMb);

  @override
  Future<void> prefetchStream({
    required String videoId,
    required String streamUrl,
    String? userAgent,
    int maxBytes = 196608,
  }) async => prefetched.add(videoId);
}

VyroAudioTrack _t(String id) => VyroAudioTrack(
  path: 'ytm://$id',
  videoId: id,
  title: 'Song $id',
  isOnlineTrack: true,
);

Future<void> _freshPrefs([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  await SettingsService.instance.initialize();
  await SettingsService.instance.reload();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    VyroDevice.debugIsTv = false;
    await _freshPrefs();
  });
  tearDown(() => VyroDevice.debugIsTv = false);

  group('Usar caché de canciones setting', () {
    test('defaults to ON on phone/desktop and OFF on TV', () async {
      expect(SettingsService.instance.isCacheEnabled(), isTrue);
      expect(SettingsService.instance.getEffectiveMusicCacheLimitMb(), 500);
      VyroDevice.debugIsTv = true;
      expect(SettingsService.instance.isCacheEnabled(), isFalse);
      expect(SettingsService.instance.getEffectiveMusicCacheLimitMb(), 0);
    });

    test(
      'existing phone user with a stored cache limit keeps cache ON',
      () async {
        await _freshPrefs({AppConstants.prefMusicCacheLimitMb: 800});
        expect(SettingsService.instance.isCacheEnabled(), isTrue);
        expect(SettingsService.instance.getEffectiveMusicCacheLimitMb(), 800);
      },
    );

    test('explicit choice persists and beats the device default', () async {
      VyroDevice.debugIsTv = true;
      await SettingsService.instance.setCacheEnabled(true);
      await SettingsService.instance.reload();
      expect(SettingsService.instance.isCacheEnabled(), isTrue);
      VyroDevice.debugIsTv = false;
      await SettingsService.instance.setCacheEnabled(false);
      await SettingsService.instance.reload();
      expect(SettingsService.instance.isCacheEnabled(), isFalse);
      expect(SettingsService.instance.hasExplicitCacheChoice, isTrue);
    });
  });

  group('MusicPlayerCubit song cache switch', () {
    late _RecordingPlayer player;

    MusicPlayerCubit build() => MusicPlayerCubit(
      playerService: player,
      streamResolver: (vid, _) async => PlaybackStreamInfo(
        videoId: vid,
        streamUrl: 'https://cdn.example.com/$vid.m4a',
        userAgent: 'UA',
      ),
    );

    setUp(() => player = _RecordingPlayer());

    Future<List<String>> prefetchRun(MusicPlayerCubit cubit) async {
      await cubit.playTrack(_t('a'), queue: [_t('a'), _t('b')]);
      cubit.addToQueue(_t('c'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
      return List.of(player.prefetched);
    }

    test('does not prefetch upcoming tracks (TV default)', () async {
      VyroDevice.debugIsTv = true;
      final cubit = build();
      expect(await prefetchRun(cubit), isEmpty);
      await cubit.close();
    });

    test('control: prefetches upcoming tracks when cache is on', () async {
      final cubit = build();
      // 'c' was added by hand, so it plays before the rest of the list.
      expect(await prefetchRun(cubit), ['c', 'b']);
      await cubit.close();
    });

    test('setCacheEnabled applies limit 0 / restores the limit live', () async {
      final cubit = build();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await cubit.setCacheEnabled(false);
      expect(SettingsService.instance.isCacheEnabled(), isFalse);
      expect(player.limits.last, 0);
      await cubit.setCacheEnabled(true);
      expect(player.limits.last, 500);
      expect(SettingsService.instance.isCacheEnabled(), isTrue);
      await cubit.close();
    });

    test('turning it off cancels a pending prefetch', () async {
      final cubit = build();
      await cubit.playTrack(_t('a'), queue: [_t('a'), _t('b')]);
      cubit.addToQueue(_t('c'));
      await cubit.setCacheEnabled(false);
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(player.prefetched, isEmpty);
      await cubit.close();
    });
  });

  group('Settings screen switch', () {
    testWidgets('shows on TV 960x540 and toggles with D-pad Select', (
      tester,
    ) async {
      VyroDevice.debugIsTv = true;
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: SettingsScreen(
            currentThemeMode: ThemeMode.dark,
            onThemeModeChanged: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      final title = find.text('Canciones guardadas al escuchar');
      await tester.scrollUntilVisible(
        title,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(title, findsOneWidget);
      expect(
        find.textContaining('Desactivada por defecto en TV'),
        findsOneWidget,
      );

      final tile = find.ancestor(
        of: title,
        matching: find.byType(SwitchListTile),
      );
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(56));
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      // Cache-size row is hidden while the cache is off.
      expect(find.text('Espacio para canciones guardadas'), findsNothing);

      Focus.of(tester.element(title)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(SettingsService.instance.isCacheEnabled(), isTrue);
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      expect(find.text('Espacio para canciones guardadas'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
