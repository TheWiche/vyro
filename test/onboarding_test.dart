import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/onboarding/presentation/onboarding_content.dart';
import 'package:vyro/features/onboarding/presentation/onboarding_screen.dart';
import 'package:vyro/main.dart';
import 'package:vyro/shared/widgets/vyro_pulse.dart';

import 'support/a11y_audit.dart';

Future<void> _setPrefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  await SettingsService.instance.initialize();
  await SettingsService.instance.reload();
}

void _setView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _host(Widget home, {double textScale = 1.0}) => MaterialApp(
  theme: VyroTheme.buildDark(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(textScale),
    ),
    child: child!,
  ),
  home: home,
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    VyroDevice.debugIsTv = false;
    await _setPrefs({});
  });
  tearDown(() => VyroDevice.debugIsTv = false);

  group('first-run detection', () {
    test('fresh install is pending and stays pending until finished', () async {
      expect(await SettingsService.instance.resolveOnboardingNeeded(), isTrue);
      // Killed mid-flow: other prefs may exist now, still pending.
      await SettingsService.instance.setAmoledDark(true);
      expect(await SettingsService.instance.resolveOnboardingNeeded(), isTrue);
      expect(SettingsService.instance.isOnboardingDone, isFalse);
      await SettingsService.instance.setOnboardingDone();
      expect(await SettingsService.instance.resolveOnboardingNeeded(), isFalse);
      expect(SettingsService.instance.isOnboardingDone, isTrue);
    });

    test('existing user (any known pref present) is marked done silently',
        () async {
      await _setPrefs({'pref_theme_mode': 'light'});
      expect(await SettingsService.instance.resolveOnboardingNeeded(), isFalse);
      expect(SettingsService.instance.isOnboardingDone, isTrue);
    });
  });

  group('app root gate', () {
    setUp(() {
      ReceiveSharingIntent.setMockValues(
        initialMedia: [],
        mediaStream: const Stream.empty(),
      );
    });

    testWidgets('fresh install shows the flow, finishing sets the flag and '
        'shows MainScreen', (tester) async {
      _setView(tester, const Size(412, 892));
      final needed = await SettingsService.instance.resolveOnboardingNeeded();
      expect(needed, isTrue);

      await tester.pumpWidget(
        VyroApp(initialThemeMode: ThemeMode.dark, showOnboarding: needed),
      );
      await _settle(tester);

      expect(find.text('Bienvenido a VYRO'), findsOneWidget);
      expect(find.text('Descubrir'), findsNothing);

      await tester.tap(find.text('Siguiente'));
      await _settle(tester);
      await tester.tap(find.text('Siguiente'));
      await _settle(tester);
      expect(find.text('Continuar'), findsOneWidget);
      await tester.tap(find.text('Continuar'));
      await _settle(tester);

      expect(SettingsService.instance.isOnboardingDone, isTrue);
      expect(find.text('Bienvenido a VYRO'), findsNothing);
      expect(find.text('Descubrir'), findsWidgets);
    });

    testWidgets('existing user never sees the flow', (tester) async {
      _setView(tester, const Size(412, 892));
      await _setPrefs({'pref_theme_mode': 'dark'});
      final needed = await SettingsService.instance.resolveOnboardingNeeded();
      expect(needed, isFalse);

      await tester.pumpWidget(
        VyroApp(initialThemeMode: ThemeMode.dark, showOnboarding: needed),
      );
      await _settle(tester);
      expect(find.text('Bienvenido a VYRO'), findsNothing);
      expect(find.text('Descubrir'), findsWidgets);
    });
  });

  group('screen behavior', () {
    testWidgets('skip is visible on every page and finishes', (tester) async {
      _setView(tester, const Size(412, 892));
      var finished = 0;
      await tester.pumpWidget(
        _host(VyroOnboardingScreen(onFinished: () => finished++)),
      );
      await _settle(tester);
      expect(find.text('Omitir'), findsOneWidget);
      await tester.tap(find.text('Siguiente'));
      await _settle(tester);
      expect(find.text('Omitir'), findsOneWidget);
      await tester.tap(find.text('Omitir'));
      await _settle(tester);
      expect(finished, 1);
      expect(SettingsService.instance.isOnboardingDone, isTrue);
    });

    testWidgets('system Back goes to the previous page, then skips',
        (tester) async {
      _setView(tester, const Size(412, 892));
      var finished = 0;
      await tester.pumpWidget(
        _host(VyroOnboardingScreen(onFinished: () => finished++)),
      );
      await _settle(tester);
      await tester.tap(find.text('Siguiente'));
      await _settle(tester);
      expect(find.text('Trae tu música'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.text('Bienvenido a VYRO'), findsOneWidget);
      expect(finished, 0);

      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(finished, 1);
      expect(SettingsService.instance.isOnboardingDone, isTrue);
    });

    testWidgets('phone permissions page asks for what is relevant and a '
        'denial never blocks', (tester) async {
      _setView(tester, const Size(412, 892));
      OnboardingPermissionPlan? asked;
      var finished = 0;
      await tester.pumpWidget(
        _host(
          VyroOnboardingScreen(
            isAndroid: true,
            onFinished: () => finished++,
            requestPermissions: (plan) async {
              asked = plan;
              throw StateError('denied');
            },
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('Siguiente'));
      await _settle(tester);
      await tester.tap(find.text('Siguiente'));
      await _settle(tester);
      expect(find.text('Micrófono'), findsOneWidget);
      expect(find.text('Notificaciones'), findsOneWidget);
      await tester.tap(find.text('Continuar'));
      await _settle(tester);
      expect(asked?.microphone, isTrue);
      expect(asked?.notifications, isTrue);
      expect(finished, 1);
      expect(SettingsService.instance.isOnboardingDone, isTrue);
    });

    test('permission plan: TV skips microphone and notifications', () {
      final tv = OnboardingPermissionPlan.forDevice(isAndroid: true, isTv: true);
      expect(tv.microphone, isFalse);
      expect(tv.notifications, isFalse);
      expect(tv.storage, isTrue);
      final win = OnboardingPermissionPlan.forDevice(
        isAndroid: false,
        isTv: false,
      );
      expect(win.isEmpty, isTrue);
    });

    testWidgets('uses the VYRO waveform as page indicator', (tester) async {
      _setView(tester, const Size(412, 892));
      await tester.pumpWidget(
        _host(VyroOnboardingScreen(onFinished: () {})),
      );
      await _settle(tester);
      expect(find.byType(VyroWaveform), findsOneWidget);
      expect(find.bySemanticsLabel('Paso 1 de 3'), findsOneWidget);
    });
  });

  group('layout', () {
    for (final entry in {
      'phone 360x640 @160%': (const Size(360, 640), 1.6),
      'phone 412x892': (const Size(412, 892), 1.0),
      'desktop 1280x800': (const Size(1280, 800), 1.0),
      'desktop 1280x800 @160%': (const Size(1280, 800), 1.6),
    }.entries) {
      testWidgets('no overflow and >=48dp targets on ${entry.key}',
          (tester) async {
        final (size, scale) = entry.value;
        _setView(tester, size);
        await tester.pumpWidget(
          _host(
            VyroOnboardingScreen(isAndroid: true, onFinished: () {}),
            textScale: scale,
          ),
        );
        await _settle(tester);
        for (var i = 0; i < 3; i++) {
          expect(tester.takeException(), isNull, reason: 'page $i');
          expect(auditTappables(tester), isEmpty, reason: 'page $i');
          if (i < 2) {
            await tester.tap(find.text('Siguiente'));
            await _settle(tester);
          }
        }
      });
    }

    testWidgets('desktop uses a centered card of at most 560dp', (tester) async {
      _setView(tester, const Size(1280, 800));
      await tester.pumpWidget(
        _host(VyroOnboardingScreen(onFinished: () {})),
      );
      await _settle(tester);
      final card = find.ancestor(
        of: find.text('Bienvenido a VYRO'),
        matching: find.byType(Container),
      );
      final widths = [
        for (final e in card.evaluate())
          (e.renderObject as RenderBox).size.width,
      ];
      expect(widths.any((w) => w <= 560 && w > 400), isTrue);
    });
  });

  group('TV', () {
    final banned = RegExp(r'enlace|descarg|link|pega|url', caseSensitive: false);

    testWidgets('960x540 renders without overflow, D-pad drives it, and never '
        'mentions links or downloads', (tester) async {
      VyroDevice.debugIsTv = true;
      _setView(tester, const Size(960, 540));
      var finished = 0;
      await tester.pumpWidget(
        _host(
          VyroOnboardingScreen(
            isAndroid: true,
            onFinished: () => finished++,
            requestPermissions: (_) async {},
          ),
        ),
      );
      await _settle(tester);

      void expectNoBanned(String page) {
        final texts = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data ?? '')
            .join(' | ');
        expect(banned.hasMatch(texts), isFalse, reason: '$page: $texts');
      }

      expectNoBanned('page 1');
      expect(tester.takeException(), isNull);
      // Select = next (primary button is autofocused).
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await _settle(tester);
      expect(find.text('Tu música, en pantalla grande'), findsOneWidget);
      expectNoBanned('page 2');
      expect(auditTappables(tester, minSize: 56), isEmpty);

      // Back = previous.
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.text('Bienvenido a VYRO'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await _settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await _settle(tester);
      expect(find.text('Permisos'), findsOneWidget);
      expect(find.text('Micrófono'), findsNothing);
      expectNoBanned('page 3');
      expect(tester.takeException(), isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await _settle(tester);
      expect(finished, 1);
      expect(SettingsService.instance.isOnboardingDone, isTrue);
    });
  });
}
