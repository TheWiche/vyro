import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/theme/vyro_colors.dart';
import 'package:vyro/core/theme/vyro_dimensions.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/models/download_task.dart';
import 'package:vyro/shared/navigation/vyro_bottom_navigation.dart';
import 'package:vyro/shared/widgets/vyro_button.dart';
import 'package:vyro/shared/widgets/vyro_download_card.dart';
import 'package:vyro/shared/widgets/vyro_format_selector.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VYRO Design System', () {
    test('Color tokens match official VYRO palette', () {
      expect(VyroColors.obsidian, const Color(0xFF0C1117));
      expect(VyroColors.slate, const Color(0xFF151C24));
      expect(VyroColors.graphite, const Color(0xFF222C36));
      expect(VyroColors.mintPulse, const Color(0xFF42DDB5));
      expect(VyroColors.ice, const Color(0xFFF1F5F7));
      expect(VyroColors.mist, const Color(0xFF8D9BAA));
      expect(VyroColors.border, const Color(0xFF28333D));
      expect(VyroColors.amoledBackground, const Color(0xFF000000));
    });

    test('Dark & Light Material 3 themes apply VYRO tokens', () {
      final dark = VyroTheme.dark;
      final light = VyroTheme.light;

      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, VyroColors.obsidian);
      expect(dark.colorScheme.primary, VyroColors.mintPulse);

      expect(light.brightness, Brightness.light);
      expect(light.scaffoldBackgroundColor, VyroColors.lightBackground);
      expect(light.colorScheme.primary, VyroColors.lightMint);
    });

    testWidgets('VyroButton renders buttonHeight and invokes onPressed',
        (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.dark,
          home: Scaffold(
            body: Center(
              child: VyroButton(
                label: 'Descargar',
                icon: Icons.download_rounded,
                onPressed: () => tapped = true,
              ),
            ),
          ),
        ),
      );

      final size = tester.getSize(find.byType(VyroButton));
      expect(size.height, VyroDimensions.buttonHeight);
      expect(find.text('Descargar'), findsOneWidget);

      await tester.tap(find.text('Descargar'));
      await tester.pump();
      expect(tapped, isTrue);
    });

    testWidgets('VyroFormatSelector distinguishes Audio and Video and switches',
        (tester) async {
      MediaType selectedType = MediaType.audio;
      VideoQuality selectedQuality = VideoQuality.best;

      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.dark,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return VyroFormatSelector(
                  selectedMediaType: selectedType,
                  selectedQuality: selectedQuality,
                  onMediaTypeChanged: (t) => setState(() => selectedType = t),
                  onQualityChanged: (q) => setState(() => selectedQuality = q),
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('Solo Audio'), findsOneWidget);
      expect(find.text('Video'), findsOneWidget);
      expect(find.text('1080p'), findsNothing);

      await tester.tap(find.text('Video'));
      await tester.pumpAndSettle();

      expect(selectedType, MediaType.video);
      expect(find.text('1080p'), findsOneWidget);

      await tester.tap(find.text('1080p'));
      await tester.pumpAndSettle();
      expect(selectedQuality, VideoQuality.p1080);
    });

    testWidgets('VyroDownloadCard shows title, progress percentage, and speed',
        (tester) async {
      final task = DownloadTask(
        id: 'id-1',
        notificationId: 1,
        url: 'https://youtube.com/watch?v=12345678901',
        title: 'Alan Walker - Faded',
        mediaType: MediaType.audio,
        fileExtension: 'mp3',
        totalBytes: 1000,
        downloadedBytes: 720,
        speedBytesPerSec: 1024 * 1024 * 8.42,
        status: DownloadStatus.downloading,
        createdAt: DateTime(2026, 11, 25),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.dark,
          home: Scaffold(
            body: VyroDownloadCard(task: task),
          ),
        ),
      );

      expect(find.text('Alan Walker - Faded'), findsOneWidget);
      expect(find.text('72%'), findsOneWidget);
      expect(find.textContaining('8.42 MB/s'), findsOneWidget);
      expect(find.text('MP3 · Audio'), findsOneWidget);
    });

    testWidgets('VyroBottomNavigation renders 4 VYRO sections and badges',
        (tester) async {
      int index = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.dark,
          home: Scaffold(
            bottomNavigationBar: VyroBottomNavigation(
              currentIndex: index,
              activeDownloadsCount: 3,
              onDestinationSelected: (i) => index = i,
            ),
          ),
        ),
      );

      expect(find.text('Inicio'), findsOneWidget);
      expect(find.text('Descargas'), findsOneWidget);
      expect(find.text('Música'), findsOneWidget);
      expect(find.text('Biblioteca'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      await tester.tap(find.text('Música'));
      await tester.pump();
      expect(index, 1);

      await tester.tap(find.text('Descargas'));
      await tester.pump();
      expect(index, 2);

      await tester.tap(find.text('Biblioteca'));
      await tester.pump();
      expect(index, 3);
    });
  });
}
