import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/core/utils/thumbnail_url.dart';
import 'package:vyro/shared/widgets/vyro_art.dart';

const _lh3 = 'https://lh3.googleusercontent.com/AbC-123_xyz';
const _yt = 'https://i.ytimg.com/vi/dQw4w9WgXcQ';

void main() {
  tearDown(() => VyroDevice.debugIsTv = false);

  group('VyroThumbnailUrl.decodePx', () {
    test('phone caps at 720', () {
      expect(VyroThumbnailUrl.decodePx(logicalPx: 360, dpr: 3), 720);
      expect(VyroThumbnailUrl.decodePx(logicalPx: 56, dpr: 3), 168);
    });
    test('desktop caps at 1080', () {
      expect(
        VyroThumbnailUrl.decodePx(
          logicalPx: 600,
          dpr: 2,
          form: VyroFormFactor.desktop,
        ),
        1080,
      );
    });
    test('tv uses min(dpr, 2) and caps at 720', () {
      expect(
        VyroThumbnailUrl.decodePx(
          logicalPx: 300,
          dpr: 3.5,
          form: VyroFormFactor.tv,
        ),
        600,
      );
      expect(
        VyroThumbnailUrl.decodePx(
          logicalPx: 700,
          dpr: 2,
          form: VyroFormFactor.tv,
        ),
        720,
      );
      // Full-screen cover opts in explicitly, still bounded by displayed size.
      expect(
        VyroThumbnailUrl.decodePx(
          logicalPx: 540,
          dpr: 2,
          form: VyroFormFactor.tv,
          explicit: 1080,
        ),
        1080,
      );
    });
    test('decoded bytes estimate', () {
      expect(VyroThumbnailUrl.decodedBytes(720), 2073600);
      expect(VyroThumbnailUrl.decodedBytes(720, landscape: true), 3686400);
    });
    test('explicit override clamps; tv never exceeds displayed size', () {
      expect(VyroThumbnailUrl.decodePx(dpr: 3, explicit: 900), 900);
      expect(VyroThumbnailUrl.decodePx(dpr: 3, explicit: 5000), 1080);
      expect(VyroThumbnailUrl.decodePx(logicalPx: 1000, dpr: 1, form: VyroFormFactor.tv), 720);
      expect(
        VyroThumbnailUrl.decodePx(
          logicalPx: 200,
          dpr: 1,
          form: VyroFormFactor.tv,
          explicit: 900,
        ),
        200,
      );
    });
    test('unknown size falls back to 640 and min is 64', () {
      expect(VyroThumbnailUrl.decodePx(dpr: 2), 640);
      expect(VyroThumbnailUrl.decodePx(logicalPx: 10, dpr: 1), 64);
    });
  });

  group('Google CDN', () {
    final table = <(String, int, String)>[
      ('$_lh3=w60-h60-l90-rj', 300, '$_lh3=w360-h360-l90-rj'),
      ('$_lh3=w120-h120-l90-rj', 500, '$_lh3=w544-h544-l90-rj'),
      ('$_lh3=w544-h544-l90-rj', 100, '$_lh3=w120-h120-l90-rj'),
      ('$_lh3=w544-h544-l90-rj', 2000, '$_lh3=w1080-h1080-l90-rj'),
      ('$_lh3=s120', 400, '$_lh3=s544'),
      ('$_lh3=s88-c-k-c0x00ffffff-no-rj', 226, '$_lh3=s226-c-k-c0x00ffffff-no-rj'),
      (
        'https://yt3.ggpht.com/ytc/Zz9=s176-c-k-c0x00ffffff-no-rj',
        700,
        'https://yt3.ggpht.com/ytc/Zz9=s720-c-k-c0x00ffffff-no-rj',
      ),
      ('$_lh3=w1200-h675-l90-rj', 360, '$_lh3=w640-h360-l90-rj'),
    ];
    for (final (input, px, expected) in table) {
      test('$input @$px', () {
        expect(VyroThumbnailUrl.forPixels(input, px), expected);
      });
    }

    test('fallback chain ends with the original url', () {
      final c = VyroThumbnailUrl.candidates('$_lh3=w60-h60-l90-rj', 300);
      expect(c, ['$_lh3=w360-h360-l90-rj', '$_lh3=w60-h60-l90-rj']);
    });

    test('google url without size params is unchanged', () {
      expect(VyroThumbnailUrl.forPixels(_lh3, 500), _lh3);
    });

    test('forSize applies form factor caps', () {
      const u = '$_lh3=w544-h544-l90-rj';
      expect(
        VyroThumbnailUrl.forSize(u, 500, 3),
        '$_lh3=w720-h720-l90-rj',
      );
      expect(
        VyroThumbnailUrl.forSize(u, 500, 3, form: VyroFormFactor.tv),
        '$_lh3=w720-h720-l90-rj',
      );
      expect(
        VyroThumbnailUrl.forSize(u, 500, 3, form: VyroFormFactor.desktop),
        '$_lh3=w1080-h1080-l90-rj',
      );
    });
  });

  group('ytimg', () {
    test('upgrades by target height, never downgrades', () {
      expect(
        VyroThumbnailUrl.forPixels('$_yt/hqdefault.jpg', 100),
        '$_yt/hqdefault.jpg',
      );
      expect(
        VyroThumbnailUrl.forPixels('$_yt/default.jpg', 170),
        '$_yt/mqdefault.jpg',
      );
      expect(
        VyroThumbnailUrl.forPixels('$_yt/hqdefault.jpg', 300),
        '$_yt/hqdefault.jpg',
      );
      expect(
        VyroThumbnailUrl.forPixels('$_yt/hqdefault.jpg', 470),
        '$_yt/sddefault.jpg',
      );
      expect(
        VyroThumbnailUrl.forPixels('$_yt/hqdefault.jpg', 1080),
        '$_yt/maxresdefault.jpg',
      );
    });

    test('fallback chain steps down to the original', () {
      expect(VyroThumbnailUrl.candidates('$_yt/hqdefault.jpg', 1080), [
        '$_yt/maxresdefault.jpg',
        '$_yt/sddefault.jpg',
        '$_yt/hqdefault.jpg',
      ]);
    });

    test('keeps webp path and extension', () {
      expect(
        VyroThumbnailUrl.forPixels(
          'https://i.ytimg.com/vi_webp/dQw4w9WgXcQ/mqdefault.webp',
          700,
        ),
        'https://i.ytimg.com/vi_webp/dQw4w9WgXcQ/maxresdefault.webp',
      );
    });

    test('signed (query) urls are left untouched', () {
      const u = '$_yt/hqdefault.jpg?sqp=abc&rs=def';
      expect(VyroThumbnailUrl.forPixels(u, 1080), u);
      expect(VyroThumbnailUrl.isLandscapeVideoThumb(u), isFalse);
    });

    test('isLandscapeVideoThumb', () {
      expect(VyroThumbnailUrl.isLandscapeVideoThumb('$_yt/hqdefault.jpg'), true);
      expect(VyroThumbnailUrl.isLandscapeVideoThumb('$_lh3=s120'), false);
    });
  });

  group('unknown hosts', () {
    test('unchanged', () {
      for (final u in [
        'https://example.com/cover.jpg',
        'https://cdn.scdn.co/image/abc',
        'https://i.scdn.co/image/ab67616d=w60-h60',
        'not a url',
      ]) {
        expect(VyroThumbnailUrl.forPixels(u, 1000), u);
        expect(VyroThumbnailUrl.candidates(u, 1000), [u]);
      }
    });
  });

  group('VyroArt', () {
    Future<void> pump(
      WidgetTester tester, {
      required Size screen,
      required double dpr,
      required String url,
      double? size,
      Key? key,
    }) async {
      tester.view.physicalSize = screen * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.dark,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: VyroArt(thumbnailUrl: url, size: size),
            ),
          ),
        ),
      );
    }

    ResizeImage resize(WidgetTester tester) {
      final image = tester.widget<Image>(find.byType(Image));
      return image.image as ResizeImage;
    }

    testWidgets('TV 1080p large cover decodes at displayed size', (
      tester,
    ) async {
      VyroDevice.debugIsTv = true;
      await pump(
        tester,
        screen: const Size(960, 540),
        dpr: 2,
        size: 300,
        url: 'https://lh3.googleusercontent.com/x=w120-h120-l90-rj',
      );
      final r = resize(tester);
      expect(r.width, 600);
      expect(r.height, isNull);
      expect(
        (r.imageProvider as NetworkImage).url,
        'https://lh3.googleusercontent.com/x=w720-h720-l90-rj',
      );
    });

    testWidgets('TV caps dpr at 2 and decode at 720', (tester) async {
      VyroDevice.debugIsTv = true;
      await pump(
        tester,
        screen: const Size(1280, 720),
        dpr: 3,
        size: 700,
        url: 'https://lh3.googleusercontent.com/x=w120-h120-l90-rj',
      );
      expect(resize(tester).width, 720);
    });

    testWidgets('TV full-screen cover may opt in to 1080', (tester) async {
      VyroDevice.debugIsTv = true;
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.dark,
          home: const Scaffold(
            body: VyroArt(
              thumbnailUrl: 'https://lh3.googleusercontent.com/x=w544-h544-l90-rj',
              size: 540,
              cacheSize: 1080,
            ),
          ),
        ),
      );
      expect(resize(tester).width, 1080);
    });

    testWidgets('phone small row stays small', (tester) async {
      await pump(
        tester,
        screen: const Size(360, 640),
        dpr: 3,
        size: 56,
        url: 'https://lh3.googleusercontent.com/x=w544-h544-l90-rj',
      );
      final r = resize(tester);
      expect(r.width, 168);
      expect(
        (r.imageProvider as NetworkImage).url,
        'https://lh3.googleusercontent.com/x=w226-h226-l90-rj',
      );
    });

    testWidgets('phone hero is capped at 720', (tester) async {
      await pump(
        tester,
        screen: const Size(360, 640),
        dpr: 3,
        size: 340,
        url: 'https://lh3.googleusercontent.com/x=w120-h120-l90-rj',
      );
      expect(resize(tester).width, 720);
    });

    testWidgets('video thumb decodes by height', (tester) async {
      VyroDevice.debugIsTv = true;
      await pump(
        tester,
        screen: const Size(960, 540),
        dpr: 2,
        size: 300,
        url: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      final r = resize(tester);
      expect(r.width, isNull);
      expect(r.height, 600);
      expect(
        (r.imageProvider as NetworkImage).url,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
      );
    });

    testWidgets('failed larger url steps down once per failure, then icon', (
      tester,
    ) async {
      // The test binding answers every HTTP request with an error, so each
      // candidate fails in turn.
      final seen = <String>[];
      VyroDevice.debugIsTv = true;
      await pump(
        tester,
        screen: const Size(960, 540),
        dpr: 2,
        size: 300,
        url: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      for (var i = 0; i < 8; i++) {
        final finder = find.byType(Image);
        if (finder.evaluate().isEmpty) break;
        final url = (resize(tester).imageProvider as NetworkImage).url;
        if (seen.isEmpty || seen.last != url) seen.add(url);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(seen, [
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/sddefault.jpg',
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      ]);
      expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
    });
  });
}
