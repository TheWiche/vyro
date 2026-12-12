import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';
import 'package:vyro/shared/widgets/vyro_autoplay_toggle.dart';

import 'support/vyro_test_fakes.dart';

Map<String, dynamic> _panelTrack(String videoId, String title) => {
  'playlistPanelVideoRenderer': {
    'videoId': videoId,
    'title': {
      'runs': [
        {'text': title},
      ],
    },
    'shortBylineText': {
      'runs': [
        {'text': 'Artist'},
      ],
    },
    'lengthText': {
      'runs': [
        {'text': '3:15'},
      ],
    },
  },
};

VyroAudioTrack _t(String id) => VyroAudioTrack(
  path: 'ytm://$id',
  videoId: id,
  title: 'Song $id',
  isOnlineTrack: true,
);

class _Rig {
  _Rig({Completer<void>? gate}) {
    final client = MockClient((req) async {
      requests++;
      if (gate != null) await gate.future;
      return http.Response(
        jsonEncode({
          'contents': [
            _panelTrack('seed', 'Seed'),
            _panelTrack('sim_1', 'Similar 1'),
            _panelTrack('sim_2', 'Similar 2'),
          ],
        }),
        200,
      );
    });
    player = VyroFakePlayerService();
    cubit = MusicPlayerCubit(
      playerService: player,
      ytMusicService: YtMusicService(client: client),
      streamResolver: (vid, _) async => PlaybackStreamInfo(
        videoId: vid,
        streamUrl: 'https://cdn.example.com/$vid.m4a',
        userAgent: 'UA',
      ),
    );
  }

  int requests = 0;
  late final VyroFakePlayerService player;
  late final MusicPlayerCubit cubit;

  List<String?> get ids =>
      cubit.state.queue.map((t) => t.effectiveVideoId).toList();
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 80));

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

  group('Reproducción automática: cubit', () {
    test(
      'ON (default): playing a lone stream track appends similar music',
      () async {
        final rig = _Rig();
        expect(rig.cubit.state.autoplayEnabled, isTrue);
        await rig.cubit.playTrack(_t('seed'), queue: [_t('seed')]);
        await _settle();
        expect(rig.requests, greaterThan(0));
        expect(rig.ids, ['seed', 'sim_1', 'sim_2']);
        await rig.cubit.close();
      },
    );

    test('OFF: playTrack fetches and appends nothing', () async {
      await SettingsService.instance.setAutoplayEnabled(false);
      final rig = _Rig();
      expect(rig.cubit.state.autoplayEnabled, isFalse);
      await rig.cubit.playTrack(_t('seed'), queue: [_t('seed')]);
      await _settle();
      expect(rig.requests, 0);
      expect(rig.ids, ['seed']);
      await rig.cubit.close();
    });

    test('OFF: queue ends normally at the last track (no fetch)', () async {
      final rig = _Rig();
      await rig.cubit.setAutoplayEnabled(false);
      await rig.cubit.playTrack(_t('a'), queue: [_t('a'), _t('b')]);
      await _settle();
      rig.player.emitCompleted('ytm://a');
      await _settle();
      expect(rig.cubit.state.currentTrack?.effectiveVideoId, 'b');
      rig.player.emitCompleted('ytm://b');
      await _settle();
      expect(rig.requests, 0);
      expect(rig.ids, ['a', 'b']);
      expect(rig.cubit.state.currentTrack?.effectiveVideoId, 'b');
      expect(rig.cubit.state.isPlaying, isFalse);
      await rig.cubit.close();
    });

    test('OFF: repeat-all still wraps around without fetching', () async {
      final rig = _Rig();
      await rig.cubit.setAutoplayEnabled(false);
      await rig.cubit.playTrack(_t('a'), queue: [_t('a'), _t('b')]);
      rig.cubit.cycleRepeatMode();
      expect(rig.cubit.state.repeatMode, VyroRepeatMode.all);
      await rig.cubit.nextTrack();
      rig.player.emitCompleted('ytm://b');
      await _settle();
      expect(rig.cubit.state.currentTrack?.effectiveVideoId, 'a');
      expect(rig.requests, 0);
      await rig.cubit.close();
    });

    test('ON at queue end completes into appended similar track', () async {
      final rig = _Rig();
      await rig.cubit.setAutoplayEnabled(false);
      await rig.cubit.playTrack(_t('seed'), queue: [_t('seed')]);
      await _settle();
      expect(rig.ids, ['seed']);
      // Switching ON while parked at the end fetches more right away.
      await rig.cubit.setAutoplayEnabled(true);
      await _settle();
      expect(rig.ids, ['seed', 'sim_1', 'sim_2']);
      await rig.cubit.close();
    });

    test('turning OFF keeps already-appended items', () async {
      final rig = _Rig();
      await rig.cubit.playTrack(_t('seed'), queue: [_t('seed')]);
      await _settle();
      await rig.cubit.setAutoplayEnabled(false);
      expect(rig.ids, ['seed', 'sim_1', 'sim_2']);
      await rig.cubit.close();
    });

    test('turning OFF cancels an in-flight fetch', () async {
      final gate = Completer<void>();
      final rig = _Rig(gate: gate);
      await rig.cubit.playTrack(_t('seed'), queue: [_t('seed')]);
      await _settle();
      expect(rig.requests, greaterThan(0));
      expect(rig.cubit.state.isLoadingRadio, isTrue);

      await rig.cubit.setAutoplayEnabled(false);
      expect(rig.cubit.state.isLoadingRadio, isFalse);
      gate.complete();
      await _settle();
      expect(rig.ids, ['seed']);
      expect(rig.cubit.state.isLoadingRadio, isFalse);
      await rig.cubit.close();
    });

    test('choice persists across cubits and in settings', () async {
      final rig = _Rig();
      await rig.cubit.setAutoplayEnabled(false);
      expect(SettingsService.instance.getAutoplayEnabled(), isFalse);
      await SettingsService.instance.reload();
      expect(SettingsService.instance.getAutoplayEnabled(), isFalse);
      final again = _Rig();
      expect(again.cubit.state.autoplayEnabled, isFalse);
      await again.cubit.setAutoplayEnabled(true);
      expect(SettingsService.instance.getAutoplayEnabled(), isTrue);
      await rig.cubit.close();
      await again.cubit.close();
    });
  });

  group('Reproducción automática: UI', () {
    testWidgets('Settings row shows on TV (>=56dp) and toggles with D-pad', (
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

      final title = find.text('Reproducción automática');
      await tester.scrollUntilVisible(
        title,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(title, findsOneWidget);
      expect(
        find.text('Cuando se acaba la cola, VYRO sigue con música parecida'),
        findsOneWidget,
      );
      final tile = find.ancestor(
        of: title,
        matching: find.byType(SwitchListTile),
      );
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(56));
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);

      Focus.of(tester.element(title)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(SettingsService.instance.getAutoplayEnabled(), isFalse);
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('VyroAutoplayToggle: TV-sized, focusable, toggles the cubit', (
      tester,
    ) async {
      VyroDevice.debugIsTv = true;
      final cubit = MusicPlayerCubit(playerService: VyroFakePlayerService());
      addTearDown(cubit.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: Scaffold(
            body: Center(
              child: BlocProvider.value(
                value: cubit,
                child: const VyroAutoplayToggle(autofocus: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final toggle = find.byType(VyroAutoplayToggle);
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(56));
      expect(find.text('Reproducción automática'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      final sem = tester.getSemantics(find.byType(VyroAutoplaySwitch));
      expect(sem.label, 'Reproducción automática');

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(cubit.state.autoplayEnabled, isFalse);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      await tester.tap(toggle);
      await tester.pump();
      expect(cubit.state.autoplayEnabled, isTrue);
    });

    testWidgets('VyroAutoplayToggle is at least 48dp on phone', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: Scaffold(
            body: Center(
              child: VyroAutoplaySwitch(value: true, onChanged: (_) {}),
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(VyroAutoplaySwitch)).height,
        greaterThanOrEqualTo(48),
      );
    });
  });

  group('Reproducción automática: strings', () {
    String libText() {
      final buf = StringBuffer();
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is File && f.path.endsWith('.dart')) {
          buf.writeln(f.readAsStringSync());
        }
      }
      return buf.toString();
    }

    test('new name present, old user-visible radio strings gone', () {
      final text = libText();
      expect(text, contains('Reproducción automática'));
      expect(
        text,
        contains('Cuando se acaba la cola, VYRO sigue con música parecida'),
      );
      expect(text, contains('Seguirá con música parecida'));
      for (final old in [
        'Radio similar',
        'Radio automática',
        'radio similar',
        'Iniciar radio',
      ]) {
        expect(text.contains(old), isFalse, reason: 'found old string "$old"');
      }
    });
  });
}
