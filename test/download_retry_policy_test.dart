import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/models/download_task.dart';
import 'package:vyro/features/downloader/domain/queue/download_retry_policy.dart';
import 'package:vyro/shared/widgets/vyro_download_card.dart';

DownloadTask _task({
  DownloadStatus status = DownloadStatus.queued,
  int retryAttempt = 0,
  DateTime? retryAt,
  String? errorMessage,
}) => DownloadTask(
  id: 't',
  notificationId: 1,
  url: 'https://example.com/a.mp4',
  title: 'Cancion de prueba',
  mediaType: MediaType.audio,
  fileExtension: 'mp3',
  createdAt: DateTime(2026, 1, 1),
  status: status,
  retryAttempt: retryAttempt,
  retryAt: retryAt,
  errorMessage: errorMessage,
);

void main() {
  final policy = DownloadRetryPolicy(maxJitter: Duration.zero);

  group('classification table', () {
    final cases = <String, (Object, DownloadErrorKind)>{
      'socket': (const SocketException('x'), DownloadErrorKind.transient),
      'timeout': (TimeoutException('x'), DownloadErrorKind.transient),
      'http exception': (
        const HttpException('Connection reset by peer'),
        DownloadErrorKind.transient,
      ),
      'client exception': (
        http.ClientException('Connection closed while receiving data'),
        DownloadErrorKind.transient,
      ),
      '500': (DownloadHttpException(500), DownloadErrorKind.transient),
      '502': (DownloadHttpException(502), DownloadErrorKind.transient),
      '503': (DownloadHttpException(503), DownloadErrorKind.transient),
      '504': (DownloadHttpException(504), DownloadErrorKind.transient),
      '408': (DownloadHttpException(408), DownloadErrorKind.transient),
      '429': (DownloadHttpException(429), DownloadErrorKind.rateLimited),
      '403': (DownloadHttpException(403), DownloadErrorKind.expiredUrl),
      '404': (DownloadHttpException(404), DownloadErrorKind.permanent),
      '410': (DownloadHttpException(410), DownloadErrorKind.permanent),
      '400': (DownloadHttpException(400), DownloadErrorKind.permanent),
      'net msg': (
        Exception('Error de red: Comprueba tus datos móviles o Wi-Fi'),
        DownloadErrorKind.transient,
      ),
      'zero bytes': (
        Exception('Stream finalizado sin recibir datos (0 bytes)'),
        DownloadErrorKind.transient,
      ),
      'status in text': (
        Exception('Request failed. Status code: 503'),
        DownloadErrorKind.transient,
      ),
      '404 in text': (Exception('HTTP error 404'), DownloadErrorKind.permanent),
      'age restricted': (
        Exception(
          'El video tiene restricciones de edad o está bloqueado por YouTube',
        ),
        DownloadErrorKind.permanent,
      ),
      'unavailable': (
        Exception('El video no está disponible o es privado.'),
        DownloadErrorKind.permanent,
      ),
      'not found': (
        Exception('No se encontró "X" en YouTube para descargar.'),
        DownloadErrorKind.permanent,
      ),
      'invalid format': (
        Exception('No se pudo combinar video y audio en MP4'),
        DownloadErrorKind.permanent,
      ),
      'unknown': (Exception('algo raro'), DownloadErrorKind.permanent),
      'enospc': (
        const FileSystemException('write failed', 'f', OSError('x', 28)),
        DownloadErrorKind.noSpace,
      ),
      'windows disk full': (
        const FileSystemException('write failed', 'f', OSError('x', 112)),
        DownloadErrorKind.noSpace,
      ),
      'no space text': (
        const FileSystemException('No space left on device'),
        DownloadErrorKind.noSpace,
      ),
      'other fs error': (
        const FileSystemException('Permission denied'),
        DownloadErrorKind.permanent,
      ),
    };
    cases.forEach((name, c) {
      test(name, () => expect(DownloadRetryPolicy.classify(c.$1), c.$2));
    });
  });

  group('delays', () {
    test('backoff is 2s, 8s, 20s without jitter', () {
      expect(policy.delayFor(1), const Duration(seconds: 2));
      expect(policy.delayFor(2), const Duration(seconds: 8));
      expect(policy.delayFor(3), const Duration(seconds: 20));
    });

    test('jitter stays within bounds', () {
      final jittery = DownloadRetryPolicy(random: Random(7));
      for (var i = 0; i < 50; i++) {
        final d = jittery.delayFor(2);
        expect(d, greaterThanOrEqualTo(const Duration(seconds: 8)));
        expect(d, lessThanOrEqualTo(const Duration(milliseconds: 8500)));
      }
    });

    test('Retry-After longer than backoff wins, shorter does not', () {
      expect(
        policy.delayFor(1, retryAfter: const Duration(seconds: 30)),
        const Duration(seconds: 30),
      );
      expect(
        policy.delayFor(3, retryAfter: const Duration(seconds: 5)),
        const Duration(seconds: 20),
      );
    });

    test('Retry-After is capped at 60s', () {
      expect(
        policy.delayFor(1, retryAfter: const Duration(minutes: 10)),
        const Duration(seconds: 60),
      );
    });

    test('parseRetryAfter handles seconds, dates and junk', () {
      expect(
        DownloadRetryPolicy.parseRetryAfter('15'),
        const Duration(seconds: 15),
      );
      expect(DownloadRetryPolicy.parseRetryAfter(null), isNull);
      expect(DownloadRetryPolicy.parseRetryAfter('soon'), isNull);
      final now = DateTime.utc(2026, 1, 1, 12);
      expect(
        DownloadRetryPolicy.parseRetryAfter(
          'Thu, 01 Jan 2026 12:00:30 GMT',
          now: now,
        ),
        const Duration(seconds: 30),
      );
      expect(
        DownloadRetryPolicy.parseRetryAfter(
          'Thu, 01 Jan 2026 11:00:00 GMT',
          now: now,
        ),
        Duration.zero,
      );
    });
  });

  group('decide', () {
    test('transient errors retry up to 3 times then stop', () {
      for (var done = 0; done < 3; done++) {
        final d = policy.decide(const SocketException('x'), retriesDone: done);
        expect(d.retry, isTrue);
        expect(d.retryNumber, done + 1);
      }
      expect(
        policy.decide(const SocketException('x'), retriesDone: 3).retry,
        isFalse,
      );
    });

    test('permanent errors never retry', () {
      for (final e in <Object>[
        DownloadHttpException(404),
        DownloadHttpException(410),
        Exception('El video no está disponible o es privado.'),
        const FileSystemException('x', 'f', OSError('x', 28)),
      ]) {
        expect(policy.decide(e, retriesDone: 0).retry, isFalse, reason: '$e');
      }
    });

    test('403 retries once only when the URL can be re-resolved', () {
      final e = DownloadHttpException(403);
      expect(policy.decide(e, retriesDone: 0).retry, isFalse);
      final first = policy.decide(
        e,
        retriesDone: 0,
        canRefreshUrlOnForbidden: true,
      );
      expect(first.retry, isTrue);
      expect(first.usesExpiredUrlRefresh, isTrue);
      expect(
        policy
            .decide(
              e,
              retriesDone: 1,
              canRefreshUrlOnForbidden: true,
              expiredUrlRefreshUsed: true,
            )
            .retry,
        isFalse,
      );
    });

    test('429 honors Retry-After from the error', () {
      final d = policy.decide(
        DownloadHttpException(429, retryAfter: const Duration(seconds: 45)),
        retriesDone: 0,
      );
      expect(d.retry, isTrue);
      expect(d.delay, const Duration(seconds: 45));
    });
  });

  group('DownloadTask serialization', () {
    test('legacy JSON without retry fields loads with defaults', () {
      final legacy = _task().toJson()
        ..remove('retryAttempt')
        ..remove('retryAt');
      final task = DownloadTask.fromJson(legacy);
      expect(task.retryAttempt, 0);
      expect(task.retryAt, isNull);
      expect(task.isWaitingRetry, isFalse);
    });

    test('retry fields round-trip', () {
      final at = DateTime(2026, 3, 4, 5, 6, 7);
      final task = DownloadTask.fromJson(
        _task(retryAttempt: 2, retryAt: at).toJson(),
      );
      expect(task.retryAttempt, 2);
      expect(task.retryAt, at);
      expect(task.isWaitingRetry, isTrue);
    });

    test('copyWith clearRetryAt clears the deadline', () {
      final task = _task(retryAt: DateTime(2026)).copyWith(clearRetryAt: true);
      expect(task.retryAt, isNull);
    });

    test('card constant matches the policy budget', () {
      expect(DownloadTask.maxAutoRetries, DownloadRetryPolicy().maxRetries);
    });
  });

  group('VyroDownloadCard retry state', () {
    testWidgets('shows countdown label and Cancelar, no Reintentar', (
      tester,
    ) async {
      var canceled = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.dark,
          home: Scaffold(
            body: VyroDownloadCard(
              task: _task(
                retryAttempt: 2,
                retryAt: DateTime.now().add(const Duration(seconds: 8)),
                errorMessage: 'Error de red',
              ),
              onCancel: () => canceled = true,
            ),
          ),
        ),
      );

      expect(
        find.textContaining(
          RegExp(r'Reintentando en [78] s \(2/3\)'),
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('Reintentar'), findsNothing);
      await tester.tap(find.byTooltip('Cancelar'));
      expect(canceled, isTrue);

      // Dispose the ticker cleanly.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('final failure keeps last error and Reintentar', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.dark,
          home: Scaffold(
            body: VyroDownloadCard(
              task: _task(
                status: DownloadStatus.failed,
                retryAttempt: 3,
                errorMessage: 'Error de red: sin conexión',
              ),
              onRetry: () {},
            ),
          ),
        ),
      );
      expect(find.text('Error de red: sin conexión'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    });
  });
}
