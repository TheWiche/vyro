import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/services/waveform_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/shared/widgets/vyro_pulse.dart';
import 'package:vyro/shared/widgets/vyro_track_waveform.dart';

class _FakeNative {
  final Map<String, List<double>?> responses;
  final List<String> calls = [];
  Duration delay;
  Object? throwError;

  _FakeNative(this.responses, {this.delay = Duration.zero});

  Future<List<double>?> call(String path, int buckets) async {
    calls.add(path);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (throwError != null) throw throwError!;
    return responses[path];
  }
}

Widget _host(Widget child, {double width = 300}) => MaterialApp(
  theme: VyroTheme.dark,
  home: Scaffold(
    body: Center(
      child: SizedBox(width: width, child: child),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('vyroNormalizePeaks', () {
    test('scales loudest bucket to 1 and compresses with sqrt', () {
      final out = vyroNormalizePeaks([0.0, 0.1, 0.4])!;
      expect(out[0], 0);
      expect(out[2], closeTo(1.0, 1e-9));
      expect(out[1], closeTo(0.5, 1e-9)); // sqrt(0.1/0.4)
    });

    test('quiet tracks are lifted to full range', () {
      final out = vyroNormalizePeaks([0.01, 0.02, 0.005])!;
      expect(out.reduce((a, b) => a > b ? a : b), closeTo(1.0, 1e-9));
    });

    test('returns null for empty or silent input', () {
      expect(vyroNormalizePeaks(const []), isNull);
      expect(vyroNormalizePeaks([0, 0, 0]), isNull);
    });

    test('sanitizes NaN and negatives', () {
      final out = vyroNormalizePeaks([double.nan, -1, 0.5])!;
      expect(out, [0.0, 0.0, 1.0]);
    });
  });

  group('vyroResampleAmplitudes', () {
    test('same length keeps values', () {
      final out = vyroResampleAmplitudes([0.2, 0.5, 0.9], 3);
      expect(out, [0.2, 0.5, 0.9]);
    });

    test('downsampling blends max and mean', () {
      final out = vyroResampleAmplitudes([0.2, 0.8, 0.2, 0.2], 2);
      expect(out.length, 2);
      expect(out[0], closeTo(0.5 * 0.8 + 0.5 * 0.5, 1e-9));
      expect(out[1], closeTo(0.2, 1e-9));
    });

    test('upsampling interpolates linearly', () {
      final out = vyroResampleAmplitudes([0.2, 1.0], 5);
      expect(out.first, closeTo(0.2, 1e-9));
      expect(out.last, closeTo(1.0, 1e-9));
      expect(out[2], closeTo(0.6, 1e-9));
    });

    test('clamps to 0.06..1 and handles degenerate input', () {
      final out = vyroResampleAmplitudes([0.0, 5.0], 2);
      expect(out, [0.06, 1.0]);
      expect(vyroResampleAmplitudes(const [], 3), [0.06, 0.06, 0.06]);
      expect(vyroResampleAmplitudes([0.5], 0), isEmpty);
      expect(vyroResampleAmplitudes([0.5], 3), [0.5, 0.5, 0.5]);
    });
  });

  group('VyroWaveformService', () {
    VyroWaveformService build(_FakeNative native, {int capacity = 50}) =>
        VyroWaveformService(
          nativeCompute: native.call,
          cacheDir: () async => null,
          memoryCapacity: capacity,
        );

    test('normalizes native output and caches in memory', () async {
      final native = _FakeNative({
        'a.mp3': [0.0, 0.25, 1.0],
      });
      final service = build(native);
      final first = await service.peaksFor('a.mp3', buckets: 3);
      expect(first, [0.0, 0.5, 1.0]);
      final second = await service.peaksFor('a.mp3', buckets: 3);
      expect(second, first);
      expect(native.calls.length, 1);
      expect(service.cachedPeaks('a.mp3', buckets: 3), first);
    });

    test('de-duplicates concurrent requests', () async {
      final native = _FakeNative({
        'a.mp3': [0.5, 1.0],
      }, delay: const Duration(milliseconds: 20));
      final service = build(native);
      final results = await Future.wait([
        service.peaksFor('a.mp3', buckets: 2),
        service.peaksFor('a.mp3', buckets: 2),
        service.peaksFor('a.mp3', buckets: 2),
      ]);
      expect(native.calls.length, 1);
      expect(results.every((r) => r != null), isTrue);
    });

    test(
      'returns null on null, silent, throwing and missing results',
      () async {
        final native = _FakeNative({
          'silent.mp3': [0.0, 0.0],
          'none.mp3': null,
        });
        final service = build(native);
        expect(await service.peaksFor('silent.mp3', buckets: 2), isNull);
        expect(await service.peaksFor('none.mp3', buckets: 2), isNull);
        expect(await service.peaksFor('', buckets: 2), isNull);
        native.throwError = StateError('boom');
        expect(await service.peaksFor('x.mp3', buckets: 2), isNull);
      },
    );

    test('does not retry a file that failed', () async {
      final native = _FakeNative({'bad.mp3': null});
      final service = build(native);
      await service.peaksFor('bad.mp3', buckets: 2);
      await service.peaksFor('bad.mp3', buckets: 2);
      expect(native.calls.length, 1);
    });

    test('times out a stuck decode', () async {
      final service = VyroWaveformService(
        nativeCompute: (_, _) => Completer<List<double>?>().future,
        cacheDir: () async => null,
        timeout: const Duration(milliseconds: 40),
      );
      expect(await service.peaksFor('stuck.mp3', buckets: 4), isNull);
    });

    test('LRU evicts the least recently used entry', () async {
      final native = _FakeNative({
        'a': [1.0, 0.5],
        'b': [1.0, 0.5],
        'c': [1.0, 0.5],
      });
      final service = build(native, capacity: 2);
      await service.peaksFor('a', buckets: 2);
      await service.peaksFor('b', buckets: 2);
      await service.peaksFor('a', buckets: 2); // refresh a
      await service.peaksFor('c', buckets: 2); // evicts b
      expect(native.calls, ['a', 'b', 'c']);
      await service.peaksFor('a', buckets: 2);
      expect(native.calls.length, 3);
      await service.peaksFor('b', buckets: 2);
      expect(native.calls.last, 'b');
    });

    test('persists to disk so a new instance does not decode again', () async {
      final tmp = await Directory.systemTemp.createTemp('vyro_wave_test');
      addTearDown(() => tmp.delete(recursive: true));
      final audio = File('${tmp.path}${Platform.pathSeparator}song.mp3');
      await audio.writeAsBytes([1, 2, 3, 4]);
      final cacheDir = Directory('${tmp.path}${Platform.pathSeparator}cache');

      final native1 = _FakeNative({
        audio.path: [0.1, 0.4, 0.2],
      });
      final s1 = VyroWaveformService(
        nativeCompute: native1.call,
        cacheDir: () async => cacheDir,
      );
      final first = await s1.peaksFor(audio.path, buckets: 3);
      expect(first, isNotNull);
      // Let the fire-and-forget disk write finish.
      for (var i = 0; i < 50 && !cacheDir.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(
        cacheDir.listSync().where((e) => e.path.endsWith('.json')).length,
        1,
      );

      final native2 = _FakeNative({});
      final s2 = VyroWaveformService(
        nativeCompute: native2.call,
        cacheDir: () async => cacheDir,
      );
      final second = await s2.peaksFor(audio.path, buckets: 3);
      expect(native2.calls, isEmpty);
      expect(second!.length, 3);
      for (var i = 0; i < 3; i++) {
        expect(second[i], closeTo(first![i], 0.001));
      }

      // Changing the file invalidates the entry (size/mtime in the key).
      await audio.writeAsBytes([1, 2, 3, 4, 5, 6]);
      final native3 = _FakeNative({
        audio.path: [1.0, 1.0, 1.0],
      });
      final s3 = VyroWaveformService(
        nativeCompute: native3.call,
        cacheDir: () async => cacheDir,
      );
      await s3.peaksFor(audio.path, buckets: 3);
      expect(native3.calls.length, 1);
    });
  });

  group('VyroWaveform widget', () {
    testWidgets('renders real amplitudes without overflow', (tester) async {
      final amps = List<double>.generate(200, (i) => (i % 10) / 10);
      for (final w in [80.0, 300.0, 900.0]) {
        await tester.pumpWidget(
          _host(
            VyroWaveform(seed: 's', progress: 0.4, amplitudes: amps),
            width: w,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('falls back to the seed envelope when amplitudes are null', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const VyroWaveform(seed: 's', progress: 0.4)),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('morphs when real data replaces the seed and then settles', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const VyroWaveform(seed: 's', progress: 0.4)),
      );
      await tester.pumpWidget(
        _host(
          VyroWaveform(
            seed: 's',
            progress: 0.4,
            amplitudes: List<double>.filled(100, 0.9),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      // No infinite animation: everything settles.
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('VyroTrackWaveform', () {
    VyroAudioTrack track(String path, {bool stream = false}) =>
        VyroAudioTrack(path: path, title: 't', isOnlineTrack: stream);

    test('vyroTrackHasLocalFile only accepts local files', () {
      expect(vyroTrackHasLocalFile(null), isFalse);
      expect(vyroTrackHasLocalFile(track('')), isFalse);
      expect(vyroTrackHasLocalFile(track('ytm://abc')), isFalse);
      expect(vyroTrackHasLocalFile(track('https://x/y.mp3')), isFalse);
      expect(vyroTrackHasLocalFile(track('/a/b.mp3', stream: true)), isFalse);
      expect(vyroTrackHasLocalFile(track('/a/b.mp3')), isTrue);
      expect(vyroTrackHasLocalFile(track('content://media/1')), isTrue);
    });

    testWidgets('decodes only local tracks and never streams', (tester) async {
      final native = _FakeNative({
        '/a/b.mp3': [0.3, 1.0],
      });
      final service = VyroWaveformService(
        nativeCompute: native.call,
        cacheDir: () async => null,
      );

      await tester.pumpWidget(
        _host(
          VyroTrackWaveform(
            track: track('ytm://abc', stream: true),
            progress: 0,
            service: service,
          ),
        ),
      );
      await tester.pump();
      expect(native.calls, isEmpty);

      await tester.pumpWidget(
        _host(
          VyroTrackWaveform(
            track: track('/a/b.mp3'),
            progress: 0,
            service: service,
          ),
        ),
      );
      // File.stat is real IO: let it run outside fake async.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pumpAndSettle();
      expect(native.calls, ['/a/b.mp3']);
      expect(tester.takeException(), isNull);
    });
  });
}
