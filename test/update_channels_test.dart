import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/app_update_service.dart';
import 'package:vyro/core/services/release_notes_parser.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/shared/widgets/vyro_update_dialog.dart';

Map<String, dynamic> _release(
  String tag,
  List<String> assets, {
  String body = '',
  bool draft = false,
  bool prerelease = false,
  String published = '2026-12-01T10:00:00Z',
}) {
  return {
    'tag_name': tag,
    'name': 'VYRO $tag',
    'body': body,
    'html_url': 'https://github.com/TheWiche/vyro/releases/tag/$tag',
    'published_at': published,
    'draft': draft,
    'prerelease': prerelease,
    'assets': [
      for (final a in assets)
        {
          'name': a,
          'browser_download_url':
              'https://github.com/TheWiche/vyro/releases/download/$tag/$a',
          'size': 1000000,
        },
    ],
  };
}

const _apkAssets = ['vyro_arm64.apk', 'vyro_universal.apk'];
const _exeAssets = ['vyro_windows_x64_setup.exe'];

http.Client _clientFor(List<Map<String, dynamic>> releases) =>
    MockClient((_) async => http.Response(jsonEncode(releases), 200));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    AppUpdateService.instance.latestCheckNotifier.value = null;
  });

  test('normalizeVersion strips channel prefixes', () {
    expect(AppUpdateService.normalizeVersion('windows-v3.6.1'), '3.6.1');
    expect(AppUpdateService.normalizeVersion('android-v3.6.0+38'), '3.6.0');
    expect(AppUpdateService.normalizeVersion('tv-3.7.0'), '3.7.0');
    expect(AppUpdateService.normalizeVersion('v3.5.0'), '3.5.0');
    expect(VyroUpdateChannel.fromTag('tv-v3.6.1'), VyroUpdateChannel.tv);
    expect(VyroUpdateChannel.fromTag('v3.6.1'), isNull);
  });

  group('per-platform channels', () {
    final all = [
      _release('v3.5.0', [..._apkAssets, ..._exeAssets]),
      _release('android-v3.6.1', _apkAssets),
      _release('tv-v3.6.1', _apkAssets),
      _release('windows-v3.6.2', _exeAssets),
    ];

    List<VyroUpdateRelease> parse(List<String> abis) => all
        .map((j) => VyroUpdateRelease.fromGitHubJson(j, supportedAbis: abis))
        .toList();

    test('each platform only sees its own newest release', () {
      final apk = parse(const ['arm64-v8a']);
      final win = parse(const ['windows-x64']);

      expect(
        AppUpdateService.candidatesForChannel(
          apk,
          VyroUpdateChannel.android,
        ).first.tagName,
        'android-v3.6.1',
      );
      expect(
        AppUpdateService.candidatesForChannel(
          apk,
          VyroUpdateChannel.tv,
        ).first.tagName,
        'tv-v3.6.1',
      );
      expect(
        AppUpdateService.candidatesForChannel(
          win,
          VyroUpdateChannel.windows,
        ).first.tagName,
        'windows-v3.6.2',
      );
    });

    test('a Windows-only release never prompts Android or TV', () async {
      final result = await AppUpdateService.instance.checkForUpdates(
        currentVersionOverride: '3.6.1+39',
        supportedAbisOverride: const ['arm64-v8a'],
        channelOverride: VyroUpdateChannel.android,
        client: _clientFor(all),
      );
      expect(result.status, VyroUpdateCheckStatus.upToDate);

      final win = await AppUpdateService.instance.checkForUpdates(
        currentVersionOverride: '3.6.1+39',
        supportedAbisOverride: const ['windows-x64'],
        channelOverride: VyroUpdateChannel.windows,
        client: _clientFor(all),
      );
      expect(win.status, VyroUpdateCheckStatus.updateAvailable);
      expect(win.release?.tagName, 'windows-v3.6.2');
      expect(win.release?.recommendedAsset?.name, endsWith('.exe'));
    });

    test('legacy combined release still updates old installs', () async {
      final result = await AppUpdateService.instance.checkForUpdates(
        currentVersionOverride: '3.4.0+36',
        supportedAbisOverride: const ['arm64-v8a'],
        channelOverride: VyroUpdateChannel.android,
        client: _clientFor([
          _release('v3.5.0', [..._apkAssets, ..._exeAssets]),
        ]),
      );
      expect(result.hasUpdate, isTrue);
      expect(result.release?.version, '3.5.0');
    });
  });

  test('changelog collects every skipped version, newest first', () async {
    final result = await AppUpdateService.instance.checkForUpdates(
      currentVersionOverride: '3.5.0+37',
      supportedAbisOverride: const ['arm64-v8a'],
      channelOverride: VyroUpdateChannel.android,
      client: _clientFor([
        _release('android-v3.6.0', _apkAssets),
        _release('android-v3.6.2', _apkAssets),
        _release('android-v3.6.1', _apkAssets),
        _release('android-v3.5.0', _apkAssets),
      ]),
    );
    expect(result.release?.version, '3.6.2');
    expect(result.changelog.map((r) => r.version), ['3.6.2', '3.6.1', '3.6.0']);
  });

  test(
    'drafts, pre-releases and releases without a package are ignored',
    () async {
      final result = await AppUpdateService.instance.checkForUpdates(
        currentVersionOverride: '3.5.0+37',
        supportedAbisOverride: const ['arm64-v8a'],
        channelOverride: VyroUpdateChannel.android,
        client: _clientFor([
          _release('android-v4.0.0', _apkAssets, draft: true),
          _release('android-v3.9.0', _apkAssets, prerelease: true),
          _release('android-v3.8.0', const []),
        ]),
      );
      expect(result.status, VyroUpdateCheckStatus.upToDate);
    },
  );

  test('rate limit gives a readable error', () async {
    final result = await AppUpdateService.instance.checkForUpdates(
      currentVersionOverride: '3.5.0',
      supportedAbisOverride: const ['arm64-v8a'],
      channelOverride: VyroUpdateChannel.android,
      client: MockClient((_) async => http.Response('{}', 403)),
    );
    expect(result.status, VyroUpdateCheckStatus.error);
    expect(result.errorMessage, contains('limitó'));
  });

  group('release notes parser', () {
    test('groups headed sections and strips markdown', () {
      final notes = VyroReleaseNotesParser.parse('''
Rediseño **completo** y soporte para TV.

## Novedades
- Compatible con [Android TV](https://example.com)
- `Ctrl+L` abre Guardar
  y se cierra con Esc

## Mejoras
* Arranque más rápido

### Correcciones
- Arreglado el desborde del buscador

## Descargas
| Archivo | Tamaño |
- vyro_arm64.apk

**Full Changelog**: https://github.com/x/y/compare/a...b
''');
      expect(notes.summary, 'Rediseño completo y soporte para TV.');
      expect(notes.sections.map((s) => s.kind), [
        VyroNoteKind.added,
        VyroNoteKind.improved,
        VyroNoteKind.fixed,
      ]);
      expect(notes.sections.first.items, [
        'Compatible con Android TV',
        'Ctrl+L abre Guardar y se cierra con Esc',
      ]);
      expect(notes.sections.last.items.single, contains('desborde'));
    });

    test('classifies headingless conventional bullets', () {
      final notes = VyroReleaseNotesParser.parse('''
- feat(tv): control remoto en toda la app
- fix: overflow en Offline
- perf: lista más fluida
''');
      expect(notes.sections.map((s) => s.title), [
        'Novedades',
        'Mejoras',
        'Correcciones',
      ]);
      expect(
        notes.sections.first.items.single,
        'Control remoto en toda la app',
      );
    });

    test('empty body yields empty notes', () {
      expect(VyroReleaseNotesParser.parse('').isEmpty, isTrue);
    });
  });

  for (final entry in {
    'phone 360x640': const Size(360, 640),
    'tv 960x540': const Size(960, 540),
  }.entries) {
    testWidgets('update dialog shows structured notes on ${entry.key}', (
      tester,
    ) async {
      VyroDevice.debugIsTv = entry.key.startsWith('tv');
      addTearDown(() => VyroDevice.debugIsTv = false);
      tester.view.physicalSize = entry.value;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      VyroUpdateRelease rel(String tag, String body) =>
          VyroUpdateRelease.fromGitHubJson(
            _release('android-v$tag', _apkAssets, body: body),
            supportedAbis: const ['arm64-v8a'],
          );
      final newer = rel('3.6.1', '## Correcciones\n- Arreglado el buscador');
      final older = rel(
        '3.6.0',
        'Compatible con TV.\n## Novedades\n- Control remoto\n## Mejoras\n- Foco visible',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showVyroUpdateDialog(
                  context,
                  release: newer,
                  currentVersion: '3.5.0',
                  changelog: [newer, older],
                  channel: VyroUpdateChannel.android,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Android'), findsOneWidget);
      expect(find.text('v3.6.1'), findsOneWidget);
      expect(find.text('v3.6.0'), findsOneWidget);
      expect(find.text('Correcciones'), findsOneWidget);
      expect(find.text('Compatible con TV.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
