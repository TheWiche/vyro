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
import 'package:vyro/features/music_recognition/presentation/bloc/music_recognition_cubit.dart';
import 'package:vyro/shared/navigation/vyro_desktop_navigation.dart';
import 'package:vyro/shared/navigation/vyro_dock.dart';

import 'support/vyro_test_fakes.dart';

/// Renders the whole shell in every theme x screen size (and with large system
/// text) and walks every destination. Any layout error (overflow, unbounded
/// constraints, ...) fails with the widget that caused it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    VyroDevice.debugIsTv = false;
  });

  final themes = <String, ThemeData Function()>{
    'light': () => VyroTheme.buildLight(),
    'dark': () => VyroTheme.buildDark(),
    'amoled': () => VyroTheme.buildDark(amoled: true),
  };

  const sizes = <String, Size>{
    'phone 360x640': Size(360, 640),
    'phone 412x915': Size(412, 915),
    'tablet 800x1280': Size(800, 1280),
    'laptop 1366x768': Size(1366, 768),
    'desktop 1920x1080': Size(1920, 1080),
  };

  const cases = <(String, Size, double)>[
    ('phone 360x640', Size(360, 640), 1.0),
    ('phone 360x640', Size(360, 640), 1.6),
    ('phone 412x915', Size(412, 915), 1.0),
    ('tablet 800x1280', Size(800, 1280), 1.0),
    ('laptop 1366x768', Size(1366, 768), 1.0),
    ('laptop 1366x768', Size(1366, 768), 1.4),
    ('desktop 1920x1080', Size(1920, 1080), 1.0),
  ];
  assert(cases.every((c) => sizes.containsKey(c.$1)));

  for (final theme in themes.entries) {
    for (final c in cases) {
      testWidgets(
        '${theme.key} · ${c.$1} · text x${c.$3}: every destination lays out',
        (tester) async {
          tester.view.physicalSize = c.$2;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final playerCubit = MusicPlayerCubit(
            playerService: VyroFakePlayerService(),
            streamResolver: (vid, _) async => PlaybackStreamInfo(
              videoId: vid,
              streamUrl: 'https://cdn.example.com/$vid.m4a',
              userAgent: 'TestUA',
            ),
          );
          final dlBloc = DownloadBloc(
            queueManager: DownloadQueueManager.isolated(
              manageForegroundService: false,
            ),
            useForegroundIsolate: false,
          );
          final recCubit = MusicRecognitionCubit(
            audioCapture: VyroDummyCapture(),
          );
          const track = VyroAudioTrack(
            path: 'ytm://m_1',
            videoId: 'm_1',
            title: 'Una canción con un título bastante largo para probar',
            artist: 'Artista con nombre largo de prueba',
            durationMs: 215000,
            isOnlineTrack: true,
          );
          await playerCubit.playTrack(track, queue: const [track]);

          final errors = <String>[];
          final previous = FlutterError.onError;
          FlutterError.onError = (d) {
            final creator = (d.informationCollector?.call() ?? [])
                .map((n) => n.toStringDeep())
                .join(' ')
                .split('\n')
                .first;
            errors.add('${d.exceptionAsString()} @ $creator');
          };

          await tester.pumpWidget(
            MultiBlocProvider(
              providers: [
                BlocProvider<DownloadBloc>(create: (_) => dlBloc),
                BlocProvider<MusicPlayerCubit>(create: (_) => playerCubit),
                BlocProvider<MusicRecognitionCubit>(create: (_) => recCubit),
              ],
              child: MaterialApp(
                theme: theme.value(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(c.$3)),
                  child: child!,
                ),
                home: MainScreen(onThemeModeChanged: (_) {}),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));

          final nav = c.$2.width >= 840
              ? find.byType(VyroDesktopSidebar)
              : find.byType(VyroDock);
          expect(nav, findsOneWidget);

          for (final label in ['Colección', 'Descargas', 'Descubrir']) {
            final target = find.descendant(of: nav, matching: find.text(label));
            if (target.evaluate().isEmpty) continue;
            await tester.tap(target.first);
            await tester.pump(const Duration(milliseconds: 500));
          }

          FlutterError.onError = previous;
          expect(errors, isEmpty, reason: errors.take(3).join('\n'));

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 4));
        },
      );
    }
  }
}
