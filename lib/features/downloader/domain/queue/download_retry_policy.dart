import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show
        FatalFailureException,
        RequestLimitExceededException,
        VideoUnavailableException,
        VideoUnplayableException;

/// HTTP failure raised by the download pipeline for a non-success response.
/// Carries the parsed `Retry-After` header so the retry policy can honor it.
class DownloadHttpException implements Exception {
  final int statusCode;
  final Duration? retryAfter;
  final String message;

  DownloadHttpException(this.statusCode, {this.retryAfter, String? message})
    : message = message ?? 'El servidor respondió con error HTTP $statusCode';

  @override
  String toString() => 'Exception: $message';
}

/// Coarse classification of a download failure.
enum DownloadErrorKind {
  /// Network hiccup / server error worth retrying (socket, timeout, 5xx, 408).
  transient,

  /// The server asked us to slow down (429 / explicit rate limiting).
  rateLimited,

  /// HTTP 403: the (signed) stream URL may simply have expired.
  expiredUrl,

  /// Not worth retrying (404/410, unavailable, age-restricted, bad format...).
  permanent,

  /// The device ran out of space; retrying cannot help.
  noSpace,
}

/// Outcome of [DownloadRetryPolicy.decide].
class RetryDecision {
  final bool retry;
  final DownloadErrorKind kind;

  /// Delay before the next attempt. [Duration.zero] when [retry] is false.
  final Duration delay;

  /// 1-based number of the retry being scheduled (0 when not retrying).
  final int retryNumber;

  /// True when this retry is the single "re-resolve the URL after a 403".
  final bool usesExpiredUrlRefresh;

  const RetryDecision({
    required this.retry,
    required this.kind,
    this.delay = Duration.zero,
    this.retryNumber = 0,
    this.usesExpiredUrlRefresh = false,
  });
}

/// Pure retry classification + exponential backoff computation.
/// No I/O, no timers: the queue manager owns scheduling (and its clock).
class DownloadRetryPolicy {
  /// Backoff for retry #1, #2, #3.
  final List<Duration> backoff;
  final Duration maxJitter;
  final Duration maxRetryAfter;
  final Random _random;

  DownloadRetryPolicy({
    this.backoff = const [
      Duration(seconds: 2),
      Duration(seconds: 8),
      Duration(seconds: 20),
    ],
    this.maxJitter = const Duration(milliseconds: 500),
    this.maxRetryAfter = const Duration(seconds: 60),
    Random? random,
  }) : _random = random ?? _defaultRandom;

  static final Random _defaultRandom = Random();

  int get maxRetries => backoff.length;

  /// Delay for the [retryNumber]-th retry (1-based), honoring [retryAfter]
  /// (capped to [maxRetryAfter]) when it is longer than the scheduled backoff.
  Duration delayFor(int retryNumber, {Duration? retryAfter}) {
    final idx = (retryNumber - 1).clamp(0, backoff.length - 1);
    final base = backoff[idx];
    if (retryAfter != null && retryAfter > Duration.zero) {
      final capped = retryAfter > maxRetryAfter ? maxRetryAfter : retryAfter;
      return capped > base ? capped : base;
    }
    final jitterMs = maxJitter.inMilliseconds;
    final jitter = jitterMs > 0 ? _random.nextInt(jitterMs + 1) : 0;
    return base + Duration(milliseconds: jitter);
  }

  /// Decides whether a failed attempt should be retried.
  ///
  /// [retriesDone] is how many retries were already scheduled for the task.
  /// A 403 is only retried once, and only when [canRefreshUrlOnForbidden]
  /// (the stream URL is re-resolved on every attempt, so a fresh URL is used)
  /// and [expiredUrlRefreshUsed] is false.
  RetryDecision decide(
    Object error, {
    required int retriesDone,
    bool canRefreshUrlOnForbidden = false,
    bool expiredUrlRefreshUsed = false,
  }) {
    final kind = classify(error);
    final retryNumber = retriesDone + 1;
    final withinBudget = retriesDone >= 0 && retryNumber <= maxRetries;

    switch (kind) {
      case DownloadErrorKind.permanent:
      case DownloadErrorKind.noSpace:
        return RetryDecision(retry: false, kind: kind);
      case DownloadErrorKind.expiredUrl:
        if (!withinBudget ||
            !canRefreshUrlOnForbidden ||
            expiredUrlRefreshUsed) {
          return RetryDecision(retry: false, kind: kind);
        }
        return RetryDecision(
          retry: true,
          kind: kind,
          delay: delayFor(retryNumber),
          retryNumber: retryNumber,
          usesExpiredUrlRefresh: true,
        );
      case DownloadErrorKind.transient:
      case DownloadErrorKind.rateLimited:
        if (!withinBudget) return RetryDecision(retry: false, kind: kind);
        return RetryDecision(
          retry: true,
          kind: kind,
          delay: delayFor(retryNumber, retryAfter: retryAfterOf(error)),
          retryNumber: retryNumber,
        );
    }
  }

  /// `Retry-After` carried by [error], if any.
  static Duration? retryAfterOf(Object error) =>
      error is DownloadHttpException ? error.retryAfter : null;

  /// Parses a `Retry-After` header (delta-seconds or HTTP-date).
  static Duration? parseRetryAfter(String? header, {DateTime? now}) {
    final raw = header?.trim();
    if (raw == null || raw.isEmpty) return null;
    final seconds = int.tryParse(raw);
    if (seconds != null) {
      return seconds <= 0 ? Duration.zero : Duration(seconds: seconds);
    }
    try {
      final date = HttpDate.parse(raw);
      final diff = date.difference((now ?? DateTime.now()).toUtc());
      return diff.isNegative ? Duration.zero : diff;
    } catch (_) {
      return null;
    }
  }

  /// Classifies [error] (typed exceptions first, then message heuristics for
  /// the Spanish `Exception(...)` messages produced by the extractors).
  static DownloadErrorKind classify(Object error) {
    if (error is DownloadHttpException) {
      return classifyStatusCode(error.statusCode);
    }
    if (error is FatalFailureException) {
      return classifyStatusCode(error.statusCode);
    }
    if (error is RequestLimitExceededException) {
      return DownloadErrorKind.rateLimited;
    }
    if (error is VideoUnavailableException ||
        error is VideoUnplayableException) {
      return DownloadErrorKind.permanent;
    }
    if (error is FileSystemException) {
      return _isOutOfSpace(error)
          ? DownloadErrorKind.noSpace
          : DownloadErrorKind.permanent;
    }
    if (error is SocketException ||
        error is TimeoutException ||
        error is HandshakeException ||
        error is TlsException ||
        error is HttpException ||
        error is http.ClientException) {
      return DownloadErrorKind.transient;
    }
    return _classifyMessage(error.toString());
  }

  /// Table for HTTP status codes.
  static DownloadErrorKind classifyStatusCode(int code) {
    if (code == 429) return DownloadErrorKind.rateLimited;
    if (code == 403) return DownloadErrorKind.expiredUrl;
    if (code == 408 || code == 425 || code >= 500) {
      return DownloadErrorKind.transient;
    }
    return DownloadErrorKind.permanent;
  }

  static bool _isOutOfSpace(FileSystemException e) {
    final code = e.osError?.errorCode;
    // ENOSPC (28) on POSIX/Android, ERROR_DISK_FULL (112) /
    // ERROR_HANDLE_DISK_FULL (39) on Windows, EDQUOT (122).
    if (code == 28 || code == 112 || code == 39 || code == 122) return true;
    final text = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    return _noSpaceMarkers.any(text.contains);
  }

  static const _noSpaceMarkers = [
    'no space left',
    'not enough space',
    'disk full',
    'espacio insuficiente',
    'sin espacio',
    'no hay espacio',
  ];

  static const _permanentMarkers = [
    'restricciones de edad',
    'no está disponible',
    'no esta disponible',
    'es privado',
    'no se encontró',
    'no se encontro',
    'url inválida',
    'url invalida',
    'formato no',
    'invalid format',
    'unsupported format',
    'no se pudo combinar',
    'está vacío',
    'bloqueó',
    'expiró',
    'age-restricted',
    'age restricted',
    'video unavailable',
    'sign in to confirm',
  ];

  static const _transientMarkers = [
    'error de red',
    'timeout',
    'timed out',
    'tiempo de espera',
    'connection reset',
    'connection closed',
    'connection refused',
    'connection aborted',
    'connection terminated',
    'broken pipe',
    'failed host lookup',
    'network is unreachable',
    'socketexception',
    'clientexception',
    'handshakeexception',
    'stream finalizado sin recibir datos',
    'stream interrupted',
    'ha limitado las solicitudes',
    'too many requests',
  ];

  static final RegExp _statusInText = RegExp(
    r'(?:status(?:\s*code)?|response|http\s*(?:error|status|code)?)[\s:(]{1,4}([45]\d\d)\b',
    caseSensitive: false,
  );

  static DownloadErrorKind _classifyMessage(String raw) {
    final text = raw.toLowerCase();
    if (_noSpaceMarkers.any(text.contains)) return DownloadErrorKind.noSpace;
    if (_permanentMarkers.any(text.contains)) {
      return DownloadErrorKind.permanent;
    }
    final match = _statusInText.firstMatch(text);
    if (match != null) {
      final code = int.tryParse(match.group(1)!);
      if (code != null) return classifyStatusCode(code);
    }
    if (_transientMarkers.any(text.contains)) {
      return DownloadErrorKind.transient;
    }
    return DownloadErrorKind.permanent;
  }
}
