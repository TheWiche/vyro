part of '../download_queue_manager.dart';

class _ActiveTaskExecution {
  StreamSubscription? subscription;
  IOSink? sink;
  http.Client? httpClient;
  String? tempPath;
  String? secondaryTempPath;
  String? muxedTempPath;
  bool isCanceled = false;
  bool isPaused = false;
}
