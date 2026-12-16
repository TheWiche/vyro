import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vyro/core/services/app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final bytes = List<int>.generate(1000, (i) => i % 251);

  VyroUpdateRelease release(String name) {
    final asset = VyroUpdateAsset(
      name: name,
      downloadUrl: 'https://example.test/$name',
      sizeBytes: bytes.length,
    );
    return VyroUpdateRelease(
      tagName: 'v9.0.0',
      version: '9.0.0',
      title: 't',
      notes: '',
      htmlUrl: '',
      publishedAt: null,
      assets: [asset],
      recommendedAsset: asset,
    );
  }

  /// Sends [from, to) and then drops the connection.
  Stream<List<int>> cutAfter(int from, int to) async* {
    yield bytes.sublist(from, to);
    throw http.ClientException('Connection closed while receiving data');
  }

  test('a dropped connection resumes where it stopped', () async {
    final ranges = <String?>[];
    final client = MockClient.streaming((request, _) async {
      ranges.add(request.headers['Range']);
      if (ranges.length == 1) {
        return http.StreamedResponse(cutAfter(0, 400), 200);
      }
      return http.StreamedResponse(Stream.value(bytes.sublist(400)), 206);
    });

    final path = await AppUpdateService.instance.downloadUpdateApk(
      release('resume_a.apk'),
      client: client,
      retryDelays: const [Duration.zero],
    );

    expect(ranges, [null, 'bytes=400-']);
    expect(await File(path).readAsBytes(), bytes);
    await File(path).delete();
  });

  test('what was received survives for the next "Reintentar"', () async {
    var calls = 0;
    final down = MockClient.streaming((request, _) async {
      calls++;
      if (calls == 1) return http.StreamedResponse(cutAfter(0, 250), 200);
      throw const SocketException('Failed host lookup');
    });
    await expectLater(
      AppUpdateService.instance.downloadUpdateApk(
        release('resume_b.apk'),
        client: down,
        retryDelays: const [Duration.zero, Duration.zero],
      ),
      throwsA(isA<SocketException>()),
    );

    String? range;
    final back = MockClient.streaming((request, _) async {
      range = request.headers['Range'];
      return http.StreamedResponse(Stream.value(bytes.sublist(250)), 206);
    });
    final path = await AppUpdateService.instance.downloadUpdateApk(
      release('resume_b.apk'),
      client: back,
      retryDelays: const [],
    );

    expect(range, 'bytes=250-');
    expect(await File(path).readAsBytes(), bytes);
    await File(path).delete();
  });

  test('a server that ignores Range starts over cleanly', () async {
    var calls = 0;
    final client = MockClient.streaming((request, _) async {
      calls++;
      if (calls == 1) return http.StreamedResponse(cutAfter(0, 300), 200);
      return http.StreamedResponse(Stream.value(bytes), 200);
    });

    final path = await AppUpdateService.instance.downloadUpdateApk(
      release('resume_c.apk'),
      client: client,
      retryDelays: const [Duration.zero],
    );

    expect(await File(path).readAsBytes(), bytes);
    await File(path).delete();
  });
}
