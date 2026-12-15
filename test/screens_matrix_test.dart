import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';
import 'package:vyro/features/music_recognition/presentation/bloc/music_recognition_cubit.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';

import 'support/vyro_test_fakes.dart';

VyroAudioTrack _t(String id, String title) => VyroAudioTrack(
  path: 'ytm://$id',
  videoId: id,
  title: title,
  artist: 'Artista $id',
  durationMs: 200000,
  isOnlineTrack: true,
);

MusicPlayerCubit _cubit() => MusicPlayerCubit(
  playerService: VyroFakePlayerService(),
  streamResolver: (vid, _) async => PlaybackStreamInfo(
    videoId: vid,
    streamUrl: 'https://cdn.example.com/$vid.m4a',
    userAgent: 'TestUA',
  ),
);

Widget _app(
  ThemeData theme,
  MusicPlayerCubit cubit,
  Widget home, {
  double textScale = 1.0,
}) {
  final dl = DownloadBloc(
    queueManager: DownloadQueueManager.isolated(manageForegroundService: false),
    useForegroundIsolate: false,
  );
  return MultiBlocProvider(
    providers: [
      BlocProvider<DownloadBloc>.value(value: dl),
      BlocProvider<MusicPlayerCubit>.value(value: cubit),
      BlocProvider<MusicRecognitionCubit>(
        create: (_) => MusicRecognitionCubit(audioCapture: VyroDummyCapture()),
      ),
    ],
    child: MaterialApp(
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    VyroDevice.debugIsTv = false;
  });
  tearDown(() => VyroDevice.debugIsTv = false);

  final themes = <String, ThemeData Function()>{
    'light': () => VyroTheme.buildLight(),
    'dark': () => VyroTheme.buildDark(),
    'amoled': () => VyroTheme.buildDark(amoled: true),
  };
  const cases = <(Size, double)>[
    (Size(360, 640), 1.0),
    (Size(360, 640), 1.6),
    (Size(800, 1280), 1.0),
    (Size(1366, 768), 1.0),
    (Size(1920, 1080), 1.0),
  ];

  for (final theme in themes.entries) {
    for (final c in cases) {
      for (final screen in ['player', 'settings']) {
        testWidgets(
          '$screen · ${theme.key} · ${c.$1.width.toInt()}x${c.$1.height.toInt()} · text x${c.$2}',
          (tester) async {
            tester.view.physicalSize = c.$1;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(() {
              tester.view.resetPhysicalSize();
              tester.view.resetDevicePixelRatio();
            });
            final cubit = _cubit();
            final a = _t('a', 'Primera canción con título largo de prueba');
            await cubit.playTrack(
              a,
              queue: [a, _t('b', 'Segunda'), _t('c', 'Tercera')],
            );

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
              _app(
                theme.value(),
                cubit,
                screen == 'player'
                    ? const VyroNowPlayingScreen()
                    : SettingsScreen(
                        currentThemeMode: ThemeMode.dark,
                        onThemeModeChanged: (_) {},
                      ),
                textScale: c.$2,
              ),
            );
            await tester.pump(const Duration(milliseconds: 500));

            FlutterError.onError = previous;
            expect(errors, isEmpty, reason: errors.take(3).join('\n'));
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(seconds: 4));
          },
        );
      }
    }
  }

  testWidgets('TV: queue row lifts, moves with Up/Down, drops or cancels', (
    tester,
  ) async {
    VyroDevice.debugIsTv = true;
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final cubit = _cubit();
    final a = _t('a', 'Cancion A');
    await cubit.playTrack(
      a,
      queue: [
        a,
        _t('b', 'Cancion B'),
        _t('c', 'Cancion C'),
        _t('d', 'Cancion D'),
      ],
    );

    await tester.pumpWidget(
      _app(VyroTheme.buildDark(), cubit, const VyroNowPlayingScreen()),
    );
    await tester.pump(const Duration(milliseconds: 600));

    List<String> order() => cubit.state.queue.map((t) => t.title).toList();
    expect(order(), ['Cancion A', 'Cancion B', 'Cancion C', 'Cancion D']);

    // The calm TV player hides the queue until the controls are revealed.
    expect(find.text('Cancion B'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Cancion B'), findsWidgets);
    const hint = 'Sube o baja la canción';

    // Lift B (its "Mover de lugar" button; Select on the row plays it).
    await tester.tap(find.byTooltip('Mover de lugar').at(1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining(hint), findsWidgets);

    // Move it down one position, then drop with Select.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 300));
    expect(order(), ['Cancion A', 'Cancion C', 'Cancion B', 'Cancion D']);
    expect(find.textContaining(hint), findsNothing);

    // Lift again, move up, then cancel: the original order is restored.
    await tester.tap(find.byTooltip('Mover de lugar').at(2));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    expect(order(), ['Cancion A', 'Cancion C', 'Cancion B', 'Cancion D']);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
