// Visual tour: renders the real screens at phone / TV / desktop sizes with
// seeded data and writes PNGs to build/shots. Not part of the normal suite:
//   VYRO_SHOTS=1 flutter test test/tool/screenshot_tour_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/downloader/presentation/screens/main_screen.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_state.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';
import 'package:vyro/features/music_recognition/presentation/bloc/music_recognition_cubit.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';

import '../support/vyro_test_fakes.dart';

class _ShotCubit extends MusicPlayerCubit {
  _ShotCubit()
    : super(
        playerService: VyroFakePlayerService(),
        streamResolver: (vid, _) async => PlaybackStreamInfo(
          videoId: vid,
          streamUrl: 'https://cdn.example.com/$vid.m4a',
          userAgent: 'UA',
        ),
      );
  void seed(MusicPlayerState Function(MusicPlayerState s) f) => emit(f(state));
}

VyroAudioTrack _on(int i, String title, String artist) => VyroAudioTrack(
  path: 'ytm://s$i',
  videoId: 's$i',
  title: title,
  artist: artist,
  album: 'Álbum $i',
  durationMs: 190000 + i * 7000,
  isOnlineTrack: true,
);

VyroAudioTrack _local(int i, String title, String artist) => VyroAudioTrack(
  path: '/storage/music/l$i.mp3',
  title: title,
  artist: artist,
  album: 'Álbum local',
  durationMs: 200000 + i * 5000,
);

final _songs = [
  _on(1, 'Solo Por Un Beso', 'Anggie & Stratega'),
  _on(2, 'Mientras Me Curo del Cora', 'Karol G'),
  _on(3, 'La Bachata', 'Manuel Turizo'),
  _on(4, 'Ojitos Lindos', 'Bad Bunny & Bomba Estéreo'),
  _on(5, 'Cómo Dormiste?', 'Feid'),
  _on(6, 'Hawái', 'Maluma'),
  _on(7, 'Eres Mi Todo — Versión Extendida Larga', 'Chino y Nacho'),
  _on(8, 'Tití Me Preguntó', 'Bad Bunny'),
];

final _shelves = [
  YtMusicShelf(title: 'Volver a escuchar', tracks: _songs.take(6).toList()),
  YtMusicShelf(
    title: 'Álbumes para ti',
    collections: [
      for (var i = 0; i < 6; i++)
        YtMusicCollectionItem(
          browseId: 'MPREb_$i',
          title: 'Un álbum con título bastante largo $i',
          subtitle: 'Artista $i • 2024',
          type: YtMusicCollectionType.album,
        ),
    ],
  ),
  YtMusicShelf(title: 'Éxitos de hoy', tracks: _songs.reversed.toList()),
];

Future<void> _shot(
  WidgetTester tester,
  GlobalKey key,
  String profile,
  String name,
) async {
  await tester.pump(const Duration(milliseconds: 600));
  await tester.runAsync(() => GoogleFonts.pendingFonts());
  await tester.pump(const Duration(milliseconds: 300));
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/shots/$profile/$name.png')
      ..createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Widget _host(
  GlobalKey key,
  _ShotCubit player,
  DownloadBloc dl,
  Widget home, {
  double textScale = 1.0,
}) {
  return RepaintBoundary(
    key: key,
    child: MultiBlocProvider(
      providers: [
        BlocProvider<DownloadBloc>.value(value: dl),
        BlocProvider<MusicPlayerCubit>.value(value: player),
        BlocProvider<MusicRecognitionCubit>(
          create: (_) =>
              MusicRecognitionCubit(audioCapture: VyroDummyCapture()),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: VyroTheme.buildDark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
}

Future<void> _loadIcons() async {
  final file = File(
    'C:/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
  );
  if (!file.existsSync()) return;
  final loader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  await loader.load();
  const weights = {'Regular': 400, 'Medium': 500, 'SemiBold': 600, 'Bold': 700};
  for (final fam in ['Manrope', 'Inter', 'JetBrainsMono', 'PlusJakartaSans']) {
    for (final e in weights.entries) {
      final f = File('assets/google_fonts/$fam-${e.key}.ttf');
      if (!f.existsSync()) continue;
      final l = FontLoader('${fam}_${e.value}')
        ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      await l.load();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final enabled = Platform.environment['VYRO_SHOTS'] == '1';
  GoogleFonts.config.allowRuntimeFetching = false;

  final profiles = <String, (Size, bool, double)>{
    'phone': (const Size(412, 915), false, 1.0),
    'phone_small_big_text': (const Size(360, 640), false, 1.3),
    'tv': (const Size(1920, 1080), true, 1.0),
    'desktop': (const Size(1366, 768), false, 1.0),
  };

  for (final entry in profiles.entries) {
    final profile = entry.key;
    final (size, isTv, textScale) = entry.value;
    testWidgets('tour $profile', (tester) async {
      await _loadIcons();
      SharedPreferences.setMockInitialValues({});
      await SettingsService.instance.initialize();
      await SettingsService.instance.reload();
      VyroDevice.debugIsTv = isTv;
      addTearDown(() => VyroDevice.debugIsTv = false);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final player = _ShotCubit();
      final dl = DownloadBloc(
        queueManager: DownloadQueueManager.isolated(
          manageForegroundService: false,
        ),
        useForegroundIsolate: false,
      );
      player.seed(
        (s) => s.copyWith(
          discoveryShelves: _shelves,
          exploreTracks: _songs,
          libraryTracks: [
            _local(1, 'Canción local número uno', 'Artista Local'),
            _local(2, 'Otra canción guardada', 'Otro Artista'),
            ..._songs.take(4).map((t) => t.copyWith(isCachedOffline: true)),
          ],
        ),
      );
      await player.playTrack(_songs[2], queue: _songs);
      player.seed((s) => s.copyWith(position: const Duration(seconds: 62)));
      final key = GlobalKey();

      await tester.pumpWidget(
        _host(
          key,
          player,
          dl,
          MainScreen(onThemeModeChanged: (_) {}),
          textScale: textScale,
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await _shot(tester, key, profile, '01_descubrir');

      for (final (label, file) in [
        ('Colección', '02_coleccion'),
        ('Descargas', '03_offline'),
      ]) {
        final t = find.text(label);
        if (t.evaluate().isNotEmpty) {
          await tester.tap(t.first, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 600));
          await _shot(tester, key, profile, file);
        }
      }
      final guardar = find.text('Guardar por enlace');
      if (guardar.evaluate().isNotEmpty) {
        await tester.tap(guardar.first, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 700));
        await _shot(tester, key, profile, '04_guardar_enlace');
      }

      final key2 = GlobalKey();
      await tester.pumpWidget(
        _host(
          key2,
          player,
          dl,
          const VyroNowPlayingScreen(),
          textScale: textScale,
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));
      await _shot(tester, key2, profile, '05_reproductor');

      final key3 = GlobalKey();
      await tester.pumpWidget(
        _host(
          key3,
          player,
          dl,
          SettingsScreen(
            currentThemeMode: ThemeMode.dark,
            onThemeModeChanged: (_) {},
          ),
          textScale: textScale,
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));
      await _shot(tester, key3, profile, '06_ajustes');
      await player.close();
    }, skip: !enabled);
  }
}
