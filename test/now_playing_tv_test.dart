import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_colors.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/now_playing/now_playing_queue.dart';
import 'package:vyro/features/music_player/presentation/screens/now_playing/now_playing_controls.dart';
import 'package:vyro/features/music_player/presentation/screens/now_playing/now_playing_tv_controls.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';
import 'package:vyro/features/music_player/presentation/widgets/vyro_timeline_bar.dart';
import 'package:vyro/shared/navigation/vyro_tv_navigation.dart';
import 'package:vyro/shared/widgets/vyro_track_waveform.dart';

import 'support/a11y_audit.dart';
import 'support/vyro_test_fakes.dart';

VyroAudioTrack _t(String id, String title) => VyroAudioTrack(
  path: 'ytm://$id',
  videoId: id,
  title: title,
  artist: 'Artista $id',
  durationMs: 200000,
  isOnlineTrack: true,
);

Future<MusicPlayerCubit> _cubit({int index = 0}) async {
  final cubit = MusicPlayerCubit(
    playerService: VyroFakePlayerService(),
    streamResolver: (vid, _) async => PlaybackStreamInfo(
      videoId: vid,
      streamUrl: 'https://cdn.example.com/$vid.m4a',
      userAgent: 'TestUA',
    ),
  );
  final queue = [_t('a', 'Primera'), _t('b', 'Segunda'), _t('c', 'Tercera')];
  await cubit.playTrack(queue[index], queue: queue);
  return cubit;
}

Widget _app(
  MusicPlayerCubit cubit, {
  Widget home = const VyroNowPlayingScreen(),
  double textScale = 1.0,
}) => BlocProvider<MusicPlayerCubit>.value(
  value: cubit,
  child: MaterialApp(
    theme: VyroTheme.buildDark(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: VyroMediaKeys(child: child!),
    ),
    home: home,
  ),
);

void _view(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// Controllers animate from the first frame after they start, so every step
/// needs one frame plus the elapsed time.
Future<void> _settle(WidgetTester tester, [int ms = 700]) async {
  await tester.pump(); // builds; controllers start on the next frame
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(Duration(milliseconds: ms));
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await _settle(tester);
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 4));
}

bool _focusIn<T extends Widget>() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<T>() !=
    null;

Finder get _skipForward =>
    find.byWidgetPredicate((w) => w is NowPlayingTvSkipButton && w.forward);
Finder get _skipBack =>
    find.byWidgetPredicate((w) => w is NowPlayingTvSkipButton && !w.forward);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    VyroDevice.debugIsTv = false;
  });
  tearDown(() => VyroDevice.debugIsTv = false);

  group('TV calm mode', () {
    setUp(() => VyroDevice.debugIsTv = true);

    testWidgets('shows only cover, title, artist and progress', (tester) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Primera'), findsOneWidget);
      expect(find.text('Artista a'), findsOneWidget);
      expect(find.text('00:00'), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
      expect(find.byTooltip('Aleatorio'), findsNothing);
      expect(find.byTooltip('Repetir'), findsNothing);
      expect(find.byTooltip('Más opciones'), findsNothing);
      expect(find.byType(NowPlayingTvSkipButton), findsNothing);
      expect(find.byType(NowPlayingDesktopQueue), findsNothing);
      // Read-only line: no scrubbable waveform, no blur.
      expect(find.byType(VyroTrackWaveform), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      await _dispose(tester);
    });

    testWidgets('Select reveals the controls on Play; they auto-hide', (
      tester,
    ) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));

      await _key(tester, LogicalKeyboardKey.select);
      expect(find.byTooltip('Anterior'), findsOneWidget);
      expect(find.byTooltip('Siguiente'), findsOneWidget);
      expect(find.byTooltip('Más opciones'), findsOneWidget);
      expect(_skipBack, findsOneWidget);
      expect(_skipForward, findsOneWidget);
      expect(find.byType(NowPlayingDesktopQueue), findsOneWidget);
      expect(_focusIn<VyroPlayMorphButton>(), isTrue, reason: 'focus on Play');

      // Still there before the idle timeout...
      await tester.pump(const Duration(seconds: 5));
      expect(find.byTooltip('Anterior'), findsOneWidget);
      // ...and gone after it (plus the fade).
      await tester.pump(const Duration(seconds: 2));
      await _settle(tester);
      expect(find.byType(IconButton), findsNothing);
      expect(find.byType(NowPlayingTvSkipButton), findsNothing);
      expect(find.byType(NowPlayingDesktopQueue), findsNothing);

      // Reveal again with Down.
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(find.byTooltip('Anterior'), findsOneWidget);
      await _dispose(tester);
    });

    testWidgets('key presses restart the idle countdown', (tester) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      await _key(tester, LogicalKeyboardKey.select);

      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 4));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      expect(find.byTooltip('Anterior'), findsOneWidget);
      await _dispose(tester);
    });

    testWidgets('never hides while the queue is focused or a row is lifted', (
      tester,
    ) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      await _key(tester, LogicalKeyboardKey.select);

      // Lift a queue row (its "Mover" button): focus now lives in the queue.
      await tester.tap(find.byTooltip('Mover de lugar').at(1));
      await _settle(tester, 300);
      expect(find.textContaining('Sube o baja'), findsWidgets);
      await tester.pump(const Duration(seconds: 8));
      expect(find.byTooltip('Anterior'), findsOneWidget);

      // Drop it: focus stays on the row (queue section) -> still no hide.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await _settle(tester, 300);
      await tester.pump(const Duration(seconds: 8));
      expect(find.byTooltip('Anterior'), findsOneWidget);
      await _dispose(tester);
    });

    testWidgets('Right from Play stays on the transport row', (tester) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      await _key(tester, LogicalKeyboardKey.select); // reveal on Play
      expect(_focusIn<VyroPlayMorphButton>(), isTrue);

      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusIn<NowPlayingTvSkipButton>(), isTrue, reason: '+10 s');
      expect(_focusIn<NowPlayingDesktopQueue>(), isFalse);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusIn<VyroPlayMorphButton>(), isTrue, reason: 'back on Play');
      await _dispose(tester);
    });

    testWidgets('queue row actions are reachable with Right / Left', (
      tester,
    ) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      await _key(tester, LogicalKeyboardKey.select); // reveal on Play

      await _key(tester, LogicalKeyboardKey.arrowDown); // into the queue
      String? focusedLabel() {
        final ctx = FocusManager.instance.primaryFocus?.context;
        if (ctx == null) return null;
        String? label;
        ctx.visitAncestorElements((e) {
          final w = e.widget;
          if (w is Semantics && w.properties.label != null) {
            label = w.properties.label;
            return false;
          }
          return true;
        });
        return label;
      }

      expect(focusedLabel(), isNot('Mover de lugar'));
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedLabel(), 'Mover de lugar');
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedLabel(), 'Quitar de la cola');
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedLabel(), 'Mover de lugar');
      await _dispose(tester);
    });

    testWidgets('+10 s / -10 s buttons seek through the player', (
      tester,
    ) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await cubit.seekTo(const Duration(seconds: 60));
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      await _key(tester, LogicalKeyboardKey.select);

      expect(tester.getSize(_skipForward), const Size(48, 48));
      expect(tester.getSize(_skipBack), const Size(48, 48));

      await tester.tap(_skipForward);
      await tester.pump();
      expect(cubit.state.position, const Duration(seconds: 70));
      await tester.tap(_skipBack);
      await tester.tap(_skipBack);
      await tester.pump();
      expect(cubit.state.position, const Duration(seconds: 50));

      // Remote: Right from Play lands on +10 s, Select steps once.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_focusIn<NowPlayingTvSkipButton>(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(cubit.state.position, const Duration(seconds: 60));

      // Clamped at both ends.
      await cubit.seekTo(const Duration(seconds: 4));
      await tester.tap(_skipBack);
      await tester.pump();
      expect(cubit.state.position, Duration.zero);
      await cubit.seekTo(const Duration(seconds: 195));
      await tester.tap(_skipForward);
      await tester.pump();
      expect(cubit.state.position, const Duration(seconds: 200));
      await _dispose(tester);
    });

    testWidgets('Left/Right on the progress line never seeks in calm mode', (
      tester,
    ) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await cubit.seekTo(const Duration(seconds: 60));
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(cubit.state.position, const Duration(seconds: 60));
      await _dispose(tester);
    });

    testWidgets('media keys reveal the controls and still act', (tester) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byTooltip('Anterior'), findsNothing);

      await _key(tester, LogicalKeyboardKey.mediaTrackNext);
      expect(cubit.state.currentIndex, 1);
      expect(find.byTooltip('Anterior'), findsOneWidget);
      expect(find.text('Segunda'), findsWidgets);

      await cubit.seekTo(const Duration(seconds: 30));
      await _key(tester, LogicalKeyboardKey.mediaFastForward);
      expect(cubit.state.position, const Duration(seconds: 40));
      await _dispose(tester);
    });

    testWidgets('"Más opciones" swaps the queue for the tools', (tester) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      await _key(tester, LogicalKeyboardKey.select);
      expect(find.byTooltip('Aleatorio'), findsNothing);

      await tester.tap(find.byTooltip('Más opciones'));
      await _settle(tester);
      expect(find.byTooltip('Aleatorio'), findsOneWidget);
      expect(find.byTooltip('Repetir'), findsOneWidget);
      expect(find.byTooltip('Ecualizador'), findsOneWidget);
      expect(find.byType(NowPlayingDesktopQueue), findsNothing);

      await tester.tap(find.byTooltip('Aleatorio'));
      await tester.pump();
      expect(cubit.state.shuffleEnabled, isTrue);
      await _dispose(tester);
    });

    testWidgets('Back hides the controls first, then leaves the screen', (
      tester,
    ) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(
        _app(
          cubit,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => VyroNowPlayingScreen.open(context),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(VyroNowPlayingScreen), findsOneWidget);

      await _key(tester, LogicalKeyboardKey.select);
      expect(find.byTooltip('Anterior'), findsOneWidget);

      await tester.binding.handlePopRoute(); // Back #1: hides the controls
      await _settle(tester);
      expect(find.byType(VyroNowPlayingScreen), findsOneWidget);
      expect(find.byTooltip('Anterior'), findsNothing);

      await tester.binding.handlePopRoute(); // Back #2: pops the screen
      await _settle(tester);
      expect(find.byType(VyroNowPlayingScreen), findsNothing);
      await _dispose(tester);
    });

    testWidgets('Escape behaves like Back; a lifted row owns Back', (
      tester,
    ) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await tester.pumpWidget(
        _app(
          cubit,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => VyroNowPlayingScreen.open(context),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await _key(tester, LogicalKeyboardKey.select);

      // Lift a row; Back cancels the move and keeps the controls.
      await tester.tap(find.byTooltip('Mover de lugar').at(1));
      await _settle(tester, 300);
      await tester.binding.handlePopRoute();
      await _settle(tester, 300);
      expect(find.byType(VyroNowPlayingScreen), findsOneWidget);
      expect(find.byTooltip('Anterior'), findsOneWidget);
      expect(find.textContaining('Sube o baja'), findsNothing);

      await _key(tester, LogicalKeyboardKey.escape); // hides controls
      expect(find.byTooltip('Anterior'), findsNothing);
      expect(find.byType(VyroNowPlayingScreen), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape); // leaves
      expect(find.byType(VyroNowPlayingScreen), findsNothing);
      await _dispose(tester);
    });

    testWidgets('revealed controls pass the a11y audit (48 dp targets)', (
      tester,
    ) async {
      _view(tester, const Size(1280, 720));
      final handle = tester.ensureSemantics();
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      await _key(tester, LogicalKeyboardKey.select);

      final problems = auditTappables(
        tester,
        edgeInsets: const EdgeInsets.symmetric(horizontal: 64, vertical: 36),
      );
      expect(problems, isEmpty, reason: problems.join('\n'));
      for (final f in [
        find.byTooltip('Anterior'),
        find.byTooltip('Siguiente'),
        find.byTooltip('Más opciones'),
        _skipBack,
        _skipForward,
      ]) {
        final size = tester.getSize(f.first);
        expect(size.width, greaterThanOrEqualTo(48), reason: '$f');
        expect(size.height, greaterThanOrEqualTo(48), reason: '$f');
      }
      expect(find.bySemanticsLabel('Retroceder 10 segundos'), findsOneWidget);
      expect(find.bySemanticsLabel('Adelantar 10 segundos'), findsOneWidget);
      handle.dispose();
      await _dispose(tester);
    });

    for (final size in const [
      Size(960, 540),
      Size(1280, 720),
      Size(1920, 1080),
    ]) {
      testWidgets(
        'lays out without overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          _view(tester, size);

          final cubit = await _cubit();
          await cubit.seekTo(const Duration(seconds: 190)); // next-up visible
          await tester.pumpWidget(_app(cubit));
          await tester.pump(const Duration(milliseconds: 600));
          expect(find.text('Siguiente'), findsOneWidget);

          await _key(tester, LogicalKeyboardKey.select);
          await tester.tap(find.byTooltip('Más opciones'));
          await _settle(tester);
          await tester.tap(find.byTooltip('Ocultar opciones'));
          await _settle(tester);
          await cubit.togglePlayPause();
          await _settle(tester);

          expect(tester.takeException(), isNull);
          await _dispose(tester);
        },
      );
    }

    testWidgets('lays out with 160% text at 960x540', (tester) async {
      _view(tester, const Size(960, 540));
      final cubit = await _cubit();
      final reports = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => reports.add(d.toString());
      try {
        await tester.pumpWidget(_app(cubit, textScale: 1.6));
        await tester.pump(const Duration(milliseconds: 600));
        await _key(tester, LogicalKeyboardKey.select);
      } finally {
        FlutterError.onError = previous;
      }
      expect(reports, isEmpty, reason: reports.join('\n---\n'));
      await _dispose(tester);
    });

    testWidgets('timeline bar is read-only on TV', (tester) async {
      _view(tester, const Size(1280, 720));
      final cubit = await _cubit();
      await cubit.seekTo(const Duration(seconds: 60));
      await tester.pumpWidget(
        BlocProvider<MusicPlayerCubit>.value(
          value: cubit,
          child: MaterialApp(
            theme: VyroTheme.buildDark(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 600,
                  child: Builder(
                    builder: (context) =>
                        VyroTimelineBar(tokens: VyroThemeTokens.of(context)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tapAt(tester.getCenter(find.byType(VyroTimelineBar)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(cubit.state.position, const Duration(seconds: 60));
      await _dispose(tester);
    });

    for (final width in [620.0, 932.0]) {
      testWidgets('TV now bar at ${width.toInt()} dp wide', (tester) async {
        _view(tester, const Size(1280, 720));
        final cubit = await _cubit();
        await tester.pumpWidget(
          BlocProvider<MusicPlayerCubit>.value(
            value: cubit,
            child: MaterialApp(
              theme: VyroTheme.buildDark(),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.bottomLeft,
                  child: SizedBox(
                    width: width,
                    child: VyroTvNowBar(
                      onOpenFullPlayer: () {},
                      onOpenQueue: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(
          find.byType(NowPlayingTvSkipButton),
          width >= 860 ? findsNWidgets(2) : findsNothing,
        );
        await _dispose(tester);
      });
    }
  });

  group('Next-up card', () {
    Future<void> pumpAt(
      WidgetTester tester,
      MusicPlayerCubit cubit,
      Size size, {
      double scale = 1.0,
    }) async {
      _view(tester, size);
      await tester.pumpWidget(_app(cubit, textScale: scale));
      await tester.pump(const Duration(milliseconds: 600));
    }

    Future<void> seekTo(
      WidgetTester tester,
      MusicPlayerCubit cubit,
      int seconds,
    ) async {
      await cubit.seekTo(Duration(seconds: seconds));
      await _settle(tester, 500);
    }

    for (final c in const [
      ('phone', Size(360, 640), false, 1.6),
      ('desktop', Size(1280, 800), false, 1.6),
      ('tv 960x540', Size(960, 540), true, 1.0),
      ('tv 1920x1080', Size(1920, 1080), true, 1.0),
    ]) {
      testWidgets('appears in the last 15 s and goes away (${c.$1})', (
        tester,
      ) async {
        VyroDevice.debugIsTv = c.$3;
        final handle = tester.ensureSemantics();
        final cubit = await _cubit();
        await pumpAt(tester, cubit, c.$2, scale: c.$4);

        expect(find.text('Siguiente'), findsNothing);
        await seekTo(tester, cubit, 180); // 20 s left
        expect(find.text('Siguiente'), findsNothing);

        await seekTo(tester, cubit, 186); // 14 s left
        expect(find.text('Siguiente'), findsOneWidget);
        expect(find.text('Segunda'), findsWidgets);
        expect(find.bySemanticsLabel('Siguiente: Segunda'), findsOneWidget);

        await seekTo(tester, cubit, 100); // user seeks back
        expect(find.text('Siguiente'), findsNothing);

        // The next track starts: the card is gone, nothing announced.
        await seekTo(tester, cubit, 195);
        expect(find.text('Siguiente'), findsOneWidget);
        await cubit.nextTrack();
        await _settle(tester, 500);
        expect(find.text('Siguiente'), findsNothing);

        expect(tester.takeException(), isNull);
        handle.dispose();
        await _dispose(tester);
      });
    }

    testWidgets('not for repeat-one, the last track or sleep-after-track', (
      tester,
    ) async {
      final cubit = await _cubit();
      await pumpAt(tester, cubit, const Size(1280, 800));

      cubit.cycleRepeatMode(); // all
      cubit.cycleRepeatMode(); // one
      await seekTo(tester, cubit, 192);
      expect(find.text('Siguiente'), findsNothing);

      cubit.cycleRepeatMode(); // off
      await seekTo(tester, cubit, 193);
      expect(find.text('Siguiente'), findsOneWidget);

      await cubit.playQueueIndex(2); // last track
      await seekTo(tester, cubit, 192);
      expect(find.text('Siguiente'), findsNothing);

      cubit.cycleRepeatMode(); // repeat all wraps to the first track
      await seekTo(tester, cubit, 193);
      expect(find.text('Siguiente'), findsOneWidget);
      expect(find.text('Primera'), findsWidgets);
      await _dispose(tester);
    });

    testWidgets('a lone track never shows it', (tester) async {
      final cubit = MusicPlayerCubit(
        playerService: VyroFakePlayerService(),
        streamResolver: (vid, _) async => PlaybackStreamInfo(
          videoId: vid,
          streamUrl: 'https://cdn.example.com/$vid.m4a',
          userAgent: 'TestUA',
        ),
      );
      final only = _t('a', 'Unica');
      await cubit.playTrack(only, queue: [only]);
      await pumpAt(tester, cubit, const Size(1280, 800));
      await seekTo(tester, cubit, 195);
      expect(find.text('Siguiente'), findsNothing);
      await _dispose(tester);
    });
  });

  group('Title swap', () {
    testWidgets('title crossfades when the song changes (phone)', (
      tester,
    ) async {
      _view(tester, const Size(390, 844));
      final cubit = await _cubit();
      await tester.pumpWidget(_app(cubit));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Primera'), findsOneWidget);

      await cubit.nextTrack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // Mid-transition both titles are alive (cross-fade)...
      expect(find.text('Primera'), findsOneWidget);
      expect(find.text('Segunda'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      // ...and only the new one remains.
      expect(find.text('Primera'), findsNothing);
      expect(find.text('Segunda'), findsOneWidget);
      await _dispose(tester);
    });
  });
}
