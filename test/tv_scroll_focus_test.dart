import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/shared/widgets/vyro_focusable.dart';
import 'package:vyro/shared/widgets/vyro_tv_focus_layer.dart';

/// Reproduces the TV (960x540, D-pad) scrolling bugs: focus moving down through
/// horizontal shelves and a lazily built queue must always keep the focused
/// item inside the viewport, scrolling monotonically (no oscillation).
const _viewport = Size(960, 540);

/// Plain InkWell cards (like VyroCoverCard) instead of VyroFocusable ones.
bool _inkCards = false;

/// Wrap the app in the TV focus layer (real app configuration).
bool _layer = false;

Future<void> _pumpHost(WidgetTester tester, Widget body) async {
  tester.view.physicalSize = _viewport;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: VyroTheme.buildDark(),
      builder: _layer
          ? (context, child) => VyroTvFocusLayer(child: child!)
          : null,
      home: Scaffold(body: body),
    ),
  );
  await tester.pump();
}

Widget _card(int shelf, int i, {bool autofocus = false}) => _inkCards
    ? InkWell(
        key: ValueKey('card_${shelf}_$i'),
        autofocus: autofocus,
        onTap: () {},
        child: Container(
          width: 160,
          height: 200,
          color: Colors.blueGrey,
          alignment: Alignment.center,
          child: Text('s$shelf-$i'),
        ),
      )
    : VyroFocusable(
        key: ValueKey('card_${shelf}_$i'),
        autofocus: autofocus,
        onTap: () {},
        child: Container(
          width: 160,
          height: 200,
          color: Colors.blueGrey,
          alignment: Alignment.center,
          child: Text('s$shelf-$i'),
        ),
      );

Widget _shelf(int shelf, {bool autofocus = false}) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
      child: Text('Shelf $shelf', style: const TextStyle(fontSize: 21)),
    ),
    SizedBox(
      height: 230,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: 12,
        separatorBuilder: (_, _) => const SizedBox(width: 16),
        itemBuilder: (_, i) => _card(shelf, i, autofocus: autofocus && i == 0),
      ),
    ),
  ],
);

Widget _row(int i) => VyroFocusable(
  key: ValueKey('row_$i'),
  onTap: () {},
  child: Container(
    height: 64,
    color: Colors.blueGrey.withValues(alpha: 0.4),
    alignment: Alignment.centerLeft,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Text('queue $i'),
  ),
);

Rect? _focusedRect() {
  final ro = FocusManager.instance.primaryFocus?.context?.findRenderObject();
  if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
  return ro.localToGlobal(Offset.zero) & ro.size;
}

String _focusedKey() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  final owner =
      ctx?.findAncestorWidgetOfExactType<VyroFocusable>() ??
      ctx?.findAncestorWidgetOfExactType<InkWell>();
  return '${owner?.key}';
}

Future<void> _down(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
  // Long enough for VyroMotion.fast, short enough to catch partial scrolls.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() => VyroDevice.debugIsTv = true);
  tearDown(() {
    VyroDevice.debugIsTv = false;
    _inkCards = false;
    _layer = false;
  });

  for (final variant in const [
    ('VyroFocusable', false, false),
    ('VyroFocusable + TV layer', false, true),
    ('InkWell cards + TV layer', true, true),
  ]) {
    group(variant.$1, () {
      setUp(() {
        _inkCards = variant.$2;
        _layer = variant.$3;
      });
      _suite();
    });
  }
}

void _suite() {
  testWidgets('discover-like feed: shelves then a lazy SliverList queue', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await _pumpHost(
      tester,
      CustomScrollView(
        controller: controller,
        slivers: [
          SliverToBoxAdapter(child: _shelf(0, autofocus: true)),
          SliverToBoxAdapter(child: _shelf(1)),
          SliverToBoxAdapter(child: _shelf(2)),
          SliverToBoxAdapter(child: _shelf(3)),
          SliverList.builder(itemCount: 80, itemBuilder: (_, i) => _row(i)),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    var last = controller.offset;
    var moved = 0;
    final seen = <String>{};
    for (var n = 0; n < 48; n++) {
      await _down(tester);
      final rect = _focusedRect();
      expect(rect, isNotNull, reason: 'focus lost at press $n');
      expect(
        rect!.top >= 0 && rect.bottom <= _viewport.height,
        isTrue,
        reason: 'press $n: focused rect $rect outside the viewport',
      );
      expect(
        controller.offset,
        greaterThanOrEqualTo(last - 0.5),
        reason: 'press $n: scroll went backwards (oscillation)',
      );
      // TV-safe context: unless the list is at its end, keep >= 40 dp below.
      if (controller.offset < controller.position.maxScrollExtent - 1) {
        expect(
          rect.bottom,
          lessThanOrEqualTo(_viewport.height - 40),
          reason: 'press $n: no context below $rect',
        );
      }
      last = controller.offset;
      if (seen.add(_focusedKey())) moved++;
    }
    expect(moved, greaterThan(35), reason: 'focus must keep advancing');
    // Reached the lazily built queue far below the shelves.
    expect(controller.offset, greaterThan(1000));
  });

  testWidgets('nested same-axis lists (queue inside a scrolled panel)', (
    tester,
  ) async {
    // Mirrors Now Playing on TV: a 720 dp panel in a vertical scroll view
    // (viewport is only 540) holding a vertically scrolling queue list.
    final outer = ScrollController();
    final inner = ScrollController();
    addTearDown(outer.dispose);
    addTearDown(inner.dispose);
    await _pumpHost(
      tester,
      SingleChildScrollView(
        controller: outer,
        child: SizedBox(
          height: 720,
          child: Column(
            children: [
              const SizedBox(height: 300, child: Center(child: Text('Info'))),
              VyroFocusable(
                key: const ValueKey('play'),
                autofocus: true,
                onTap: () {},
                child: const SizedBox(height: 56, width: 200),
              ),
              Expanded(
                child: ListView.builder(
                  controller: inner,
                  itemExtent: 64,
                  itemCount: 60,
                  itemBuilder: (_, i) => _row(i),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    var lastOuter = outer.offset;
    var lastInner = inner.hasClients ? inner.offset : 0.0;
    final seen = <String>{};
    for (var n = 0; n < 45; n++) {
      await _down(tester);
      final rect = _focusedRect();
      expect(rect, isNotNull, reason: 'focus lost at press $n');
      expect(
        rect!.top >= 0 && rect.bottom <= _viewport.height,
        isTrue,
        reason: 'press $n: focused rect $rect outside the viewport',
      );
      expect(outer.offset, greaterThanOrEqualTo(lastOuter - 0.5));
      expect(inner.offset, greaterThanOrEqualTo(lastInner - 0.5));
      lastOuter = outer.offset;
      lastInner = inner.offset;
      seen.add(_focusedKey());
    }
    expect(seen.length, greaterThan(40));
  });

  testWidgets('moving up scrolls back and never skips content', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await _pumpHost(
      tester,
      CustomScrollView(
        controller: controller,
        slivers: [
          SliverToBoxAdapter(child: _shelf(0, autofocus: true)),
          SliverToBoxAdapter(child: _shelf(1)),
          SliverToBoxAdapter(child: _shelf(2)),
          SliverList.builder(itemCount: 40, itemBuilder: (_, i) => _row(i)),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    for (var n = 0; n < 20; n++) {
      await _down(tester);
    }
    var last = controller.offset;
    for (var n = 0; n < 20; n++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final rect = _focusedRect()!;
      expect(rect.top >= 0 && rect.bottom <= _viewport.height, isTrue);
      expect(controller.offset, lessThanOrEqualTo(last + 0.5));
      last = controller.offset;
    }
  });

  testWidgets('horizontal shelf item far right is brought into view', (
    tester,
  ) async {
    await _pumpHost(tester, ListView(children: [_shelf(0, autofocus: true)]));
    await tester.pump(const Duration(milliseconds: 300));
    for (var n = 0; n < 8; n++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final rect = _focusedRect()!;
      expect(rect.left >= 0 && rect.right <= _viewport.width, isTrue);
    }
  });
}
