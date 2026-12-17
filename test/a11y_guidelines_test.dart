import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/downloader/presentation/screens/main_screen.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';
import 'package:vyro/features/music_recognition/presentation/bloc/music_recognition_cubit.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';
import 'package:vyro/shared/navigation/vyro_dock.dart';

import 'support/a11y_audit.dart';
import 'support/vyro_test_fakes.dart';

/// Flutter's accessibility guidelines on the main screens: touch targets at
/// least 48x48 dp (Android) and every tappable has a semantic label.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    VyroDevice.debugIsTv = false;
  });

  tearDown(() => VyroDevice.debugIsTv = false);

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget Function() home, {
    Size size = const Size(412, 915),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final cubit = MusicPlayerCubit(
      playerService: VyroFakePlayerService(),
      streamResolver: (vid, _) async => PlaybackStreamInfo(
        videoId: vid,
        streamUrl: 'https://cdn.example.com/$vid.m4a',
        userAgent: 'TestUA',
      ),
    );
    const t = VyroAudioTrack(
      path: 'ytm://a',
      videoId: 'a',
      title: 'Canción de prueba',
      artist: 'Artista',
      durationMs: 200000,
      isOnlineTrack: true,
    );
    await cubit.playTrack(t, queue: const [t]);
    final dl = DownloadBloc(
      queueManager: DownloadQueueManager.isolated(
        manageForegroundService: false,
      ),
      useForegroundIsolate: false,
    );
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<DownloadBloc>.value(value: dl),
          BlocProvider<MusicPlayerCubit>.value(value: cubit),
          BlocProvider<MusicRecognitionCubit>(
            create: (_) =>
                MusicRecognitionCubit(audioCapture: VyroDummyCapture()),
          ),
        ],
        child: MaterialApp(theme: VyroTheme.buildDark(), home: home()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
  }

  // Each case builds a screen and optionally navigates before auditing.
  final cases =
      <String, (Widget Function(), Future<void> Function(WidgetTester)?)>{
        'main shell · Descubrir': (
          () => MainScreen(onThemeModeChanged: (_) {}),
          null,
        ),
        'main shell · Colección': (
          () => MainScreen(onThemeModeChanged: (_) {}),
          (t) async {
            await t.tap(
              find.descendant(
                of: find.byType(VyroDock),
                matching: find.text('Colección'),
              ),
            );
            await t.pump(const Duration(milliseconds: 600));
          },
        ),
        'main shell · Descargas': (
          () => MainScreen(onThemeModeChanged: (_) {}),
          (t) async {
            await t.tap(
              find.descendant(
                of: find.byType(VyroDock),
                matching: find.text('Descargas'),
              ),
            );
            await t.pump(const Duration(milliseconds: 600));
          },
        ),
        'now playing': (() => const VyroNowPlayingScreen(), null),
        'settings': (
          () => SettingsScreen(
            currentThemeMode: ThemeMode.dark,
            onThemeModeChanged: (_) {},
          ),
          null,
        ),
      };

  // Desktop shell (side rail instead of the bottom dock).
  Future<void> openDesktopTab(WidgetTester t, String label) async {
    // TV has no downloads: the same tab is called "Guardadas" there.
    final shown = VyroDevice.isTv && label == 'Descargas' ? 'Guardadas' : label;
    await t.tap(find.text(shown).first);
    await t.pump(const Duration(milliseconds: 600));
  }

  final desktopCases =
      <String, (Widget Function(), Future<void> Function(WidgetTester)?)>{
        'desktop shell · Descubrir': (
          () => MainScreen(onThemeModeChanged: (_) {}),
          null,
        ),
        'desktop shell · Colección': (
          () => MainScreen(onThemeModeChanged: (_) {}),
          (t) => openDesktopTab(t, 'Colección'),
        ),
        'desktop shell · Descargas': (
          () => MainScreen(onThemeModeChanged: (_) {}),
          (t) => openDesktopTab(t, 'Descargas'),
        ),
        'desktop now playing': (() => const VyroNowPlayingScreen(), null),
        'desktop settings': (
          () => SettingsScreen(
            currentThemeMode: ThemeMode.dark,
            onThemeModeChanged: (_) {},
          ),
          null,
        ),
      };

  for (final entry in desktopCases.entries) {
    testWidgets('${entry.key} 1366x768: tappables are labeled and >= 48dp', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpScreen(tester, entry.value.$1, size: const Size(1366, 768));
      await entry.value.$2?.call(tester);
      final problems = auditTappables(tester);
      handle.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
      expect(problems, isEmpty, reason: '\n${problems.join('\n')}');
    });
  }

  for (final entry in desktopCases.entries.map(
    (e) => MapEntry(e.key.replaceFirst('desktop', 'tv'), e.value),
  )) {
    testWidgets('${entry.key} TV 1280x720: tappables are labeled and >= 48dp', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      VyroDevice.debugIsTv = true;
      await pumpScreen(tester, entry.value.$1, size: const Size(1280, 720));
      await entry.value.$2?.call(tester);
      final problems = auditTappables(
        tester,
        // TV content sits inside 5% overscan-safe insets.
        edgeInsets: const EdgeInsets.symmetric(horizontal: 64, vertical: 36),
      );
      handle.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
      expect(problems, isEmpty, reason: '\n${problems.join('\n')}');
    });
  }

  for (final entry in cases.entries) {
    testWidgets('${entry.key}: tappables are labeled and >= 48dp', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpScreen(tester, entry.value.$1);
      await entry.value.$2?.call(tester);
      final problems = auditTappables(tester);
      handle.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
      expect(problems, isEmpty, reason: '\n${problems.join('\n')}');
    });
  }
}
