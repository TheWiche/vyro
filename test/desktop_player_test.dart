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
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';
import 'package:vyro/features/music_player/presentation/widgets/vyro_player_cover.dart';

import 'support/vyro_test_fakes.dart';

VyroAudioTrack _t(String id, String title, {String? thumb}) => VyroAudioTrack(
  path: 'ytm://$id',
  videoId: id,
  title: title,
  artist: 'Artista $id',
  durationMs: 200000,
  isOnlineTrack: true,
  thumbnailUrl: thumb,
);

MusicPlayerCubit _cubit() => MusicPlayerCubit(
  playerService: VyroFakePlayerService(),
  streamResolver: (vid, _) async => PlaybackStreamInfo(
    videoId: vid,
    streamUrl: 'https://cdn.example.com/$vid.m4a',
    userAgent: 'TestUA',
  ),
);

Future<void> _pump(WidgetTester tester, MusicPlayerCubit cubit) async {
  tester.view.physicalSize = const Size(1366, 768);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final dl = DownloadBloc(
    queueManager: DownloadQueueManager.isolated(manageForegroundService: false),
    useForegroundIsolate: false,
  );
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<DownloadBloc>.value(value: dl),
        BlocProvider<MusicPlayerCubit>.value(value: cubit),
      ],
      child: MaterialApp(
        theme: VyroTheme.buildDark(),
        home: const VyroNowPlayingScreen(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 4));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    VyroDevice.debugIsTv = false;
    VyroPlayerCover.debugResetCache();
  });

  testWidgets('desktop player: queue/info panel starts closed', (tester) async {
    final cubit = _cubit();
    final a = _t('a', 'Cancion A');
    await cubit.playTrack(a, queue: [a, _t('b', 'Cancion B')]);
    await _pump(tester, cubit);

    expect(find.text('Cancion A'), findsWidgets);
    expect(find.text('Información'), findsNothing);
    expect(find.byTooltip('Más opciones'), findsOneWidget);
    // The old row of seven icons is gone.
    expect(find.byTooltip('Ecualizador'), findsNothing);
    expect(find.byTooltip('Velocidad 1x'), findsNothing);
    await _finish(tester);
  });

  testWidgets('desktop player: "A continuación" opens the side panel', (
    tester,
  ) async {
    final cubit = _cubit();
    final a = _t('a', 'Cancion A');
    await cubit.playTrack(a, queue: [a, _t('b', 'Cancion B')]);
    await _pump(tester, cubit);

    await tester.tap(find.text('A continuación'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Información'), findsOneWidget);
    expect(find.text('Ocultar'), findsOneWidget);

    await tester.tap(find.text('Ocultar'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Información'), findsNothing);
    await _finish(tester);
  });

  testWidgets('desktop player: "…" menu lists the tools', (tester) async {
    final cubit = _cubit();
    final a = _t('a', 'Cancion A');
    await cubit.playTrack(a, queue: [a]);
    await _pump(tester, cubit);

    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pump(const Duration(milliseconds: 400));
    for (final label in [
      'Ecualizador',
      'Velocidad',
      'Temporizador',
      'Guardar en playlist',
      'Compartir',
      'Detalles',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await _finish(tester);
  });

  testWidgets('player cover: video frames show whole in a 16:9 card', (
    tester,
  ) async {
    Widget host(String? thumb) => MaterialApp(
      home: Center(
        child: VyroPlayerCover(
          artworkPath: null,
          thumbnailUrl: thumb,
          size: 300,
          radius: 28,
          cacheSize: 1080,
        ),
      ),
    );
    await tester.pumpWidget(
      host('https://i.ytimg.com/vi/abcdefghijk/maxresdefault.jpg'),
    );
    final card = find.byWidgetPredicate(
      (w) => w is SizedBox && w.width != null && (w.width! / w.height!) > 1.7,
    );
    expect(card, findsWidgets);

    await tester.pumpWidget(
      host('https://lh3.googleusercontent.com/abc=w544-h544-l90-rj'),
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is SizedBox &&
            w.width != null &&
            w.height != null &&
            (w.width! / w.height!) > 1.7 &&
            w.width! < 300,
      ),
      findsNothing,
    );
  });
}
