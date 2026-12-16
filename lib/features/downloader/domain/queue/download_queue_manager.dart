import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:vyro/core/constants/app_constants.dart';
import 'package:vyro/core/services/audio_extractor_service.dart';
import 'package:vyro/core/services/background_service.dart';
import 'package:vyro/core/services/native_platform_service.dart';
import 'package:vyro/core/services/notification_service.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/services/storage_service.dart';
import 'package:vyro/core/utils/formatters.dart';
import 'package:vyro/features/downloader/data/datasources/generic_extractor.dart';
import 'package:vyro/features/downloader/data/datasources/spotify_extractor.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/data/models/download_task.dart';
import 'package:vyro/features/downloader/domain/queue/download_retry_policy.dart';
import '../../../../core/services/song_tagger.dart';
import '../../../../core/utils/friendly_error.dart';

part 'download_queue_manager/active_task_execution.dart';
part 'download_queue_manager/download_executor.dart';
part 'download_queue_manager/file_helpers.dart';

class DownloadQueueManager {
  static DownloadQueueManager? _instance;
  static DownloadQueueManager get instance =>
      _instance ??= DownloadQueueManager._();

  /// Dedicated instance constructor for isolated background execution (`TaskHandler`).
  factory DownloadQueueManager.isolated({
    YoutubeExtractor? youtubeExtractor,
    SpotifyExtractor? spotifyExtractor,
    GenericExtractor? genericExtractor,
    StorageService? storageService,
    NotificationService? notificationService,
    BackgroundService? backgroundService,
    bool manageForegroundService = false,
    DownloadRetryPolicy? retryPolicy,
    DateTime Function()? clock,
    Timer Function(Duration, void Function())? timerFactory,
    http.Client Function()? httpClientFactory,
    CoverFetcher? coverFetcher,
  }) {
    return DownloadQueueManager._(
      youtubeExtractor: youtubeExtractor,
      spotifyExtractor: spotifyExtractor,
      genericExtractor: genericExtractor,
      storageService: storageService,
      notificationService: notificationService,
      backgroundService: backgroundService,
      manageForegroundService: manageForegroundService,
      retryPolicy: retryPolicy,
      clock: clock,
      timerFactory: timerFactory,
      httpClientFactory: httpClientFactory,
      coverFetcher: coverFetcher,
    );
  }

  final YoutubeExtractor _youtubeExtractor;
  final SpotifyExtractor _spotifyExtractor;
  final GenericExtractor _genericExtractor;
  final StorageService _storageService;
  final NotificationService _notificationService;
  final BackgroundService _backgroundService;
  final bool manageForegroundService;
  final DownloadRetryPolicy _retryPolicy;
  final DateTime Function() _clock;
  final Timer Function(Duration, void Function()) _timerFactory;
  final http.Client Function() _httpClientFactory;
  final CoverFetcher _coverFetcher;

  /// Pending automatic-retry timers keyed by task id (one per waiting task).
  final Map<String, Timer> _retryTimers = {};

  /// Tasks whose single "403 -> re-resolve URL" retry was already used.
  final Set<String> _expiredUrlRefreshed = {};

  int _maxConcurrentDownloads = AppConstants.defaultMaxConcurrentDownloads;
  final List<DownloadTask> _tasks = [];
  final Map<String, _ActiveTaskExecution> _runningTasks = {};

  final StreamController<List<DownloadTask>> _tasksController =
      StreamController<List<DownloadTask>>.broadcast();

  DownloadQueueManager._({
    YoutubeExtractor? youtubeExtractor,
    SpotifyExtractor? spotifyExtractor,
    GenericExtractor? genericExtractor,
    StorageService? storageService,
    NotificationService? notificationService,
    BackgroundService? backgroundService,
    this.manageForegroundService = true,
    DownloadRetryPolicy? retryPolicy,
    DateTime Function()? clock,
    Timer Function(Duration, void Function())? timerFactory,
    http.Client Function()? httpClientFactory,
    CoverFetcher? coverFetcher,
  }) : _retryPolicy = retryPolicy ?? DownloadRetryPolicy(),
       _clock = clock ?? DateTime.now,
       _timerFactory = timerFactory ?? Timer.new,
       _httpClientFactory = httpClientFactory ?? http.Client.new,
       _coverFetcher = coverFetcher ?? SongTagger.fetchCover,
       _youtubeExtractor = youtubeExtractor ?? YoutubeExtractor(),
       _spotifyExtractor = spotifyExtractor ?? SpotifyExtractor(),
       _genericExtractor = genericExtractor ?? GenericExtractor(),
       _storageService = storageService ?? StorageService.instance,
       _notificationService =
           notificationService ?? NotificationService.instance,
       _backgroundService = backgroundService ?? BackgroundService.instance;

  Stream<List<DownloadTask>> get tasksStream => _tasksController.stream;
  List<DownloadTask> get currentTasks => List.unmodifiable(_tasks);
  int get maxConcurrentDownloads => _maxConcurrentDownloads;

  void setMaxConcurrency(int limit) {
    final clamped = limit.clamp(1, 4);
    if (clamped != _maxConcurrentDownloads) {
      _maxConcurrentDownloads = clamped;
      _processQueue();
    }
  }

  /// Seed tasks from persistence before starting queue processing.
  void seedTasks(List<DownloadTask> initialTasks) {
    for (final task in initialTasks) {
      final idx = _tasks.indexWhere((t) => t.id == task.id);
      if (idx >= 0) {
        _tasks[idx] = task;
      } else {
        _tasks.add(task);
      }
    }
    _notifyListeners();
    _processQueue();
  }

  /// Add a new task to queue (never downgrades an already active/completed task).
  void addTask(DownloadTask task) => addTasks([task]);

  /// Atomically adds a batch of tasks to the queue without overwriting
  /// currently active or completed items, then triggers a single queue cycle.
  void addTasks(List<DownloadTask> incoming) {
    if (incoming.isEmpty) return;
    bool changed = false;
    for (final task in incoming) {
      final existingIndex = _tasks.indexWhere((t) => t.id == task.id);
      if (existingIndex >= 0) {
        final existing = _tasks[existingIndex];
        if (!existing.isActive && existing.status != DownloadStatus.completed) {
          _tasks[existingIndex] = task;
          changed = true;
        }
      } else {
        _tasks.add(task);
        changed = true;
      }
    }
    if (!changed) return;
    _notifyListeners();
    _processQueue();
  }

  /// Pause an active or queued download
  Future<void> pauseTask(String taskId) async {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) return;

    final task = _tasks[index];
    if (task.status == DownloadStatus.queued) {
      _cancelRetryTimer(taskId);
      _tasks[index] = task.copyWith(
        status: DownloadStatus.paused,
        retryAttempt: 0,
        clearRetryAt: true,
      );
      _notifyListeners();
      _processQueue();
      return;
    }

    if (task.status == DownloadStatus.downloading) {
      final execution = _runningTasks[taskId];
      if (execution != null) {
        execution.isPaused = true;
        await execution.subscription?.cancel();
        await execution.sink?.flush();
        await execution.sink?.close();
        execution.httpClient?.close();
        _runningTasks.remove(taskId);
      }

      await _notificationService.cancelNotification(task.notificationId);
      _tasks[index] = task.copyWith(
        status: DownloadStatus.paused,
        speedBytesPerSec: 0,
      );
      _notifyListeners();
      _processQueue();
    }
  }

  /// Resume a paused task
  void resumeTask(String taskId) {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) return;

    final task = _tasks[index];
    if (task.status == DownloadStatus.paused) {
      _tasks[index] = task.copyWith(
        status: DownloadStatus.queued,
        clearErrorMessage: true,
        retryAttempt: 0,
        clearRetryAt: true,
      );
      _notifyListeners();
      _processQueue();
    }
  }

  /// Cancel a task and cleanup temporary files
  Future<void> cancelTask(String taskId) async {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) return;

    final task = _tasks[index];
    _cancelRetryTimer(taskId);
    _expiredUrlRefreshed.remove(taskId);
    final execution = _runningTasks[taskId];
    if (execution != null) {
      execution.isCanceled = true;
      await execution.subscription?.cancel();
      await execution.sink?.flush();
      await execution.sink?.close();
      execution.httpClient?.close();
      if (execution.tempPath != null) {
        await _safeDeleteFile(File(execution.tempPath!));
      }
      if (execution.secondaryTempPath != null) {
        await _safeDeleteFile(File(execution.secondaryTempPath!));
      }
      if (execution.muxedTempPath != null) {
        await _safeDeleteFile(File(execution.muxedTempPath!));
      }
      _runningTasks.remove(taskId);
    }

    await _notificationService.cancelNotification(task.notificationId);

    if (task.savedPath != null) {
      await _safeDeleteFile(File('${task.savedPath}.tmp'));
    }

    _tasks[index] = task.copyWith(
      status: DownloadStatus.canceled,
      speedBytesPerSec: 0,
      retryAttempt: 0,
      clearRetryAt: true,
    );
    _notifyListeners();
    _processQueue();
  }

  /// Retry a failed or canceled task
  void retryTask(String taskId) {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) return;

    final task = _tasks[index];
    _cancelRetryTimer(taskId);
    _expiredUrlRefreshed.remove(taskId);
    _tasks[index] = task.copyWith(
      status: DownloadStatus.queued,
      downloadedBytes: 0,
      speedBytesPerSec: 0,
      clearErrorMessage: true,
      retryAttempt: 0,
      clearRetryAt: true,
    );
    _notifyListeners();
    _processQueue();
  }

  /// Remove task from list, with option to delete the downloaded file from disk
  Future<void> removeTask(
    String taskId, {
    bool deletePhysicalFile = false,
  }) async {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) return;

    final task = _tasks[index];
    _cancelRetryTimer(taskId);
    _expiredUrlRefreshed.remove(taskId);
    if (task.isActive) {
      await cancelTask(taskId);
    }

    if (deletePhysicalFile && task.savedPath != null) {
      await _storageService.deleteFile(task.savedPath!);
      await _safeDeleteFile(File('${task.savedPath}.tmp'));
    }

    _tasks.removeWhere((t) => t.id == taskId);
    _cancelRetryTimer(taskId);
    _notifyListeners();
    _processQueue();
  }

  /// Clear all completed or canceled tasks from the list
  void clearCompleted() {
    _tasks.removeWhere(
      (t) => t.isTerminal && t.status != DownloadStatus.failed,
    );
    _notifyListeners();
  }

  /// Main queue processor with concurrency throttling
  void _processQueue() {
    final now = _clock();
    final activeCount = _tasks
        .where((t) => t.status == DownloadStatus.downloading)
        .length;

    // Tasks still waiting out a retry backoff are queued but not eligible yet;
    // make sure each one has a timer that will wake the queue.
    var waitingRetry = 0;
    for (final t in _tasks) {
      final at = t.retryAt;
      if (t.status == DownloadStatus.queued &&
          at != null &&
          at.isAfter(now)) {
        waitingRetry++;
        if (!_retryTimers.containsKey(t.id)) {
          _armRetryTimer(t.id, at.difference(now));
        }
      }
    }

    if (activeCount >= _maxConcurrentDownloads) return;

    final slotsAvailable = _maxConcurrentDownloads - activeCount;
    final queuedTasks = _tasks
        .where(
          (t) =>
              t.status == DownloadStatus.queued &&
              (t.retryAt == null || !t.retryAt!.isAfter(now)),
        )
        .take(slotsAvailable)
        .toList();

    if (queuedTasks.isEmpty && activeCount == 0) {
      if (manageForegroundService && waitingRetry == 0) {
        _backgroundService.stopService();
      }
      return;
    }

    if (manageForegroundService &&
        (activeCount > 0 || queuedTasks.isNotEmpty)) {
      final queuedCount = _tasks
          .where((t) => t.status == DownloadStatus.queued && !t.isWaitingRetry)
          .length;
      _backgroundService.startService(
        statusText:
            'Descargas activas: $activeCount | En espera: $queuedCount'
            '${waitingRetry > 0 ? ' | Reintentando: $waitingRetry' : ''}',
      );
    }

    for (final task in queuedTasks) {
      _startDownload(task);
    }
  }

  void _armRetryTimer(String taskId, Duration delay) {
    _retryTimers[taskId]?.cancel();
    _retryTimers[taskId] = _timerFactory(delay, () => _onRetryTimer(taskId));
  }

  void _cancelRetryTimer(String taskId) {
    _retryTimers.remove(taskId)?.cancel();
  }

  void _onRetryTimer(String taskId) {
    _retryTimers.remove(taskId);
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    final task = _tasks[idx];
    if (task.status != DownloadStatus.queued || task.retryAt == null) return;
    _tasks[idx] = task.copyWith(clearRetryAt: true);
    _notifyListeners();
    _processQueue();
  }

  /// Moves a just-failed task back to `queued` with a backoff deadline.
  void _scheduleRetry(String taskId, RetryDecision decision, String message) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    final task = _tasks[idx];
    if (decision.usesExpiredUrlRefresh) _expiredUrlRefreshed.add(taskId);
    _tasks[idx] = task.copyWith(
      status: DownloadStatus.queued,
      retryAttempt: decision.retryNumber,
      retryAt: _clock().add(decision.delay),
      errorMessage: message,
      downloadedBytes: 0,
      speedBytesPerSec: 0,
    );
    _armRetryTimer(taskId, decision.delay);
    _notifyListeners();
  }

  void _notifyListeners() {
    if (!_tasksController.isClosed) {
      _tasksController.add(List.unmodifiable(_tasks));
    }
  }

  void dispose() {
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    for (final exec in _runningTasks.values) {
      exec.subscription?.cancel();
      exec.sink?.close();
      exec.httpClient?.close();
    }
    _runningTasks.clear();
    _tasksController.close();
    _youtubeExtractor.close();
    _genericExtractor.close();
  }
}
