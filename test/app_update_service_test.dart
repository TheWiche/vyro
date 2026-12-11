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

      final x8664 = AppUpdateService.selectBestApkAsset(
        release.assets,
        const ['x86_64'],
      );
      expect(x8664?.name, 'vyro_v3.2.0_x86_64.apk');

      final unknown = AppUpdateService.selectBestApkAsset(
        release.assets,
        const ['riscv64'],
      );
      expect(unknown?.name, 'vyro_v3.2.0_universal.apk');
    });
  });

  group('AppUpdateService GitHub check & Settings persistence', () {
    test('detects newer release, respects skipped version, and allows manual recheck',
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
    });

    test('persists auto-check toggle in SettingsService', () async {
      expect(SettingsService.instance.getAutoCheckUpdates(), isTrue);
      await SettingsService.instance.setAutoCheckUpdates(false);
      expect(SettingsService.instance.getAutoCheckUpdates(), isFalse);
    });
  });

  group('Updater UI widgets', () {
    testWidgets('VyroUpdateDialog renders release details and handles Omitir',
        (tester) async {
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
      expect(find.text('v3.1.1  ->  v3.2.0'), findsOneWidget);
      expect(find.text('vyro_v3.2.0_arm64.apk'), findsOneWidget);
      expect(find.text('Descargar e instalar'), findsOneWidget);
      expect(find.text('Más tarde'), findsOneWidget);

      await tester.tap(find.text('Omitir'));
      await tester.pumpAndSettle();

      expect(SettingsService.instance.getSkippedUpdateVersion(), '3.2.0');
      expect(find.text('Actualización disponible'), findsNothing);
    });

    testWidgets('SettingsScreen displays unified Acerca de y actualizaciones section',
        (tester) async {
      final release = VyroUpdateRelease.fromGitHubJson(
        _sampleReleaseJson(tagName: 'v3.3.0'),
        supportedAbis: const ['arm64-v8a'],
      );
      AppUpdateService.instance.latestCheckNotifier.value = VyroUpdateCheckResult(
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
    });
  });
}
