import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/theme/vyro_colors.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/capture/data/handled_link_store.dart';
import 'package:vyro/features/capture/domain/clipboard_link_watcher.dart';
import 'package:vyro/features/capture/presentation/clipboard_link_chip.dart';
import 'package:vyro/features/capture/presentation/link_drop_target.dart';

import 'support/a11y_audit.dart';

const _yt = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';

/// Mocks the 'flutter/platform' Clipboard.getData channel.
void _setClipboard(WidgetTester tester, String? text, {bool throws = false}) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.getData') {
        if (throws) throw PlatformException(code: 'denied');
        return text == null ? null : <String, dynamic>{'text': text};
      }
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

ClipboardLinkWatcher _watcher() => ClipboardLinkWatcher(
  store: HandledLinkStore(prefsLoader: SharedPreferences.getInstance),
  minInterval: Duration.zero,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    VyroDevice.debugIsTv = false;
  });
  tearDown(() => VyroDevice.debugIsTv = false);

  group('LinkTextParser', () {
    test('extracts a media URL from text with extra words', () {
      expect(
        LinkTextParser.extractMediaUrl(
          'Mira esto, es genial: https://youtu.be/dQw4w9WgXcQ?si=abc ¡no te lo pierdas!',
        ),
        _yt,
      );
      expect(
        LinkTextParser.extractMediaUrl(
          'escucha https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC.',
        ),
        'https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC',
      );
    });

    test('media extraction ignores unsupported and non-link text', () {
      expect(
        LinkTextParser.extractMediaUrl('https://example.com/page'),
        isNull,
      );
      expect(LinkTextParser.extractMediaUrl('hola mundo'), isNull);
      expect(LinkTextParser.extractMediaUrl(''), isNull);
      expect(LinkTextParser.extractMediaUrl(null), isNull);
      // Any-URL extraction still accepts generic http(s) links.
      expect(
        LinkTextParser.extractAnyUrl('ver (https://example.com/a?b=1).'),
        'https://example.com/a?b=1',
      );
    });

    test('parses .url internet shortcut files', () {
      const body =
          '\uFEFF[InternetShortcut]\r\nURL=https://youtu.be/dQw4w9WgXcQ\r\nIconIndex=0\r\n';
      expect(LinkTextParser.parseInternetShortcut(body), _yt);
      expect(
        LinkTextParser.parseInternetShortcut(
          '[InternetShortcut]\nurl=https://example.com/x\n',
        ),
        'https://example.com/x',
      );
      expect(
        LinkTextParser.parseInternetShortcut('[InternetShortcut]\nIconIndex=0'),
        isNull,
      );
      expect(
        LinkTextParser.parseInternetShortcut(
          '[InternetShortcut]\nURL=file:///c:/a',
        ),
        isNull,
      );
    });

    test('displayLabel is short and readable', () {
      expect(LinkTextParser.displayLabel(_yt), 'youtube.com/watch…');
      expect(
        LinkTextParser.displayLabel('https://www.youtube.com/'),
        'youtube.com',
      );
    });

    test('DroppedLinkResolver reads .url and ignores other files', () async {
      final url = await DroppedLinkResolver.resolve([
        'C:/x/foto.png',
        'C:/x/video.url',
      ], readFile: (_) async => '[InternetShortcut]\r\nURL=$_yt\r\n');
      expect(url, _yt);
      expect(
        await DroppedLinkResolver.resolve([
          'C:/x/foto.png',
          'C:/x/doc.pdf',
        ], readFile: (_) async => fail('must not read non-link files')),
        isNull,
      );
      expect(
        await DroppedLinkResolver.resolve([
          'C:/x/bad.url',
        ], readFile: (_) async => throw Exception('unreadable')),
        isNull,
      );
    });
  });

  group('HandledLinkStore / ClipboardLinkWatcher', () {
    test('hash is stable and does not contain the URL', () {
      expect(HandledLinkStore.hash(_yt), HandledLinkStore.hash(' $_yt '));
      expect(HandledLinkStore.hash(_yt), isNot(contains('youtube')));
      expect(
        HandledLinkStore.hash(_yt),
        isNot(HandledLinkStore.hash('${_yt}x')),
      );
    });

    test('dedupes handled links in memory and across restarts', () async {
      var clip = 'mira $_yt ya';
      final w = ClipboardLinkWatcher(
        reader: () async => clip,
        minInterval: Duration.zero,
      );
      expect(await w.check(), _yt);
      // Same link while still offered: not offered twice.
      expect(await w.check(), isNull);
      await w.markHandled(_yt);
      expect(await w.check(), isNull);

      // New session: persisted hash still blocks the link.
      final w2 = ClipboardLinkWatcher(
        reader: () async => clip,
        minInterval: Duration.zero,
      );
      expect(await w2.check(), isNull);
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(HandledLinkStore.prefsKey);
      expect(stored, [HandledLinkStore.hash(_yt)]);

      // A different link is offered again.
      clip = 'https://youtu.be/9bZkp7q19f0';
      expect(await w2.check(), 'https://www.youtube.com/watch?v=9bZkp7q19f0');
    });

    test('throttles rapid checks and survives reader errors', () async {
      var now = DateTime(2026);
      var reads = 0;
      final w = ClipboardLinkWatcher(
        reader: () async {
          reads++;
          return _yt;
        },
        now: () => now,
      );
      expect(await w.check(), _yt);
      await w.markHandled(_yt);
      expect(await w.check(), isNull);
      expect(reads, 1);
      now = now.add(const Duration(seconds: 2));
      expect(await w.check(), isNull);
      expect(reads, 2);

      final broken = ClipboardLinkWatcher(
        reader: () async => throw StateError('boom'),
        minInterval: Duration.zero,
      );
      expect(await broken.check(), isNull);
    });
  });

  group('ClipboardLinkChipHost', () {
    Future<void> pumpHost(
      WidgetTester tester, {
      required List<String> saved,
      ClipboardLinkWatcher? watcher,
      bool recheck = false,
      double textScale = 1.0,
    }) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(360, 640),
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: Stack(
                children: [
                  Positioned.fill(
                    child: ClipboardLinkChipHost(
                      watcher: watcher ?? _watcher(),
                      onSave: saved.add,
                      recheck: recheck,
                      resumeDelay: Duration.zero,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the chip, Guardar routes the URL and hides it', (
      tester,
    ) async {
      _setClipboard(tester, 'mira $_yt');
      final saved = <String>[];
      await pumpHost(tester, saved: saved);

      expect(find.textContaining('Enlace copiado'), findsOneWidget);
      expect(find.textContaining('youtube.com/watch'), findsOneWidget);
      expect(find.text('Guardar'), findsOneWidget);

      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(saved, [_yt]);
      expect(find.textContaining('Enlace copiado'), findsNothing);
    });

    testWidgets('dismiss hides it and the same link never re-prompts', (
      tester,
    ) async {
      _setClipboard(tester, _yt);
      final watcher = _watcher();
      final saved = <String>[];
      await pumpHost(tester, saved: saved, watcher: watcher);
      expect(find.text('Guardar'), findsOneWidget);

      await tester.tap(find.byTooltip('Descartar enlace copiado'));
      await tester.pumpAndSettle();
      expect(find.text('Guardar'), findsNothing);
      expect(saved, isEmpty);

      // App resumes with the same clipboard: no chip.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('Guardar'), findsNothing);
    });

    testWidgets('auto-hides after ~12 seconds', (tester) async {
      _setClipboard(tester, _yt);
      await pumpHost(tester, saved: []);
      expect(find.text('Guardar'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      expect(find.text('Guardar'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Guardar'), findsNothing);
    });

    testWidgets('appears on app resume when the clipboard changes', (
      tester,
    ) async {
      _setClipboard(tester, null);
      await pumpHost(tester, saved: []);
      expect(find.text('Guardar'), findsNothing);

      _setClipboard(tester, _yt);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('Guardar'), findsOneWidget);
    });

    testWidgets('clipboard failures and non-links stay silent', (tester) async {
      _setClipboard(tester, null, throws: true);
      await pumpHost(tester, saved: []);
      expect(find.textContaining('Enlace copiado'), findsNothing);
      expect(tester.takeException(), isNull);

      _setClipboard(tester, 'solo texto https://example.com/x');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enlace copiado'), findsNothing);
    });

    testWidgets('nothing runs or appears on TV', (tester) async {
      VyroDevice.debugIsTv = true;
      var reads = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.getData') reads++;
          return <String, dynamic>{'text': _yt};
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpHost(tester, saved: []);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('Enlace copiado'), findsNothing);
      expect(reads, 0);
    });

    testWidgets('targets are >= 48dp and labelled at 160% text', (
      tester,
    ) async {
      _setClipboard(tester, _yt);
      await pumpHost(tester, saved: [], textScale: 1.6);
      expect(find.text('Guardar'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(auditTappables(tester), isEmpty);
      expect(
        find.bySemanticsLabel(RegExp('Enlace copiado: youtube.com')),
        findsOneWidget,
      );
    });
  });

  group('VyroLinkDropTarget', () {
    testWidgets('is inert on TV and shows its overlay copy', (tester) async {
      VyroDevice.debugIsTv = true;
      expect(VyroLinkDropTarget.supported, isFalse);
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: VyroLinkDropTarget(
            onLink: (_) {},
            child: const Text('contenido'),
          ),
        ),
      );
      expect(find.text('contenido'), findsOneWidget);
      expect(find.byType(LinkDropOverlay), findsNothing);
    });

    testWidgets('overlay carries the drop message', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: Builder(
            builder: (context) =>
                LinkDropOverlay(tokens: VyroThemeTokens.of(context)),
          ),
        ),
      );
      expect(find.text('Suelta el enlace para guardarlo'), findsOneWidget);
    });
  });
}
