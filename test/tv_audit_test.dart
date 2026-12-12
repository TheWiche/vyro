import 'dart:io';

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
import 'package:vyro/features/downloader/presentation/screens/main_screen.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_collection_detail_screen.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';
import 'package:vyro/features/music_player/presentation/widgets/vyro_playlist_picker_sheet.dart';
import 'package:vyro/features/music_recognition/presentation/bloc/music_recognition_cubit.dart';
import 'package:vyro/features/onboarding/presentation/onboarding_screen.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';
import 'package:vyro/shared/navigation/vyro_tv_navigation.dart';
import 'package:vyro/shared/widgets/vyro_focusable.dart';

import 'support/vyro_test_fakes.dart';

/// Audit of the Android TV build: it is a music-only, remote-driven player,
/// so none of the link / download / share / video / microphone vocabulary or
/// icons may ever reach the screen, and "YouTube Music" branding is gone from
/// every user-visible string on every form factor.

const _track = VyroAudioTrack(
  path: 'ytm://audit_1',
  videoId: 'audit_1',
  title: 'Audit Track',
  artist: 'Audit Artist',
  durationMs: 215000,
  isOnlineTrack: true,
);

const _track2 = VyroAudioTrack(
  path: 'ytm://audit_2',
  videoId: 'audit_2',
  title: 'Second Track',
  artist: 'Audit Artist',
  durationMs: 180000,
  isOnlineTrack: true,
);

/// Words that must never be visible on TV (case-insensitive, whole words).
final RegExp _deny = RegExp(
  r'(?<![\p{L}])(?:guardar|descargar|enlaces?|links?|videos?|compartir|'
  r'micr[óo]fono|shazam|youtube music|yt music|mantén pulsado|desliza)'
  r'(?![\p{L}])',
  caseSensitive: false,
  unicode: true,
);

/// Icons that stand for removed features.
const List<IconData> _denyIcons = [
  Icons.download_rounded,
  Icons.download_outlined,
  Icons.download_for_offline_outlined,
  Icons.download_done_rounded,
  Icons.file_download_outlined,
  Icons.ios_share_rounded,
  Icons.share_outlined,
  Icons.share_rounded,
  Icons.link_rounded,
  Icons.add_link_rounded,
  Icons.content_paste_rounded,
  Icons.mic_rounded,
  Icons.mic_none_rounded,
  Icons.videocam_outlined,
  Icons.video_library_outlined,
  Icons.open_in_new_rounded,
];

List<String> _visibleTexts(WidgetTester tester) {
  final out = <String>[];
  for (final t in tester.widgetList<Text>(find.byType(Text))) {
    final s = t.data ?? t.textSpan?.toPlainText();
    if (s != null && s.trim().isNotEmpty) out.add(s);
  }
  for (final t in tester.widgetList<RichText>(find.byType(RichText))) {
    final s = t.text.toPlainText();
    if (s.trim().isNotEmpty) out.add(s);
  }
  return out;
}

List<String> _tooltips(WidgetTester tester) => [
  for (final t in tester.widgetList<Tooltip>(find.byType(Tooltip)))
    if (t.message != null) t.message!,
];

/// Fails when a denied word or icon is on screen.
void _audit(WidgetTester tester, String where, {bool tooltips = true}) {
  final hits = <String>[];
  for (final s in [
    ..._visibleTexts(tester),
    if (tooltips) ..._tooltips(tester),
  ]) {
    if (_deny.hasMatch(s)) hits.add(s);
  }
  expect(hits, isEmpty, reason: 'denied text on TV @ $where: $hits');
  for (final icon in _denyIcons) {
    expect(
      find.byIcon(icon),
      findsNothing,
      reason: 'denied icon $icon on TV @ $where',
    );
  }
  final ex = tester.takeException();
  expect(ex, isNull, reason: 'exception @ $where: $ex');
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void _tvView(WidgetTester tester) {
  tester.view.physicalSize = const Size(960, 540);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

MusicPlayerCubit _player() => MusicPlayerCubit(
  playerService: VyroFakePlayerService(),
  streamResolver: (vid, _) async => PlaybackStreamInfo(
    videoId: vid,
    streamUrl: 'https://cdn.example.com/$vid.m4a',
    userAgent: 'TestUA',
  ),
);

DownloadBloc _downloads() => DownloadBloc(
  queueManager: DownloadQueueManager.isolated(manageForegroundService: false),
  useForegroundIsolate: false,
);

Widget _host(MusicPlayerCubit player, DownloadBloc dl, Widget home) {
  return MultiBlocProvider(
    providers: [
      BlocProvider<DownloadBloc>.value(value: dl),
      BlocProvider<MusicPlayerCubit>.value(value: player),
      BlocProvider<MusicRecognitionCubit>(
        create: (_) => MusicRecognitionCubit(audioCapture: VyroDummyCapture()),
      ),
    ],
    child: MaterialApp(theme: VyroTheme.buildDark(), home: home),
  );
}

/// Activates a TV focus target by its label, like Select on the remote does.
/// (Used instead of a pointer tap: test fonts are ultra wide and push tabs
/// off the 960 px screen.)
Future<void> _activate(WidgetTester tester, String label) async {
  final target = find
      .ancestor(
        of: find.text(label).first,
        matching: find.byType(VyroFocusable),
      )
      .first;
  tester.widget<VyroFocusable>(target).onTap!();
  await _settle(tester);
}

Finder _railItem(String label) => find
    .descendant(of: find.byType(VyroTvRail), matching: find.text(label))
    .first;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    VyroDevice.debugIsTv = true;
  });
  tearDown(() => VyroDevice.debugIsTv = false);

  group('TV audit: nothing from the removed features is visible', () {
    testWidgets('main screen tabs, settings, queue and context menu', (
      tester,
    ) async {
      _tvView(tester);
      final player = _player();
      final dl = _downloads();
      await player.playTrack(_track, queue: const [_track, _track2]);
      await player.toggleFavorite(_track.path);
      await player.createLocalPlaylist(
        'Mi lista',
        initialTracks: const [_track],
      );

      await tester.pumpWidget(
        _host(player, dl, MainScreen(onThemeModeChanged: (_) {})),
      );
      await _settle(tester);
      _audit(tester, 'Descubrir');

      // Colección: every pane.
      await tester.tap(_railItem('Colección'));
      await _settle(tester);
      _audit(tester, 'Colección/Favoritos');
      for (final pane in ['Playlists', 'Recientes', 'Favoritos']) {
        await _activate(tester, pane);
        _audit(tester, 'Colección/$pane');
      }

      // Long-press menu of a track (Recientes).
      await _activate(tester, 'Recientes');
      final row = find.text('Audit Track');
      expect(row, findsWidgets, reason: 'the played track is in Recientes');
      {
        await tester.longPress(row.first);
        await _settle(tester);
        _audit(tester, 'track context menu');
        expect(find.text('Añadir a playlist'), findsOneWidget);
        expect(find.text('Reproducir siguiente'), findsOneWidget);
        expect(find.text('Añadir a la cola'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _settle(tester);
      }

      // Offline (library): every filter.
      await tester.tap(_railItem('Offline'));
      await _settle(tester);
      _audit(tester, 'Offline/Todo');
      for (final filter in ['Audio', 'Caché', 'Todo']) {
        final f = find.text(filter);
        if (f.evaluate().isEmpty) continue;
        await _activate(tester, filter);
        _audit(tester, 'Offline/$filter');
      }
      expect(find.text('Video'), findsNothing);

      // Queue sheet from the now bar.
      await tester.tap(_railItem('Descubrir'));
      await _settle(tester);
      await tester.tap(find.byIcon(Icons.queue_music_rounded).first);
      await _settle(tester);
      _audit(tester, 'queue sheet');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);

      // Settings (pushed from the rail).
      await tester.tap(_railItem('Ajustes'));
      await _settle(tester);
      _audit(tester, 'Ajustes');
      for (final removed in [
        'Compartir',
        'Reproductor predeterminado',
        'Carpetas de descarga',
        'Descargas y archivos',
        'Red y sistema',
      ]) {
        expect(find.text(removed), findsNothing, reason: removed);
      }
      expect(find.text('Acerca de y actualizaciones'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('playlist detail and the full player', (tester) async {
      _tvView(tester);
      final player = _player();
      final dl = _downloads();
      await player.playTrack(_track, queue: const [_track, _track2]);
      final pl = await player.createLocalPlaylist(
        'Mi lista',
        initialTracks: const [_track, _track2],
      );

      await tester.pumpWidget(
        _host(player, dl, VyroCollectionDetailScreen(localPlaylistId: pl.id)),
      );
      await _settle(tester);
      _audit(tester, 'playlist detail');
      expect(find.text('Audit Track'), findsWidgets);

      await tester.pumpWidget(_host(player, dl, const VyroNowPlayingScreen()));
      await _settle(tester);
      _audit(tester, 'now playing');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('onboarding pages', (tester) async {
      _tvView(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: VyroOnboardingScreen(isAndroid: true, onFinished: () {}),
        ),
      );
      await _settle(tester);
      _audit(tester, 'onboarding 1');
      for (var page = 2; page <= 3; page++) {
        await tester.tap(find.text('Siguiente'));
        await _settle(tester);
        _audit(tester, 'onboarding $page');
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('playlist picker names new playlists itself (no typing)', (
      tester,
    ) async {
      _tvView(tester);
      final player = _player();
      final dl = _downloads();
      await tester.pumpWidget(
        _host(
          player,
          dl,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      VyroPlaylistPickerSheet.show(context, _track),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await _settle(tester);
      _audit(tester, 'playlist picker');
      expect(find.text('Añadir a playlist'), findsOneWidget);

      await tester.tap(find.text('Nueva'));
      await _settle(tester);
      // No text field / dialog on TV: the playlist exists right away.
      expect(find.byType(TextField), findsNothing);
      expect(player.state.localPlaylists.single.name, 'Playlist 1');
      expect(
        player.state.localPlaylists.single.tracks.single.path,
        _track.path,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    });
  });

  testWidgets('control: the same audit does flag the phone settings', (
    tester,
  ) async {
    VyroDevice.debugIsTv = false;
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final player = _player();
    await tester.pumpWidget(
      _host(
        player,
        _downloads(),
        SettingsScreen(
          currentThemeMode: ThemeMode.dark,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await _settle(tester);
    final hits = [
      for (final s in _visibleTexts(tester))
        if (_deny.hasMatch(s)) s,
    ];
    expect(hits, isNotEmpty, reason: 'phone settings mention downloads/links');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('auto playlist names', () {
    test('first free "Playlist N"', () {
      expect(vyroAutoPlaylistName(const []), 'Playlist 1');
      expect(vyroAutoPlaylistName(const ['Playlist 1']), 'Playlist 2');
      expect(
        vyroAutoPlaylistName(const ['Mi lista', 'playlist 2']),
        'Playlist 3',
      );
    });
  });

  group('no "YouTube Music" branding in user-visible strings', () {
    // Files allowed to contain such a literal, with the reason. Empty on
    // purpose: attribution, if ever required, goes here.
    const allowlist = <String>{};

    final brand = RegExp(
      r'youtube\s*music|yt\s*music|ytmusic',
      caseSensitive: false,
    );
    final literal = RegExp(r"'(?:[^'\\\n]|\\.)*'" r'|"(?:[^"\\\n]|\\.)*"');

    test('lib/ has none in string literals (comments and identifiers ok)', () {
      final offenders = <String>[];
      final files = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final file in files) {
        final rel = file.path.replaceAll('\\', '/');
        if (allowlist.any(rel.endsWith)) continue;
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trim();
          if (trimmed.startsWith('//') ||
              trimmed.startsWith('import ') ||
              trimmed.startsWith('export ') ||
              trimmed.startsWith('part ')) {
            continue;
          }
          for (final m in literal.allMatches(lines[i])) {
            if (brand.hasMatch(m.group(0)!)) {
              offenders.add('$rel:${i + 1}: ${m.group(0)}');
            }
          }
        }
      }
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    });
  });
}
