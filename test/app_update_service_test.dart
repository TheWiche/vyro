import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/app_update_service.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';
import 'package:vyro/shared/widgets/vyro_update_dialog.dart';

Map<String, dynamic> _sampleReleaseJson({
  String tagName = 'v3.2.0',
  String body = 'Sistema de actualizaciones OTA desde GitHub Releases.',
}) {
  return {
    'tag_name': tagName,
    'name': 'VYRO $tagName',
    'body': body,
    'html_url': 'https://github.com/TheWiche/vyro/releases/tag/$tagName',
    'published_at': '2026-12-07T18:00:00Z',
    'draft': false,
    'assets': [
      {
        'name': 'vyro_${tagName}_arm64.apk',
        'browser_download_url':
            'https://github.com/TheWiche/vyro/releases/download/$tagName/vyro_${tagName}_arm64.apk',
        'size': 24100000,
      },
      {
        'name': 'vyro_${tagName}_armeabi-v7a.apk',
        'browser_download_url':
            'https://github.com/TheWiche/vyro/releases/download/$tagName/vyro_${tagName}_armeabi-v7a.apk',
        'size': 22900000,
      },
      {
        'name': 'vyro_${tagName}_x86_64.apk',
        'browser_download_url':
            'https://github.com/TheWiche/vyro/releases/download/$tagName/vyro_${tagName}_x86_64.apk',
        'size': 25300000,
      },
      {
        'name': 'vyro_${tagName}_universal.apk',
        'browser_download_url':
            'https://github.com/TheWiche/vyro/releases/download/$tagName/vyro_${tagName}_universal.apk',
        'size': 58400000,
      },
    ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    AppUpdateService.instance.latestCheckNotifier.value = null;
  });

  group('AppUpdateService version & ABI selection', () {
    test('compares semantic versions numerically ignoring build suffix', () {
      expect(AppUpdateService.isNewerVersion('v3.2.0', '3.1.1+33'), isTrue);
      expect(AppUpdateService.isNewerVersion('v3.10.0', '3.2.0+34'), isTrue);
      expect(AppUpdateService.isNewerVersion('v3.2.0', '3.2.0+34'), isFalse);
      expect(AppUpdateService.isNewerVersion('v3.1.1', '3.2.0+34'), isFalse);
      expect(AppUpdateService.normalizeVersion('V3.2.0+34'), '3.2.0');
    });

    test('picks ABI-specific APK asset with universal fallback', () {
      final release = VyroUpdateRelease.fromGitHubJson(
        _sampleReleaseJson(),
        supportedAbis: const ['arm64-v8a', 'armeabi-v7a'],
      );
      expect(release.recommendedAsset?.name, 'vyro_v3.2.0_arm64.apk');

      final armeabi = AppUpdateService.selectBestApkAsset(
        release.assets,
        const ['armeabi-v7a'],
      );
      expect(armeabi?.name, 'vyro_v3.2.0_armeabi-v7a.apk');

      final x8664 = AppUpdateService.selectBestApkAsset(release.assets, const [
        'x86_64',
      ]);
      expect(x8664?.name, 'vyro_v3.2.0_x86_64.apk');

      final unknown = AppUpdateService.selectBestApkAsset(
        release.assets,
        const ['riscv64'],
      );
      expect(unknown?.name, 'vyro_v3.2.0_universal.apk');
    });
  });

  group('AppUpdateService GitHub check & Settings persistence', () {
    test(
      'detects newer release, respects skipped version, and allows manual recheck',
      () async {
        final mockClient = MockClient(
          (_) async => http.Response(jsonEncode(_sampleReleaseJson()), 200),
        );

        final firstCheck = await AppUpdateService.instance.checkForUpdates(
          currentVersionOverride: '3.1.1+33',
          supportedAbisOverride: const ['arm64-v8a'],
          client: mockClient,
        );
        expect(firstCheck.status, VyroUpdateCheckStatus.updateAvailable);
        expect(firstCheck.release?.version, '3.2.0');
        expect(
          firstCheck.release?.recommendedAsset?.name,
          'vyro_v3.2.0_arm64.apk',
        );

        await SettingsService.instance.setSkippedUpdateVersion('3.2.0');

        final startupSkipped = await AppUpdateService.instance.checkForUpdates(
          ignoreSkipped: false,
          currentVersionOverride: '3.1.1+33',
          supportedAbisOverride: const ['arm64-v8a'],
          client: mockClient,
        );
        expect(startupSkipped.status, VyroUpdateCheckStatus.skippedByUser);
        expect(startupSkipped.isNewerReleasePresent, isTrue);

        final manualCheck = await AppUpdateService.instance.checkForUpdates(
          ignoreSkipped: true,
          currentVersionOverride: '3.1.1+33',
          supportedAbisOverride: const ['arm64-v8a'],
          client: mockClient,
        );
        expect(manualCheck.status, VyroUpdateCheckStatus.updateAvailable);

        final upToDateCheck = await AppUpdateService.instance.checkForUpdates(
          currentVersionOverride: '3.2.0+34',
          supportedAbisOverride: const ['arm64-v8a'],
          client: mockClient,
        );
        expect(upToDateCheck.status, VyroUpdateCheckStatus.upToDate);
      },
    );

    test('persists auto-check toggle in SettingsService', () async {
      expect(SettingsService.instance.getAutoCheckUpdates(), isTrue);
      await SettingsService.instance.setAutoCheckUpdates(false);
      expect(SettingsService.instance.getAutoCheckUpdates(), isFalse);
    });
  });

  group('Update sources', () {
    Map<String, dynamic> manifest({
      String latest = '3.10.0',
      List<String> history = const ['3.9.0', '3.8.0'],
    }) => {
      'schema': 1,
      'channels': {
        'tv': {
          'version': latest,
          'tag': 'tv-v$latest',
          'title': 'VYRO TV v$latest',
          'notes': 'Notas de $latest',
          'htmlUrl':
              'https://github.com/TheWiche/vyro/releases/tag/tv-v$latest',
          'publishedAt': '2026-12-15T10:00:00Z',
          'assets': [
            {
              'name': 'vyro_tv_arm64.apk',
              'url':
                  'https://github.com/TheWiche/vyro/releases/download/tv-v$latest/vyro_tv_arm64.apk',
              'size': 24000000,
              'sha256': 'ABCDEF',
            },
            {
              'name': 'vyro_tv_universal.apk',
              'url':
                  'https://github.com/TheWiche/vyro/releases/download/tv-v$latest/vyro_tv_universal.apk',
              'size': 58000000,
            },
          ],
          'history': [
            for (final v in history)
              {
                'version': v,
                'tag': 'tv-v$v',
                'notes': 'Notas de $v',
                'publishedAt': '2026-12-01T10:00:00Z',
              },
          ],
        },
      },
    };

    test(
      'latest.json is used first: newest build, folded changelog',
      () async {
        final urls = <Uri>[];
        final client = MockClient((req) async {
          urls.add(req.url);
          if (req.url.host == 'thewiche.github.io') {
            return http.Response(jsonEncode(manifest()), 200);
          }
          return http.Response('[]', 200);
        });
        final result = await AppUpdateService.instance.checkForUpdates(
          currentVersionOverride: '3.7.0+30',
          supportedAbisOverride: const ['arm64-v8a'],
          channelOverride: VyroUpdateChannel.tv,
          client: client,
        );
        expect(urls.map((u) => u.host), contains('thewiche.github.io'));
        expect(result.status, VyroUpdateCheckStatus.updateAvailable);
        expect(result.release?.version, '3.10.0');
        expect(result.release?.recommendedAsset?.name, 'vyro_tv_arm64.apk');
        expect(result.release?.recommendedAsset?.sha256, 'abcdef');
        // 3.9.0 and 3.8.0 are folded into one changelog: a single dialog.
        expect(result.changelog.map((r) => r.version), [
          '3.10.0',
          '3.9.0',
          '3.8.0',
        ]);
      },
    );

    test(
      'a stale latest.json never hides a newer release on GitHub',
      () async {
        final client = MockClient((req) async {
          if (req.url.host == 'thewiche.github.io') {
            return http.Response(jsonEncode(manifest(latest: '3.10.0')), 200);
          }
          return http.Response(
            jsonEncode([_sampleReleaseJson(tagName: 'tv-v3.10.1')]),
            200,
          );
        });
        final result = await AppUpdateService.instance.checkForUpdates(
          currentVersionOverride: '3.6.0+20',
          supportedAbisOverride: const ['arm64-v8a'],
          channelOverride: VyroUpdateChannel.tv,
          client: client,
        );
        expect(result.status, VyroUpdateCheckStatus.updateAvailable);
        expect(result.release?.version, '3.10.1');
      },
    );

    test('GitHub failing does not break a good latest.json', () async {
      final client = MockClient((req) async {
        if (req.url.host == 'thewiche.github.io') {
          return http.Response(jsonEncode(manifest()), 200);
        }
        return http.Response('rate limited', 403);
      });
      final result = await AppUpdateService.instance.checkForUpdates(
        currentVersionOverride: '3.7.0+30',
        supportedAbisOverride: const ['arm64-v8a'],
        channelOverride: VyroUpdateChannel.tv,
        client: client,
      );
      expect(result.status, VyroUpdateCheckStatus.updateAvailable);
      expect(result.release?.version, '3.10.0');
    });

    test(
      'manifest already on the installed version means up to date',
      () async {
        final client = MockClient(
          (_) async => http.Response(jsonEncode(manifest()), 200),
        );
        final result = await AppUpdateService.instance.checkForUpdates(
          currentVersionOverride: '3.10.0+43',
          supportedAbisOverride: const ['arm64-v8a'],
          channelOverride: VyroUpdateChannel.tv,
          client: client,
        );
        expect(result.status, VyroUpdateCheckStatus.upToDate);
      },
    );

    test(
      'falls back to the GitHub API when latest.json is unavailable',
      () async {
        final client = MockClient((req) async {
          if (req.url.host == 'thewiche.github.io') {
            return http.Response('Not found', 404);
          }
          return http.Response(
            jsonEncode([_sampleReleaseJson(tagName: 'tv-v3.10.0')]),
            200,
          );
        });
        final result = await AppUpdateService.instance.checkForUpdates(
          currentVersionOverride: '3.9.0+42',
          supportedAbisOverride: const ['arm64-v8a'],
          channelOverride: VyroUpdateChannel.tv,
          client: client,
        );
        expect(result.status, VyroUpdateCheckStatus.updateAvailable);
        expect(result.release?.version, '3.10.0');
      },
    );

    test('a malformed manifest also falls back instead of failing', () async {
      final client = MockClient((req) async {
        if (req.url.host == 'thewiche.github.io') {
          return http.Response('<html>oops</html>', 200);
        }
        return http.Response(
          jsonEncode([_sampleReleaseJson(tagName: 'tv-v3.10.0')]),
          200,
        );
      });
      final result = await AppUpdateService.instance.checkForUpdates(
        currentVersionOverride: '3.9.0+42',
        supportedAbisOverride: const ['arm64-v8a'],
        channelOverride: VyroUpdateChannel.tv,
        client: client,
      );
      expect(result.release?.version, '3.10.0');
    });

    test(
      'API fallback follows pages: newest of 40 interleaved releases',
      () async {
        // 3 platforms x versions; the newest tv build sits on page 2 because the
        // first page is filled with older/other-platform releases.
        final page1 = <Map<String, dynamic>>[
          for (var i = 0; i < 100; i++)
            _sampleReleaseJson(tagName: 'android-v3.${i % 9}.0'),
        ];
        final page2 = <Map<String, dynamic>>[
          _sampleReleaseJson(tagName: 'tv-v3.10.0'),
        ];
        final pagesAsked = <String>[];
        final client = MockClient((req) async {
          if (req.url.host == 'thewiche.github.io') {
            return http.Response('nope', 404);
          }
          final page = req.url.queryParameters['page'] ?? '1';
          pagesAsked.add(page);
          return http.Response(jsonEncode(page == '1' ? page1 : page2), 200);
        });
        final result = await AppUpdateService.instance.checkForUpdates(
          currentVersionOverride: '3.9.0+42',
          supportedAbisOverride: const ['arm64-v8a'],
          channelOverride: VyroUpdateChannel.tv,
          client: client,
        );
        expect(pagesAsked, ['1', '2']);
        expect(result.status, VyroUpdateCheckStatus.updateAvailable);
        expect(result.release?.version, '3.10.0');
      },
    );

    test(
      '40 interleaved releases resolve to the newest for the channel',
      () async {
        final releases = <Map<String, dynamic>>[];
        for (var minor = 1; minor <= 10; minor++) {
          for (final platform in ['android', 'tv', 'windows']) {
            releases.add(_sampleReleaseJson(tagName: '$platform-v3.$minor.0'));
          }
        }
        releases.addAll([
          _sampleReleaseJson(tagName: 'v3.0.7'),
          _sampleReleaseJson(tagName: 'android-latest'),
          _sampleReleaseJson(tagName: 'tv-latest'),
          _sampleReleaseJson(tagName: 'windows-latest'),
        ]);
        releases.shuffle();
        final client = MockClient((req) async {
          if (req.url.host == 'thewiche.github.io') {
            return http.Response('nope', 404);
          }
          return http.Response(jsonEncode(releases), 200);
        });
        for (final channel in VyroUpdateChannel.values) {
          final result = await AppUpdateService.instance.checkForUpdates(
            currentVersionOverride: '3.2.0+34',
            supportedAbisOverride: const ['arm64-v8a'],
            channelOverride: channel,
            client: client,
          );
          expect(result.release?.version, '3.10.0', reason: channel.label);
          expect(result.release?.tagName, '${channel.tagPrefix}-v3.10.0');
        }
      },
    );
  });

  group('Updater UI widgets', () {
    testWidgets('VyroUpdateDialog renders release details and handles Omitir', (
      tester,
    ) async {
      final release = VyroUpdateRelease.fromGitHubJson(
        _sampleReleaseJson(),
        supportedAbis: const ['arm64-v8a'],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    showVyroUpdateDialog(
                      context,
                      release: release,
                      currentVersion: '3.1.1+33',
                      deviceAbi: 'arm64-v8a',
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Actualización disponible'), findsOneWidget);
      expect(find.text('v3.1.1  →  v3.2.0'), findsOneWidget);
      expect(find.text('vyro_v3.2.0_arm64.apk'), findsOneWidget);
      expect(find.text('Descargar e instalar'), findsOneWidget);
      expect(find.text('Más tarde'), findsOneWidget);

      await tester.tap(find.text('Omitir'));
      await tester.pumpAndSettle();

      expect(SettingsService.instance.getSkippedUpdateVersion(), '3.2.0');
      expect(find.text('Actualización disponible'), findsNothing);
    });

    testWidgets(
      'SettingsScreen displays unified Acerca de y actualizaciones section',
      (tester) async {
        final release = VyroUpdateRelease.fromGitHubJson(
          _sampleReleaseJson(tagName: 'v3.3.0'),
          supportedAbis: const ['arm64-v8a'],
        );
        AppUpdateService.instance.latestCheckNotifier.value =
            VyroUpdateCheckResult(
              status: VyroUpdateCheckStatus.updateAvailable,
              currentVersion: '3.2.0+34',
              deviceAbi: 'arm64-v8a',
              release: release,
            );

        await tester.pumpWidget(
          MaterialApp(
            theme: VyroTheme.buildDark(),
            home: SettingsScreen(
              currentThemeMode: ThemeMode.dark,
              onThemeModeChanged: (_) {},
            ),
          ),
        );
        await tester.pump();

        await tester.scrollUntilVisible(
          find.text('Actualización v3.3.0'),
          500,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();

        expect(find.text('Acerca de y actualizaciones'), findsOneWidget);
        expect(find.text('Buscar al iniciar'), findsOneWidget);
        expect(find.text('Actualización v3.3.0'), findsOneWidget);
      },
    );
  });
}
