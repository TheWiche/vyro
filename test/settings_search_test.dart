import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab/settings_common_widgets.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab/settings_search_index.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab/settings_text_fold.dart';

class _FakeSection extends SettingsSectionWidget {
  final String name;
  @override
  final bool androidOnly;
  @override
  final bool hiddenOnTv;

  const _FakeSection(
    this.name, {
    this.androidOnly = false,
    this.hiddenOnTv = false,
  });

  @override
  SettingsSectionData describe(BuildContext context) =>
      SettingsSectionData(id: name, label: name, entries: const []);
}

SettingsSectionData _section(
  String id,
  String label,
  List<(String, String, String)> rows,
) => SettingsSectionData(
  id: id,
  label: label,
  entries: [
    for (final r in rows)
      SettingsEntry(
        id: '$id.${r.$1}',
        title: r.$1,
        subtitle: r.$2,
        keywords: r.$3,
        child: const SizedBox(),
      ),
  ],
);

Widget _app({
  ThemeData? theme,
  double textScale = 1.0,
  VoidCallback? onThemeChanged,
}) => MaterialApp(
  theme: theme ?? VyroTheme.buildDark(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: SettingsScreen(
    currentThemeMode: ThemeMode.dark,
    onThemeModeChanged: (_) => onThemeChanged?.call(),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    VyroDevice.debugIsTv = false;
  });
  tearDown(() => VyroDevice.debugIsTv = false);

  group('foldSettingsText', () {
    test('lowercases and strips accents', () {
      expect(foldSettingsText('Caché'), 'cache');
      expect(foldSettingsText('MÚSICA Offline'), 'musica offline');
      expect(foldSettingsText('Año'), 'ano');
      expect(foldSettingsText('Wi-Fi'), 'wifi');
    });

    test('handles decomposed accents', () {
      expect(foldSettingsText('caché'), 'cache');
    });

    test('tokens split on whitespace and drop blanks', () {
      expect(foldSettingsTokens('  Calidad   Vídeo '), ['calidad', 'video']);
      expect(foldSettingsTokens('   '), isEmpty);
    });
  });

  group('SettingsSearchIndex', () {
    final sections = [
      _section('a', 'Apariencia', [
        ('Tema de la app', 'Claro u oscuro', 'dark modo'),
        ('Reducir animaciones', 'Más ligero', 'movimiento'),
      ]),
      _section('b', 'Música Offline y Caché', [
        ('Calidad de streaming', 'Alta', 'bitrate kbps'),
        ('Vaciar caché', 'Libera espacio', ''),
      ]),
      _section('c', 'Sin coincidencias', [('Otra cosa', 'x', '')]),
    ];

    List<String> ids(List<SettingsSectionData> r) => [
      for (final s in r)
        for (final e in s.entries) e.id,
    ];

    test('empty or blank query returns everything untouched', () {
      expect(
        identical(SettingsSearchIndex.filter(sections, ''), sections),
        isTrue,
      );
      expect(
        identical(SettingsSearchIndex.filter(sections, '   '), sections),
        isTrue,
      );
    });

    test('is accent and case insensitive both ways', () {
      expect(ids(SettingsSearchIndex.filter(sections, 'CACHE')), [
        'b.Calidad de streaming',
        'b.Vaciar caché',
      ]); // section label "Caché" also matches
      expect(ids(SettingsSearchIndex.filter(sections, 'vaciar cáché')), [
        'b.Vaciar caché',
      ]);
      expect(ids(SettingsSearchIndex.filter(sections, 'musica')), [
        'b.Calidad de streaming',
        'b.Vaciar caché',
      ]);
    });

    test('hidden keywords (synonyms) find the row', () {
      expect(ids(SettingsSearchIndex.filter(sections, 'bitrate')), [
        'b.Calidad de streaming',
      ]);
      expect(ids(SettingsSearchIndex.filter(sections, 'Oscuro')), [
        'a.Tema de la app',
      ]);
    });

    test('all tokens must match; sections without hits are dropped', () {
      final r = SettingsSearchIndex.filter(sections, 'calidad bitrate');
      expect(r.map((s) => s.id), ['b']);
      expect(SettingsSearchIndex.filter(sections, 'calidad zzz'), isEmpty);
    });

    test('keeps only matching rows inside a section', () {
      final r = SettingsSearchIndex.filter(sections, 'animaciones');
      expect(r.single.entries.map((e) => e.title), ['Reducir animaciones']);
    });
  });

  group('platform gating', () {
    const all = [
      _FakeSection('common'),
      _FakeSection('androidPhone', androidOnly: true, hiddenOnTv: true),
      _FakeSection('notTv', hiddenOnTv: true),
    ];
    List<String> names(bool tv, bool android) => [
      for (final s in SettingsSectionWidget.gate(
        all,
        isTv: tv,
        isAndroid: android,
      ))
        (s as _FakeSection).name,
    ];

    test('phone android shows everything', () {
      expect(names(false, true), ['common', 'androidPhone', 'notTv']);
    });
    test('desktop hides android-only', () {
      expect(names(false, false), ['common', 'notTv']);
    });
    test('tv shows only the reduced set', () {
      expect(names(true, true), ['common']);
    });
  });

  group('settings screen search', () {
    void useSize(WidgetTester tester, Size size) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });
    }

    testWidgets('real entries have unique ids and cover key synonyms', (
      tester,
    ) async {
      useSize(tester, const Size(1000, 900));
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(milliseconds: 300));

      final sections = <SettingsSectionData>[];
      for (final element
          in find
              .byWidgetPredicate((w) => w is SettingsSectionWidget)
              .evaluate()) {
        sections.add(
          (element.widget as SettingsSectionWidget).describe(element),
        );
      }
      // Sections are built lazily only if on screen; at 1000x900 the first ones are.
      expect(sections, isNotEmpty);
      final ids = [
        for (final s in sections)
          for (final e in s.entries) e.id,
      ];
      expect(ids.toSet().length, ids.length, reason: 'duplicate entry ids');

      List<String> hit(String q) => [
        for (final s in SettingsSearchIndex.filter(sections, q))
          for (final e in s.entries) e.id,
      ];
      expect(hit('tema'), contains('appearance.theme'));
      expect(hit('OSCURO'), contains('appearance.theme'));
      expect(hit('negro'), contains('appearance.amoled'));
    });

    testWidgets('typing filters, shows section header, toggle still works', (
      tester,
    ) async {
      useSize(tester, const Size(800, 1000));
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Tema de la app'), findsOneWidget);
      expect(find.text('Buscar en ajustes'), findsOneWidget); // hint

      await tester.enterText(find.byType(TextField), 'AMOLED');
      await tester.pump();

      expect(find.text('Negro puro (AMOLED)'), findsOneWidget);
      expect(find.text('Tema de la app'), findsNothing);
      expect(find.text('Apariencia'), findsOneWidget); // small section header
      expect(find.text('Acerca de y actualizaciones'), findsNothing);

      // Pure black is the default; the toggle turns it off.
      expect(SettingsService.instance.getAmoledDark(), isTrue);
      await tester.tap(find.text('Negro puro (AMOLED)'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(SettingsService.instance.getAmoledDark(), isFalse);
      final sw = tester.widget<SettingsSwitchTile>(
        find.byType(SettingsSwitchTile),
      );
      expect(sw.value, isFalse);
    });

    testWidgets('accent-insensitive and synonym queries', (tester) async {
      useSize(tester, const Size(800, 1000));
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'cache');
      await tester.pump();
      expect(find.text('Espacio para canciones guardadas'), findsOneWidget);
      expect(find.text('Borrar canciones guardadas'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'bitrate');
      await tester.pump();
      expect(find.text('Calidad por internet'), findsOneWidget);
      expect(find.text('Borrar canciones guardadas'), findsNothing);

      await tester.enterText(find.byType(TextField), 'actualizar');
      await tester.pump();
      expect(find.text('Buscar actualizaciones'), findsOneWidget);
      expect(find.text('Buscar al iniciar'), findsOneWidget);
    });

    testWidgets('empty result offers to clear and restores the list', (
      tester,
    ) async {
      useSize(tester, const Size(800, 1000));
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'zzzqq');
      await tester.pump();
      expect(
        find.text('No hay ajustes que coincidan con “zzzqq”'),
        findsOneWidget,
      );
      expect(find.text('Tema de la app'), findsNothing);

      await tester.tap(find.text('Borrar búsqueda'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tema de la app'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
    });

    testWidgets('clear button empties the query', (tester) async {
      useSize(tester, const Size(800, 1000));
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'amoled');
      await tester.pump();
      await tester.tap(find.byTooltip('Borrar búsqueda'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tema de la app'), findsOneWidget);
    });

    for (final scale in [1.0, 1.6]) {
      testWidgets(
        'field is >= 48dp, labeled and survives keyboard inset (text x$scale)',
        (tester) async {
          final handle = tester.ensureSemantics();
          useSize(tester, const Size(360, 640));
          await tester.pumpWidget(_app(textScale: scale));
          await tester.pump(const Duration(milliseconds: 300));

          final size = tester.getSize(find.byType(TextField));
          expect(size.height, greaterThanOrEqualTo(48));
          expect(find.bySemanticsLabel('Buscar en ajustes'), findsWidgets);

          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await tester.enterText(find.byType(TextField), 'wifi');
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
          // Field stays on screen above the keyboard.
          final rect = tester.getRect(find.byType(TextField));
          expect(rect.bottom, lessThanOrEqualTo(640 - 300));
          handle.dispose();
        },
      );
    }

    for (final entry in {
      'light': VyroTheme.buildLight(),
      'dark': VyroTheme.buildDark(),
      'amoled': VyroTheme.buildDark(amoled: true),
    }.entries) {
      testWidgets('search works with ${entry.key} theme', (tester) async {
        useSize(tester, const Size(360, 640));
        await tester.pumpWidget(_app(theme: entry.value, textScale: 1.6));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(find.byType(TextField), 'negro');
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Negro puro (AMOLED)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('TV: no search field and reduced sections still render', (
      tester,
    ) async {
      VyroDevice.debugIsTv = true;
      useSize(tester, const Size(1280, 720));
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Apariencia'), findsOneWidget);
      expect(find.text('Carpetas de descarga'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
