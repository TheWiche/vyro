import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vyro/core/services/storage_service.dart';
import 'package:vyro/features/downloader/data/datasources/generic_extractor.dart';
import 'package:vyro/features/downloader/data/models/download_task.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/domain/queue/download_retry_policy.dart';

/// Storage fake that keeps every file inside a throwaway directory.
class _FakeStorage implements StorageService {
  final Directory dir;
  _FakeStorage(this.dir);

  @override
  Future<String> getTempDownloadPath(String taskId, {String? suffix}) async =>
      '${dir.path}/$taskId${suffix == null ? '' : '.$suffix'}.tmp';

  @override
  Future<String> getTargetPath(
    String fileName, {
    MediaType mediaType = MediaType.video,
    dynamic duplicatePolicy,
  }) async => '${dir.path}/out_$fileName';

  @override
  Future<bool> deleteFile(String filePath) async {
    final f = File(filePath);
    if (await f.exists()) await f.delete();
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTimer implements Timer {
  final Duration delay;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;
  _FakeTimer(this.delay, this.callback);

  void fire() {
    if (cancelled || fired) return;
    fired = true;
    callback();
  }

  @override
  void cancel() => cancelled = true;

  @override
  bool get isActive => !cancelled && !fired;

  @override
  int get tick => fired ? 1 : 0;
}

void main() {
  late Directory dir;
  late List<_FakeTimer> timers;
  late DateTime now;
  late int attempts;
  late DownloadQueueManager manager;

  /// [script] returns the response (or throws) for each attempt (0-based).
  Future<http.StreamedResponse> Function(int) script = (_) async =>
      http.StreamedResponse(Stream.value([1, 2, 3]), 200);

  DownloadQueueManager build() => DownloadQueueManager.isolated(
    storageService: _FakeStorage(dir),
    genericExtractor: GenericExtractor(
      client: MockClient(
        (_) async => http.Response('', 200, headers: {'content-length': '3'}),
      ),
    ),
    retryPolicy: DownloadRetryPolicy(maxJitter: Duration.zero),
    clock: () => now,
    timerFactory: (d, cb) {
      final t = _FakeTimer(d, cb);
      timers.add(t);
      return t;
    },
    httpClientFactory: () => MockClient.streaming((req, body) async {
      final n = attempts++;
      return script(n);
    }),
  );

  DownloadTask task([String id = 'a']) => DownloadTask(
    id: id,
    notificationId: 7,
    url: 'https://example.com/$id.mp3',
    title: 'Song $id',
    mediaType: MediaType.audio,
    fileExtension: 'mp3',
    createdAt: DateTime(2026, 1, 1),
  );

  DownloadTask current([String id = 'a']) =>
      manager.currentTasks.firstWhere((t) => t.id == id);

  Future<void> until(bool Function() cond) async {
    for (var i = 0; i < 400; i++) {
      if (cond()) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('condition not met; task=${manager.currentTasks}');
  }

  Future<http.StreamedResponse> status(
    int code, {
    Map<String, String>? h,
  }) async => http.StreamedResponse(
    Stream.value(<int>[]),
    code,
    headers: h ?? const {},
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vyro_retry_test');
    timers = [];
    now = DateTime(2026, 6, 1, 12);
    attempts = 0;
    script = (_) async => http.StreamedResponse(Stream.value([1, 2, 3]), 200);
    manager = build();
    manager.setMaxConcurrency(1);
  });

  tearDown(() async {
    manager.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test(
    'retries transient 503 twice with 2s/8s backoff then completes',
    () async {
      script = (n) => n < 2
          ? status(503)
          : Future.value(http.StreamedResponse(Stream.value([1, 2, 3]), 200));
      manager.addTask(task());

      await until(() => timers.length == 1);
      var t = current();
      expect(t.status, DownloadStatus.queued);
      expect(t.isWaitingRetry, isTrue);
      expect(t.retryAttempt, 1);
      expect(t.retryAt, now.add(const Duration(seconds: 2)));
      expect(t.errorMessage, contains('503'));
      expect(timers[0].delay, const Duration(seconds: 2));

      timers[0].fire();
      await until(() => timers.length == 2);
      t = current();
      expect(t.retryAttempt, 2);
      expect(timers[1].delay, const Duration(seconds: 8));

      timers[1].fire();
      await until(() => current().status == DownloadStatus.completed);
      expect(attempts, 3);
      expect(current().retryAttempt, 0);
      expect(current().retryAt, isNull);
    },
  );

  test(
    'gives up after 3 retries, keeps last error, manual retry resets',
    () async {
      script = (_) => status(500);
      manager.addTask(task());

      for (var i = 0; i < 3; i++) {
        await until(() => timers.length == i + 1);
        expect(current().retryAttempt, i + 1);
        timers[i].fire();
      }
      await until(() => current().status == DownloadStatus.failed);
      expect(attempts, 4);
      expect(current().errorMessage, contains('500'));
      expect(current().retryAt, isNull);
      expect(timers.map((t) => t.delay).toList(), const [
        Duration(seconds: 2),
        Duration(seconds: 8),
        Duration(seconds: 20),
      ]);

      manager.retryTask('a');
      expect(current().retryAttempt, 0);
      await until(() => timers.length == 4);
      expect(current().retryAttempt, 1);
      expect(timers[3].delay, const Duration(seconds: 2));
      expect(attempts, 5);
    },
  );

  test('permanent HTTP errors fail immediately without a timer', () async {
    for (final code in [403, 404, 410]) {
      attempts = 0;
      timers.clear();
      script = (_) => status(code);
      manager.addTask(task('p$code'));
      await until(() => current('p$code').status == DownloadStatus.failed);
      expect(attempts, 1, reason: 'status $code');
      expect(timers, isEmpty, reason: 'status $code');
      expect(current('p$code').retryAttempt, 0);
    }
  });

  test('429 honors Retry-After (capped at 60s)', () async {
    script = (_) => status(429, h: {'retry-after': '300'});
    manager.addTask(task());
    await until(() => timers.length == 1);
    expect(timers[0].delay, const Duration(seconds: 60));

    script = (_) => status(503, h: {'retry-after': '30'});
    manager.addTask(task('b'));
    await until(() => timers.length == 2);
    expect(timers[1].delay, const Duration(seconds: 30));
  });

  test('mid-stream socket error is retried', () async {
    script = (n) async => n == 0
        ? http.StreamedResponse(
            Stream<List<int>>.multi((c) {
              c.add([1]);
              c.addError(const SocketException('Connection reset by peer'));
              c.close();
            }),
            200,
          )
        : http.StreamedResponse(Stream.value([1, 2, 3]), 200);
    manager.addTask(task());
    await until(() => timers.length == 1);
    // Partial temp file must not survive a failed attempt.
    expect(File('${dir.path}/a.tmp').existsSync(), isFalse);
    timers[0].fire();
    await until(() => current().status == DownloadStatus.completed);
    expect(attempts, 2);
  });

  test('cancel during backoff cancels the timer and never retries', () async {
    script = (_) => status(503);
    manager.addTask(task());
    await until(() => timers.length == 1);

    await manager.cancelTask('a');
    expect(timers[0].cancelled, isTrue);
    expect(current().status, DownloadStatus.canceled);
    expect(current().retryAt, isNull);
    expect(current().retryAttempt, 0);

    timers[0].callback(); // even a stray firing must be ignored
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(attempts, 1);
    expect(current().status, DownloadStatus.canceled);
  });

  test('remove during backoff cancels the timer and never retries', () async {
    script = (_) => status(503);
    manager.addTask(task());
    await until(() => timers.length == 1);

    await manager.removeTask('a');
    expect(timers[0].cancelled, isTrue);
    expect(manager.currentTasks, isEmpty);

    timers[0].callback();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(attempts, 1);
    expect(manager.currentTasks, isEmpty);
  });

  test('dispose cancels pending retry timers', () async {
    script = (_) => status(503);
    manager.addTask(task());
    await until(() => timers.length == 1);
    manager.dispose();
    expect(timers[0].cancelled, isTrue);
  });

  test('backing-off task does not hold a download slot', () async {
    script = (n) => n == 0
        ? status(503)
        : Future.value(http.StreamedResponse(Stream.value([1, 2, 3]), 200));
    manager.addTask(task('a'));
    await until(() => timers.length == 1);
    manager.addTask(task('b'));
    await until(() => current('b').status == DownloadStatus.completed);
    expect(current('a').isWaitingRetry, isTrue);
  });

  test('seeded task with a persisted future retryAt arms a timer', () async {
    final seeded = task().copyWith(
      retryAttempt: 2,
      retryAt: now.add(const Duration(seconds: 5)),
    );
    manager.seedTasks([DownloadTask.fromJson(seeded.toJson())]);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(attempts, 0);
    expect(timers, hasLength(1));
    expect(timers[0].delay, const Duration(seconds: 5));

    // Past deadline (e.g. app restarted mid-backoff) starts right away.
    script = (_) async => http.StreamedResponse(Stream.value([1]), 200);
    manager.seedTasks([
      task('c').copyWith(
        retryAttempt: 1,
        retryAt: now.subtract(const Duration(seconds: 1)),
      ),
    ]);
    await until(() => current('c').status == DownloadStatus.completed);
  });
}
