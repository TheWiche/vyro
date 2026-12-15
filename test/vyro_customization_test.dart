import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_colors.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/models/download_task.dart';
import 'package:vyro/shared/widgets/vyro_format_selector.dart';
import 'package:vyro/shared/widgets/vyro_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VYRO Theme Customization & Format Selector', () {
    testWidgets(
        'VyroTheme.buildDark AMOLED & reduced animations expose VyroThemeTokens',
        (tester) async {
      final amoledDark = VyroTheme.buildDark(
        amoled: true,
        reduceAnimations: true,
      );

      expect(amoledDark.brightness, Brightness.dark);
      expect(amoledDark.scaffoldBackgroundColor, VyroColors.amoledBackground);
      expect(amoledDark.scaffoldBackgroundColor, const Color(0xFF000000));
      expect(amoledDark.colorScheme.primary, VyroColors.mintPulse);

      VyroThemeTokens? capturedTokens;
      await tester.pumpWidget(
        MaterialApp(
          theme: amoledDark,
          home: Builder(
            builder: (context) {
              capturedTokens = VyroThemeTokens.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(capturedTokens, isNotNull);
      expect(capturedTokens!.isAmoled, isTrue);
      expect(capturedTokens!.isDark, isTrue);
      expect(capturedTokens!.reduceAnimations, isTrue);
      expect(capturedTokens!.primary, VyroColors.mintPulse);
      expect(capturedTokens!.background, const Color(0xFF000000));
      expect(capturedTokens!.surface, VyroColors.amoledSurface);
    });

    testWidgets('VyroLogo renders official variant assets & wordmark',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: const Scaffold(
            body: Center(
              child: VyroLogo(
                size: 48,
                variant: VyroLogoVariant.mint,
                showWordmark: true,
              ),
            ),
          ),
        ),
      );

      final img = tester.widget<Image>(find.byType(Image));
      expect((img.image as AssetImage).assetName, 'assets/icon/vyro_logo.png');
      expect(find.text('VYRO'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildLight(),
          home: const Scaffold(
            body: Center(
              child: VyroLogo(
                size: 48,
                variant: VyroLogoVariant.dark,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final darkImg = tester.widget<Image>(find.byType(Image));
      expect(
        (darkImg.image as AssetImage).assetName,
        'assets/icon/vyro_logo_dark.png',
      );
    });

    testWidgets(
        'VyroFormatSelector renders Solo Audio and Video tiles cleanly',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.dark,
          home: Scaffold(
            body: SizedBox(
              width: 380,
              child: VyroFormatSelector(
                selectedMediaType: MediaType.audio,
                selectedQuality: VideoQuality.best,
                onMediaTypeChanged: (_) {},
                onQualityChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Solo Audio'), findsOneWidget);
      expect(find.text('Video'), findsOneWidget);
      expect(find.byIcon(Icons.music_note_outlined), findsOneWidget);
      expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);
    });

    test(
        'SettingsService persists AMOLED, animations, players, and music library prefs',
        () async {
      SharedPreferences.setMockInitialValues({});
      await SettingsService.instance.initialize();

      int notifications = 0;
      void listener() => notifications++;
      SettingsService.instance.changesNotifier.addListener(listener);

      expect(SettingsService.instance.getThemeMode(), ThemeMode.dark);
      // Fresh installs start in pure black.
      expect(SettingsService.instance.getAmoledDark(), isTrue);

      await SettingsService.instance.setAmoledDark(true);
      await SettingsService.instance.setAudioPlayer(
        packageName: 'in.krosbits.musicolet',
        appName: 'Musicolet',
      );
      await SettingsService.instance.setVideoPlayer(
        packageName: 'org.videolan.vlc',
        appName: 'VLC',
      );

      final favAfterAdd =
          await SettingsService.instance.toggleFavoriteTrackPath('/tmp/a.mp3');
      expect(favAfterAdd, isTrue);
      expect(
        SettingsService.instance.getFavoriteTrackPaths(),
        contains('/tmp/a.mp3'),
      );
      await SettingsService.instance.recordRecentTrackPath('/tmp/a.mp3');
      expect(
        SettingsService.instance.getRecentTrackPaths().first,
        '/tmp/a.mp3',
      );

      expect(SettingsService.instance.getAmoledDark(), isTrue);
      expect(
        SettingsService.instance.getAudioPlayerPackage(),
        'in.krosbits.musicolet',
      );
      expect(SettingsService.instance.getAudioPlayerName(), 'Musicolet');
      expect(
        SettingsService.instance.getVideoPlayerPackage(),
        'org.videolan.vlc',
      );
      expect(SettingsService.instance.getVideoPlayerName(), 'VLC');
      expect(notifications, 5);

      await SettingsService.instance.setAudioPlayer();
      await SettingsService.instance.setVideoPlayer(packageName: '');

      expect(SettingsService.instance.getAudioPlayerPackage(), isNull);
      expect(SettingsService.instance.getVideoPlayerPackage(), isNull);

      SettingsService.instance.changesNotifier.removeListener(listener);
    });
  });
}
