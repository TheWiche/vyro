import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/theme/vyro_colors.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/music_player/presentation/screens/music_tab/music_tab_shared_widgets.dart';
import 'package:vyro/features/music_player/presentation/screens/now_playing/now_playing_controls.dart';
import 'package:vyro/shared/widgets/vyro_button.dart';
import 'package:vyro/shared/widgets/vyro_focus_ring.dart';
import 'package:vyro/shared/widgets/vyro_focusable.dart';
import 'package:vyro/shared/widgets/vyro_tv_focus_layer.dart';

/// WCAG 2.x contrast ratio.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

const _fills = <String, Color>{
  'mint': VyroColors.mintPulse,
  'ice': VyroColors.ice,
  'white': VyroColors.white,
  'obsidian': VyroColors.obsidian,
  'slate': VyroColors.slate,
  'graphite': VyroColors.graphite,
  'lightMint': VyroColors.lightMint,
  'lightBackground': VyroColors.lightBackground,
};

/// True when the widget under [root] paints the double ring (fully shown).
bool _paintsRing(WidgetTester tester, Finder root) {
  final papers = tester.widgetList<CustomPaint>(
    find.descendant(of: root, matching: find.byType(CustomPaint)),
  );
  return papers.any((p) {
    final painter = p.foregroundPainter;
    return painter is VyroFocusRingPainter && painter.t >= 0.99;
  });
}

Future<void> _pump(WidgetTester tester, Widget body, {bool layer = false}) {
  tester.view.physicalSize = const Size(960, 540);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  return tester.pumpWidget(
    MaterialApp(
      theme: VyroTheme.buildDark(),
      builder: layer
          ? (context, child) => VyroTvFocusLayer(child: child!)
          : null,
      home: Scaffold(body: Center(child: body)),
    ),
  );
}

Rect? _layerRing(WidgetTester tester) =>
    (tester.state(find.byType(VyroTvFocusLayer)) as dynamic).debugRingRect
        as Rect?;

Future<void> _focusWithDpad(WidgetTester tester) async {
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() => VyroDevice.debugIsTv = true);
  tearDown(() {
    VyroDevice.debugIsTv = false;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  group('focus ring colors (WCAG non-text contrast >= 3:1)', () {
    test('the two bands contrast with each other', () {
      expect(
        _contrast(VyroFocusStyle.ring, VyroFocusStyle.gap),
        greaterThanOrEqualTo(3),
      );
      expect(VyroFocusStyle.ring, VyroColors.ice);
      expect(VyroFocusStyle.gap, VyroColors.obsidian);
      expect(VyroFocusStyle.ringWidth, 3);
      expect(VyroFocusStyle.gapWidth, 2);
    });

    for (final entry in _fills.entries) {
      test('ring vs ${entry.key}: at least one band is >= 3:1', () {
        final ring = _contrast(VyroFocusStyle.ring, entry.value);
        final gap = _contrast(VyroFocusStyle.gap, entry.value);
        expect(
          ring > gap ? ring : gap,
          greaterThanOrEqualTo(3),
          reason: '${entry.key}: ring $ring, gap $gap',
        );
      });
    }

    test('filled controls shift visibly while focused', () {
      final mint = VyroFocusStyle.fill(VyroColors.mintPulse, true);
      expect(mint, isNot(VyroColors.mintPulse));
      expect(
        mint.computeLuminance(),
        greaterThan(VyroColors.mintPulse.computeLuminance()),
      );
      final white = VyroFocusStyle.fill(VyroColors.white, true);
      expect(
        white.computeLuminance(),
        lessThan(VyroColors.white.computeLuminance()),
      );
      expect(
        VyroFocusStyle.fill(VyroColors.mintPulse, false),
        VyroColors.mintPulse,
      );
    });
  });

  group('ring is painted when focused with the D-pad', () {
    testWidgets('VyroFocusable', (tester) async {
      await _pump(
        tester,
        VyroFocusable(
          key: const ValueKey('f'),
          onTap: () {},
          child: const SizedBox(width: 120, height: 60),
        ),
      );
      expect(_paintsRing(tester, find.byKey(const ValueKey('f'))), isFalse);
      await _focusWithDpad(tester);
      expect(_paintsRing(tester, find.byKey(const ValueKey('f'))), isTrue);
    });

    testWidgets('VyroButton primary (mint) also lightens its fill', (
      tester,
    ) async {
      await _pump(
        tester,
        SizedBox(
          width: 300,
          child: VyroButton(
            key: const ValueKey('b'),
            label: 'Reintentar',
            onPressed: () {},
          ),
        ),
      );
      Color fill() => tester
          .widget<Material>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('b')),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color!;
      expect(fill(), VyroColors.mintPulse);
      await _focusWithDpad(tester);
      expect(_paintsRing(tester, find.byKey(const ValueKey('b'))), isTrue);
      expect(fill(), isNot(VyroColors.mintPulse));
    });

    testWidgets('VyroButton secondary / ghost', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 300,
          child: VyroButton(
            key: const ValueKey('b'),
            label: 'Cancelar',
            variant: VyroButtonVariant.secondary,
            onPressed: () {},
          ),
        ),
      );
      await _focusWithDpad(tester);
      expect(_paintsRing(tester, find.byKey(const ValueKey('b'))), isTrue);
    });

    testWidgets('VyroTonalAction (filled mint)', (tester) async {
      final tokens = VyroTheme.buildDark().extension<VyroThemeTokens>()!;
      await _pump(
        tester,
        VyroTonalAction(
          key: const ValueKey('t'),
          tokens: tokens,
          icon: Icons.refresh_rounded,
          label: 'Reintentar',
          filled: true,
          onTap: () {},
        ),
      );
      await _focusWithDpad(tester);
      expect(_paintsRing(tester, find.byKey(const ValueKey('t'))), isTrue);
    });

    testWidgets('VyroChip', (tester) async {
      final tokens = VyroTheme.buildDark().extension<VyroThemeTokens>()!;
      await _pump(
        tester,
        VyroChip(
          key: const ValueKey('c'),
          label: 'Rock',
          active: true,
          tokens: tokens,
          onTap: () {},
        ),
      );
      await _focusWithDpad(tester);
      expect(_paintsRing(tester, find.byKey(const ValueKey('c'))), isTrue);
    });

    testWidgets('VyroChoicePill', (tester) async {
      final tokens = VyroTheme.buildDark().extension<VyroThemeTokens>()!;
      await _pump(
        tester,
        VyroChoicePill(
          key: const ValueKey('p'),
          tokens: tokens,
          label: 'Radio similar',
          selected: true,
          onTap: () {},
        ),
      );
      await _focusWithDpad(tester);
      expect(_paintsRing(tester, find.byKey(const ValueKey('p'))), isTrue);
    });

    testWidgets('VyroTvFocusRing around a Material TextButton', (tester) async {
      await _pump(
        tester,
        VyroTvFocusRing(
          key: const ValueKey('r'),
          child: TextButton(onPressed: () {}, child: const Text('Aceptar')),
        ),
      );
      await _focusWithDpad(tester);
      expect(_paintsRing(tester, find.byKey(const ValueKey('r'))), isTrue);
    });
  });

  group('app-level layer covers plain Material controls', () {
    Future<void> expectRing(
      WidgetTester tester,
      Widget widget,
      Type type,
    ) async {
      await _pump(tester, widget, layer: true);
      await _focusWithDpad(tester);
      final rect = _layerRing(tester);
      expect(rect, isNotNull, reason: 'the layer draws a ring');
      final control = tester.getRect(find.byType(type).first);
      expect(rect!.overlaps(control), isTrue);
    }

    testWidgets('IconButton', (tester) async {
      await expectRing(
        tester,
        IconButton(onPressed: () {}, icon: const Icon(Icons.equalizer_rounded)),
        IconButton,
      );
    });

    testWidgets('FilledButton (dialog action)', (tester) async {
      await expectRing(
        tester,
        FilledButton(onPressed: () {}, child: const Text('Aceptar')),
        FilledButton,
      );
    });

    testWidgets('Switch', (tester) async {
      await expectRing(tester, Switch(value: true, onChanged: (_) {}), Switch);
    });

    testWidgets('ListTile', (tester) async {
      await expectRing(
        tester,
        SizedBox(
          width: 400,
          child: ListTile(title: const Text('Calidad'), onTap: () {}),
        ),
        ListTile,
      );
    });

    testWidgets('does not double-draw over a VyroFocusable', (tester) async {
      await _pump(
        tester,
        VyroFocusable(
          onTap: () {},
          child: const SizedBox(width: 120, height: 60),
        ),
        layer: true,
      );
      await _focusWithDpad(tester);
      expect(_layerRing(tester), isNull);
    });
  });
}
