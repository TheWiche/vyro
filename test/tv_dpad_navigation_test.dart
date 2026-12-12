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
import 'package:vyro/features/music_recognition/presentation/bloc/music_recognition_cubit.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';
import 'package:vyro/shared/navigation/vyro_tv_exit_dialog.dart';
import 'package:vyro/shared/navigation/vyro_tv_focus_shell.dart';
import 'package:vyro/shared/navigation/vyro_tv_navigation.dart';
import 'package:vyro/shared/navigation/vyro_tv_text_guard.dart';
import 'package:vyro/shared/widgets/vyro_tv_search_field.dart';

import 'support/vyro_test_fakes.dart';

const _track = VyroAudioTrack(
  path: 'ytm://dpad_1',
  videoId: 'dpad_1',
  title: 'Dpad Track',
  artist: 'Remote Artist',
  durationMs: 215000,
  isOnlineTrack: true,
);

/// Records `SystemNavigator.pop` calls (mocked platform channel).
class _PlatformSpy {
  int pops = 0;

  void install(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') pops++;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }
}

Future<void> _pumpShell(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final player = MusicPlayerCubit(
    playerService: VyroFakePlayerService(),
    streamResolver: (vid, _) async => PlaybackStreamInfo(
      videoId: vid,
      streamUrl: 'https://cdn.example.com/$vid.m4a',
      userAgent: 'TestUA',
    ),
  );
  final dl = DownloadBloc(
    queueManager: DownloadQueueManager.isolated(manageForegroundService: false),
    useForegroundIsolate: false,
  );
  await player.playTrack(_track, queue: const [_track]);
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<DownloadBloc>.value(value: dl),
        BlocProvider<MusicPlayerCubit>.value(value: player),
        BlocProvider<MusicRecognitionCubit>(
          create: (_) =>
              MusicRecognitionCubit(audioCapture: VyroDummyCapture()),
        ),
      ],
      child: MaterialApp(
        theme: VyroTheme.buildDark(),
        home: MainScreen(onThemeModeChanged: (_) {}),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await _settle(tester);
}

/// System Back (what Android sends when no key handler consumed Back).
Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await _settle(tester);
}

VyroTvFocusShellState _shell(WidgetTester tester) =>
    tester.state<VyroTvFocusShellState>(find.byType(VyroTvFocusShell));

FocusNode? get _primary => FocusManager.instance.primaryFocus;

bool _within<T extends Widget>() =>
    _primary?.context?.findAncestorWidgetOfExactType<T>() != null;

bool get _inTextField =>
    _primary?.context?.findAncestorStateOfType<EditableTextState>() != null;

Finder get _rail => find.byType(VyroTvRail);
Finder get _search => find.byType(VyroTvSearchField);

/// Moves focus onto the search button using the real remote path.
Future<void> _focusSearchButton(WidgetTester tester) async {
  final state = tester.state<VyroTvSearchFieldState>(_search.first);
  state.buttonNode.requestFocus();
  await _settle(tester);
  expect(state.buttonNode.hasPrimaryFocus, isTrue);
}

/// Opens the search field with Select, as a remote would.
Future<VyroTvSearchFieldState> _openSearch(WidgetTester tester) async {
  await _focusSearchButton(tester);
  await _key(tester, LogicalKeyboardKey.select);
  expect(_inTextField, isTrue, reason: 'Select must focus the text field');
  return tester.state<VyroTvSearchFieldState>(_search.first);
}

/// Like testWidgets, but disposes the tree and flushes the cubit's cache-stats
/// timer so the binding's pending-timer invariant holds.
void _tvTest(String name, Future<void> Function(WidgetTester tester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    VyroDevice.debugIsTv = true;
  });

  tearDown(() => VyroDevice.debugIsTv = false);

  group('search field trap', () {
    _tvTest('Select opens the field; arrows leave it; Back leaves it', (
      tester,
    ) async {
      await _pumpShell(tester);
      final state = await _openSearch(tester);

      // Type something; Left moves the caret (does not leave) with text.
      await tester.enterText(find.byType(TextField).first, 'abc');
      tester
          .widget<TextField>(find.byType(TextField).first)
          .controller!
          .selection = const TextSelection.collapsed(
        offset: 3,
      );
      await _settle(tester);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_inTextField, isTrue, reason: 'Left moves the caret over text');

      // Down always leaves the field.
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_inTextField, isFalse);
      expect(state.isEditing, isFalse);

      // Re-open and leave with Back (key path, e.g. keyboard Escape).
      await _focusSearchButton(tester);
      await _key(tester, LogicalKeyboardKey.select);
      expect(_inTextField, isTrue);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(_inTextField, isFalse);
      expect(state.buttonNode.hasPrimaryFocus, isTrue);
    });

    _tvTest('Right at the end of the text leaves the field', (tester) async {
      await _pumpShell(tester);
      await _openSearch(tester);
      // Empty field: nothing to move over, Right leaves.
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_inTextField, isFalse);
    });

    _tvTest(
      'Back with the field focused never exits; traversal works after it',
      (tester) async {
        final spy = _PlatformSpy()..install(tester);
        await _pumpShell(tester);
        final state = await _openSearch(tester);

        // The IME ate the first Back (keyboard hidden) but the field still
        // owns focus; the next system Back must only leave the field.
        await _systemBack(tester);
        expect(_inTextField, isFalse);
        expect(state.buttonNode.hasPrimaryFocus, isTrue);
        expect(find.byType(VyroExitDialog), findsNothing);
        expect(spy.pops, 0);

        // D-pad traversal works again.
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(_primary, isNot(same(state.buttonNode)));
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(_inTextField, isFalse);
        expect(_primary, isNotNull);

        // Second Back (field no longer focused, on Descubrir): exit dialog.
        await _systemBack(tester);
        expect(find.byType(VyroExitDialog), findsOneWidget);
        expect(spy.pops, 0);
      },
    );
  });

  group('generic text fields (dialogs)', () {
    _tvTest('Up/Down leave any text field; Escape leaves it', (tester) async {
      VyroTvTextGuard.install();
      addTearDown(VyroTvTextGuard.uninstall);
      final fieldNode = FocusNode();
      final buttonNode = FocusNode();
      addTearDown(fieldNode.dispose);
      addTearDown(buttonNode.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TextField(focusNode: fieldNode, autofocus: true),
                const SizedBox(height: 40),
                ElevatedButton(
                  focusNode: buttonNode,
                  onPressed: () {},
                  child: const Text('Aceptar'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(fieldNode.hasPrimaryFocus, isTrue);

      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(buttonNode.hasPrimaryFocus, isTrue, reason: 'Down escapes');

      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(fieldNode.hasPrimaryFocus, isTrue);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(fieldNode.hasPrimaryFocus, isFalse);
    });
  });

  group('pushed screens', () {
    _tvTest('Settings gets an initial focus target and Back returns', (
      tester,
    ) async {
      await _pumpShell(tester);
      _shell(tester).focusRail();
      await _settle(tester);
      final before = _primary;
      await tester.tap(
        find.descendant(
          of: find.byType(VyroTvRail),
          matching: find.text('Ajustes'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(_primary, isNotNull);
      expect(
        _primary!.context!.findAncestorWidgetOfExactType<SettingsScreen>(),
        isNotNull,
        reason: 'focus must land inside the pushed Settings screen',
      );
      await _systemBack(tester);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(VyroExitDialog), findsNothing);
      expect(_primary, same(before), reason: 'focus restored after pop');
    });
  });

  group('back stack', () {
    _tvTest('Back on another tab returns to Descubrir first', (tester) async {
      final spy = _PlatformSpy()..install(tester);
      await _pumpShell(tester);

      await tester.tap(
        find.descendant(of: _rail, matching: find.text('Colección')).first,
      );
      await _settle(tester);
      expect(find.text('Favoritos'), findsWidgets);

      await _systemBack(tester);
      expect(find.byType(VyroExitDialog), findsNothing);
      expect(find.text('Descubrir'), findsWidgets);
      // Focus is on the rail's current item (Descubrir).
      expect(_within<VyroTvRail>(), isTrue);
      expect(spy.pops, 0);

      await _systemBack(tester);
      expect(find.byType(VyroExitDialog), findsOneWidget);
    });

    _tvTest('exit dialog: Back stays, Salir exits', (tester) async {
      final spy = _PlatformSpy()..install(tester);
      await _pumpShell(tester);

      await _systemBack(tester);
      expect(find.byType(VyroExitDialog), findsOneWidget);
      expect(find.text('¿Salir de VYRO?'), findsOneWidget);
      // Default focus is "Quedarme".
      final stay = find.ancestor(
        of: find.text('Quedarme'),
        matching: find.byType(Focus),
      );
      expect(stay, findsWidgets);
      expect(_within<VyroExitDialog>(), isTrue);
      // Buttons are 56 dp tall D-pad targets.
      expect(tester.getSize(find.text('Salir')).height, lessThan(56));
      final btnHeight = tester
          .getSize(
            find
                .ancestor(
                  of: find.text('Salir'),
                  matching: find.byType(SizedBox),
                )
                .first,
          )
          .height;
      expect(btnHeight, greaterThanOrEqualTo(56));

      // Back inside the dialog = "Quedarme".
      await _systemBack(tester);
      expect(find.byType(VyroExitDialog), findsNothing);
      expect(spy.pops, 0);

      // Reopen; Select on the default (Quedarme) closes without exiting.
      await _systemBack(tester);
      await _key(tester, LogicalKeyboardKey.select);
      expect(find.byType(VyroExitDialog), findsNothing);
      expect(spy.pops, 0);

      // Reopen; Left moves to Salir (D-pad), Select exits.
      await _systemBack(tester);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.select);
      expect(spy.pops, 1);
    });

    _tvTest('Escape behaves like Back', (tester) async {
      await _pumpShell(tester);
      await tester.tap(
        find.descendant(of: _rail, matching: find.text('Colección')).first,
      );
      await _settle(tester);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(VyroExitDialog), findsNothing);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(VyroExitDialog), findsOneWidget);
    });

    _tvTest('phone/desktop never show the exit confirmation', (tester) async {
      VyroDevice.debugIsTv = false;
      await _pumpShell(tester);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(VyroExitDialog), findsNothing);
    });
  });

  group('focus map', () {
    _tvTest('initial focus is never on nothing', (tester) async {
      await _pumpShell(tester);
      expect(_primary, isNotNull);
      expect(_primary!.context, isNotNull);
      expect(_primary!.canRequestFocus, isTrue);
      expect(
        _within<VyroTvRail>() ||
            _within<VyroTvNowBar>() ||
            _primary!.context!.findAncestorWidgetOfExactType<IndexedStack>() !=
                null,
        isTrue,
        reason: 'focus must sit on a rail, content or now-bar element',
      );
    });

    _tvTest('rail -> content -> now bar -> content -> rail', (tester) async {
      await _pumpShell(tester);

      // Start on the rail's current destination.
      // Put focus on the rail through the shell (as Back-to-Descubrir does).
      _shell(tester).focusRail();
      await _settle(tester);
      expect(_within<VyroTvRail>(), isTrue);

      // Right: into content.
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_within<VyroTvRail>(), isFalse);
      expect(_within<VyroTvNowBar>(), isFalse);

      // Down repeatedly: content -> now bar (never a trap).
      var reachedBar = false;
      for (var i = 0; i < 40 && !reachedBar; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
        reachedBar = _within<VyroTvNowBar>();
      }
      expect(reachedBar, isTrue, reason: 'Down from content reaches the bar');

      // Up: back to the (remembered) content item.
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_within<VyroTvNowBar>(), isFalse);
      expect(_within<VyroTvRail>(), isFalse);

      // Left until we hit the leftmost item, then once more: rail.
      for (var i = 0; i < 30 && !_within<VyroTvRail>(); i++) {
        await _key(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(_within<VyroTvRail>(), isTrue, reason: 'Left returns to rail');
    });

    _tvTest('Left from content lands on the current destination', (
      tester,
    ) async {
      await _pumpShell(tester);
      await tester.tap(
        find.descendant(of: _rail, matching: find.text('Colección')).first,
      );
      await _settle(tester);
      // Enter content, then walk left until the rail.
      _shell(tester).focusRail();
      await _settle(tester);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 30 && !_within<VyroTvRail>(); i++) {
        await _key(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(_within<VyroTvRail>(), isTrue);
      // The focused rail item is the "Colección" one.
      final item = _primary!.context!;
      var label = false;
      void visit(Element e) {
        if (e.widget is Text && (e.widget as Text).data == 'Colección') {
          label = true;
        }
        e.visitChildren(visit);
      }

      item.visitChildElements(visit);
      expect(label, isTrue);
    });

    _tvTest('dialogs trap focus and restore it to the opener', (tester) async {
      await _pumpShell(tester);
      _shell(tester).focusRail();
      await _settle(tester);
      final before = _primary;
      expect(_within<VyroTvRail>(), isTrue);

      await _systemBack(tester); // on Descubrir: opens the exit dialog
      expect(find.byType(VyroExitDialog), findsOneWidget);
      // Every arrow keeps focus inside the dialog.
      for (final k in [
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
      ]) {
        await _key(tester, k);
        expect(_within<VyroExitDialog>(), isTrue);
      }
      await _systemBack(tester);
      expect(find.byType(VyroExitDialog), findsNothing);
      expect(_primary, same(before), reason: 'focus restored to the opener');
    });
  });
}
