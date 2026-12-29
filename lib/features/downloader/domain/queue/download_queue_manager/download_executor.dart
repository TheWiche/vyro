part of '../download_queue_manager.dart';

extension _DownloadExecutor on DownloadQueueManager {
  /// Executes download stream with progress tracking, notification and error handling
  Future<void> _startDownload(DownloadTask task) async {
    final taskIndex = _tasks.indexWhere((t) => t.id == task.id);
    if (taskIndex == -1) return;

    _tasks[taskIndex] = task.copyWith(
      status: DownloadStatus.downloading,
      clearErrorMessage: true,
      clearRetryAt: true,
    );
    _notifyListeners();

    final execution = _ActiveTaskExecution();
    _runningTasks[task.id] = execution;

    IOSink? sink;
    File? tempFile;
    File? secondaryAudioTempFile;
    File? muxedTempFile;

    try {
      // Safe settings load (no-op if SettingsService not initialized in pure Dart unit tests)
      final settingsReady = await _ensureSettingsSafe();
      final wifiOnly = settingsReady
          ? SettingsService.instance.getWifiOnly()
          : false;
      final audioExtPref = settingsReady
          ? SettingsService.instance.getAudioFormat().name
          : 'mp3';
      final videoFormatPref = settingsReady
          ? SettingsService.instance.getDefaultVideoFormat()
          : VideoFormatPreference.auto;
      final includeAuthor = settingsReady
          ? SettingsService.instance.getIncludeAuthorInFilename()
          : false;
      final duplicatePolicy = settingsReady
          ? SettingsService.instance.getDuplicatePolicy()
          : DuplicateFilePolicy.rename;
      final scanMedia = settingsReady
          ? SettingsService.instance.getScanMediaLibrary()
          : true;

      // Enforce Wi-Fi only preference on Android
      if (wifiOnly && Platform.isAndroid) {
        final onWifi = await NativePlatformService.instance.isWifiConnected();
        if (!onWifi) {
          _runningTasks.remove(task.id);
          final idx = _tasks.indexWhere((t) => t.id == task.id);
          if (idx >= 0) {
            _tasks[idx] = _tasks[idx].copyWith(
              status: DownloadStatus.paused,
              speedBytesPerSec: 0.0,
              errorMessage: 'En pausa: esperando conexión Wi-Fi',
            );
            _notifyListeners();
          }
          _processQueue();
          return;
        }
      }

      // 1. Resolve Stream(s) — including lazy Spotify / Vyro-Search targets
      var resolvedUrl = task.url.trim();
      var resolvedTitle = task.title;
      var resolvedAuthor = task.author;
      var resolvedThumb = task.thumbnailUrl;

      // Length of the original song, when the link came from a shared list.
      final expectedSeconds = int.tryParse(
        Uri.tryParse(resolvedUrl)?.queryParameters['seconds'] ?? '',
      );

      Future<YoutubeSearchMatch?> searchWithRetry(
        String artist,
        String title,
      ) async {
        for (int attempt = 0; attempt < 2; attempt++) {
          final found = await _youtubeExtractor.searchTrackOnYoutube(
            artist,
            title,
            duration: expectedSeconds == null
                ? null
                : Duration(seconds: expectedSeconds),
          );
          if (found != null && found.url.isNotEmpty) return found;
          if (attempt == 0 && !execution.isCanceled && !execution.isPaused) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
          }
        }
        return null;
      }

      final uri = Uri.tryParse(resolvedUrl);
      if (uri != null &&
          uri.host.toLowerCase() == 'vyro.search' &&
          uri.path.contains('youtube')) {
        final qArtist = (uri.queryParameters['artist'] ?? '').trim();
        final qTitle = (uri.queryParameters['title'] ?? '').trim();
        final match = await searchWithRetry(
          qArtist.isNotEmpty ? qArtist : (resolvedAuthor ?? ''),
          qTitle.isNotEmpty ? qTitle : resolvedTitle,
        );
        if (execution.isCanceled || execution.isPaused) return;
        if (match == null) {
          throw Exception(
            'No se encontró "$resolvedTitle" en YouTube para descargar.',
          );
        }
        resolvedUrl = match.url;
        final idx = _tasks.indexWhere((t) => t.id == task.id);
        if (idx >= 0) {
          _tasks[idx] = _tasks[idx].copyWith(url: resolvedUrl);
          _notifyListeners();
        }
      } else if (SpotifyExtractor.isSpotifyUrl(resolvedUrl)) {
        final sp = await _spotifyExtractor.fetchTrackInfo(resolvedUrl);
        if (execution.isCanceled || execution.isPaused) return;
        final match = await searchWithRetry(sp.artist, sp.title);
        if (execution.isCanceled || execution.isPaused) return;
        if (match == null) {
          final label = sp.artist.isNotEmpty
              ? '${sp.artist} - ${sp.title}'
              : sp.title;
          throw Exception('No se encontró "$label" en YouTube para descargar.');
        }
        resolvedUrl = match.url;
        resolvedTitle = sp.artist.isNotEmpty
            ? '${sp.artist} - ${sp.title}'
            : sp.title;
        if (sp.artist.isNotEmpty) resolvedAuthor = sp.artist;
        resolvedThumb ??= sp.thumbnailUrl;
        final idx = _tasks.indexWhere((t) => t.id == task.id);
        if (idx >= 0) {
          _tasks[idx] = _tasks[idx].copyWith(
            url: resolvedUrl,
            title: resolvedTitle,
            author: resolvedAuthor,
            thumbnailUrl: resolvedThumb,
          );
          _notifyListeners();
        }
      }

      late Stream<List<int>> primaryStream;
      Stream<List<int>>? secondaryAudioStream;
      int totalBytes = task.totalBytes;
      int containerTotalBytes = task.totalBytes;
      String effectiveExtension = task.fileExtension.isNotEmpty
          ? task.fileExtension
          : (task.mediaType == MediaType.audio ? audioExtPref : 'mp4');
      bool requiresAudioExtraction = false;
      bool requiresVideoAudioMux = false;

      Future<void> bindYoutubeResolution({
        required bool forceMuxedFallback,
      }) async {
        final targetAudioExt = task.mediaType == MediaType.audio
            ? (task.fileExtension.isNotEmpty
                  ? task.fileExtension
                  : audioExtPref)
            : audioExtPref;
        final resolved = await _youtubeExtractor.resolveStream(
          url: resolvedUrl,
          mediaType: task.mediaType,
          quality: task.quality,
          audioExtension: targetAudioExt,
          preferredVideoFormat: videoFormatPref,
          videoItag: task.videoItag,
          audioItag: task.audioItag,
          audioLanguage: task.audioLanguage,
          forceMuxedFallback: forceMuxedFallback,
        );
        primaryStream = resolved.stream;
        secondaryAudioStream = resolved.secondaryAudioStream;
        totalBytes = resolved.totalBytes;
        containerTotalBytes = resolved.containerTotalBytes;
        requiresAudioExtraction = resolved.requiresAudioExtraction;
        requiresVideoAudioMux = resolved.isDualAdaptive;
        if (resolved.extension.isNotEmpty) {
          effectiveExtension = resolved.extension;
        }
      }

      if (YoutubeExtractor.isYoutubeUrl(resolvedUrl)) {
        await bindYoutubeResolution(forceMuxedFallback: false);
      } else {
        final genericResult = await _genericExtractor.resolveStream(
          url: resolvedUrl,
          mediaType: task.mediaType,
        );
        totalBytes = genericResult.totalBytes;
        containerTotalBytes = genericResult.totalBytes;
        if (genericResult.extension.isNotEmpty) {
          effectiveExtension = genericResult.extension;
        }

        final httpClient = _httpClientFactory();
        execution.httpClient = httpClient;
        final request = http.Request('GET', Uri.parse(genericResult.streamUrl));
        final response = await httpClient.send(request);
        if (response.statusCode >= 400) {
          // Never write an HTML/JSON error body into the media file.
          await response.stream.drain<void>().catchError((_) {});
          throw DownloadHttpException(
            response.statusCode,
            retryAfter: DownloadRetryPolicy.parseRetryAfter(
              response.headers['retry-after'],
              now: _clock(),
            ),
          );
        }
        primaryStream = response.stream;
      }

      // 2. Prepare target file paths (separate Audio/Video directories & temp in cache)
      final baseTitle = _buildFileBaseName(
        title: resolvedTitle,
        author: resolvedAuthor,
        includeAuthor: includeAuthor,
      );
      final sanitizedTitle = Formatters.sanitizeFileName(baseTitle);
      late String finalPath;

      Future<void> chooseFinalPath() async {
        finalPath = await _storageService.getTargetPath(
          '$sanitizedTitle.$effectiveExtension',
          mediaType: task.mediaType,
          duplicatePolicy: duplicatePolicy,
        );
      }

      Future<void> prepareTargetFiles() async {
        await chooseFinalPath();
        final tempPath = await _storageService.getTempDownloadPath(
          task.id,
          suffix: requiresVideoAudioMux ? 'video' : null,
        );
        execution.tempPath = tempPath;

        final localTemp = File(tempPath);
        tempFile = localTemp;
        await _safeDeleteFile(localTemp);

        if (requiresVideoAudioMux) {
          final audioTmpPath = await _storageService.getTempDownloadPath(
            task.id,
            suffix: 'audio',
          );
          execution.secondaryTempPath = audioTmpPath;
          final localAudioTemp = File(audioTmpPath);
          secondaryAudioTempFile = localAudioTemp;
          await _safeDeleteFile(localAudioTemp);
        }

        // Update total bytes and resolved path
        final currentIndex = _tasks.indexWhere((t) => t.id == task.id);
        if (currentIndex >= 0) {
          _tasks[currentIndex] = _tasks[currentIndex].copyWith(
            totalBytes: totalBytes,
            fileExtension: effectiveExtension,
            savedPath: finalPath,
          );
          _notifyListeners();
        }
      }

      await prepareTargetFiles();

      // 3. Pipe stream(s) into temp file(s) with unified progress & speed calculation
      int cumulativeDownloaded = 0;

      Future<int> pipeToFile(
        Stream<List<int>> source,
        File target, {
        required int virtualTotal,
        required int physicalDenominator,
        required int baseOffset,
      }) async {
        final fileSink = target.openWrite(mode: FileMode.writeOnly);
        sink = fileSink;
        execution.sink = fileSink;

        int downloadedBytes = 0;
        int lastBytes = 0;
        DateTime lastSpeedCheck = DateTime.now();
        DateTime lastNotificationUpdate = DateTime.now();
        bool firstChunkEmitted = false;
        double currentSpeed = 0.0;

        try {
          await for (final chunk in source.timeout(
            const Duration(seconds: 35),
          )) {
            if (execution.isCanceled || execution.isPaused) break;

            fileSink.add(chunk);
            downloadedBytes += chunk.length;

            final now = DateTime.now();
            final speedInterval = now.difference(lastSpeedCheck).inMilliseconds;
            if (speedInterval >= 1000) {
              final bytesDiff = downloadedBytes - lastBytes;
              final physicalSpeed = bytesDiff / (speedInterval / 1000);
              currentSpeed =
                  (physicalDenominator > 0 &&
                      virtualTotal != physicalDenominator &&
                      !requiresVideoAudioMux)
                  ? physicalSpeed * (virtualTotal / physicalDenominator)
                  : physicalSpeed;
              lastBytes = downloadedBytes;
              lastSpeedCheck = now;
            }

            final int reportedDownloaded;
            if (requiresVideoAudioMux) {
              reportedDownloaded = baseOffset + downloadedBytes;
            } else if (physicalDenominator > 0 && virtualTotal > 0) {
              final ratio = (downloadedBytes / physicalDenominator).clamp(
                0.0,
                1.0,
              );
              reportedDownloaded = (ratio * virtualTotal).round();
            } else {
              reportedDownloaded = downloadedBytes;
            }
            cumulativeDownloaded = reportedDownloaded;

            if (!firstChunkEmitted ||
                now.difference(lastNotificationUpdate).inMilliseconds >= 350) {
              firstChunkEmitted = true;
              lastNotificationUpdate = now;
              final idx = _tasks.indexWhere((t) => t.id == task.id);
              if (idx >= 0) {
                _tasks[idx] = _tasks[idx].copyWith(
                  downloadedBytes: reportedDownloaded,
                  speedBytesPerSec: currentSpeed,
                );
                _notifyListeners();

                final percent = _tasks[idx].progressPercent;
                final speedLabel = Formatters.formatSpeed(currentSpeed);
                final dlLabel = Formatters.formatBytes(reportedDownloaded);
                final totLabel = totalBytes > 0
                    ? Formatters.formatBytes(totalBytes)
                    : '...';

                _notificationService.showProgressNotification(
                  id: task.notificationId,
                  title: task.title,
                  progress: percent,
                  subText: '$percent% ($dlLabel / $totLabel) • $speedLabel',
                );
              }
            }
          }
        } finally {
          try {
            await fileSink.flush();
          } catch (_) {}
          try {
            await fileSink.close();
          } catch (_) {}
          if (identical(sink, fileSink)) sink = null;
          if (identical(execution.sink, fileSink)) execution.sink = null;
        }

        if (!execution.isCanceled &&
            !execution.isPaused &&
            downloadedBytes <= 0) {
          throw Exception('Stream finalizado sin recibir datos (0 bytes)');
        }
        return downloadedBytes;
      }

      if (requiresVideoAudioMux &&
          secondaryAudioStream != null &&
          secondaryAudioTempFile != null) {
        final downloadedVideoBytes = await pipeToFile(
          primaryStream,
          tempFile!,
          virtualTotal: totalBytes,
          physicalDenominator: containerTotalBytes,
          baseOffset: 0,
        );
        if (execution.isCanceled || execution.isPaused) return;

        await pipeToFile(
          secondaryAudioStream!,
          secondaryAudioTempFile!,
          virtualTotal: totalBytes,
          physicalDenominator: totalBytes,
          baseOffset: downloadedVideoBytes,
        );
        if (execution.isCanceled || execution.isPaused) return;
      } else {
        try {
          await pipeToFile(
            primaryStream,
            tempFile!,
            virtualTotal: totalBytes,
            physicalDenominator: containerTotalBytes,
            baseOffset: 0,
          );
        } catch (e) {
          if (execution.isCanceled || execution.isPaused) return;
          final canRetryAudioWithMuxed =
              YoutubeExtractor.isYoutubeUrl(resolvedUrl) &&
              task.mediaType == MediaType.audio &&
              !requiresAudioExtraction;
          if (!canRetryAudioWithMuxed) rethrow;

          await _safeDeleteFile(tempFile!);
          await bindYoutubeResolution(forceMuxedFallback: true);
          await prepareTargetFiles();
          await pipeToFile(
            primaryStream,
            tempFile!,
            virtualTotal: totalBytes,
            physicalDenominator: containerTotalBytes,
            baseOffset: 0,
          );
        }
        if (execution.isCanceled || execution.isPaused) return;
      }

      // 4. Finalize: cache-first mux/extraction, then move or save via MediaStore
      var mimeType = switch (effectiveExtension.toLowerCase()) {
        'mp3' => 'audio/mpeg',
        'm4a' => 'audio/mp4',
        'webm' =>
          task.mediaType == MediaType.audio ? 'audio/webm' : 'video/webm',
        'mp4' => 'video/mp4',
        _ => 'application/octet-stream',
      };

      late String resolvedSavedPath;
      late int actualFinalBytes;
      bool savedViaMediaStore = false;

      if (requiresVideoAudioMux &&
          secondaryAudioTempFile != null &&
          await tempFile!.exists() &&
          await secondaryAudioTempFile!.exists()) {
        if (Platform.isAndroid) {
          _notificationService.showProgressNotification(
            id: task.notificationId,
            title: task.title,
            progress: 99,
            subText: 'Combinando video y audio...',
          );
          final muxedPath = await _storageService.getTempDownloadPath(
            task.id,
            suffix: 'muxed.$effectiveExtension',
          );
          execution.muxedTempPath = muxedPath;
          final muxedOut = File(muxedPath);
          muxedTempFile = muxedOut;
          await _safeDeleteFile(muxedOut);

          final muxed = await AudioExtractorService.muxVideoAndAudio(
            videoPath: tempFile!.path,
            audioPath: secondaryAudioTempFile!.path,
            outputPath: muxedPath,
            containerFormat: effectiveExtension,
          );
          if (!muxed ||
              !await muxedOut.exists() ||
              await muxedOut.length() <= 0) {
            throw Exception(
              'No se pudo combinar video y audio en ${effectiveExtension.toUpperCase()}',
            );
          }

          final saved = await _saveFinalFile(
            muxedOut,
            finalPath: finalPath,
            mediaType: task.mediaType,
            mimeType: mimeType,
          );
          resolvedSavedPath = saved.savedPath;
          actualFinalBytes = saved.fileSize;
          savedViaMediaStore = saved.savedViaMediaStore;

          await _safeDeleteFile(tempFile!);
          await _safeDeleteFile(secondaryAudioTempFile!);
        } else {
          final saved = await _saveFinalFile(
            tempFile!,
            finalPath: finalPath,
            mediaType: task.mediaType,
            mimeType: mimeType,
          );
          resolvedSavedPath = saved.savedPath;
          actualFinalBytes = saved.fileSize;
          savedViaMediaStore = saved.savedViaMediaStore;
          await _safeDeleteFile(secondaryAudioTempFile!);
        }
      } else if (await tempFile!.exists()) {
        if (requiresAudioExtraction &&
            (Platform.isAndroid || Platform.isWindows)) {
          _notificationService.showProgressNotification(
            id: task.notificationId,
            title: task.title,
            progress: 99,
            subText: effectiveExtension.toLowerCase() == 'mp3'
                ? 'Convirtiendo a MP3...'
                : 'Extrayendo pista de audio...',
          );

          late File extractedOut;
          Future<bool> extract() async {
            final extractedPath = await _storageService.getTempDownloadPath(
              task.id,
              suffix: 'extracted.$effectiveExtension',
            );
            execution.muxedTempPath = extractedPath;
            extractedOut = File(extractedPath);
            muxedTempFile = extractedOut;
            await _safeDeleteFile(extractedOut);
            final ok = await AudioExtractorService.extractAudio(
              inputPath: tempFile!.path,
              outputPath: extractedPath,
            );
            return ok &&
                await extractedOut.exists() &&
                await extractedOut.length() > 0;
          }

          var extracted = await extract();
          if (!extracted && effectiveExtension.toLowerCase() == 'mp3') {
            // Never an AAC file named .mp3: keep the original audio as .m4a.
            effectiveExtension = 'm4a';
            mimeType = 'audio/mp4';
            await chooseFinalPath();
            final index = _tasks.indexWhere((t) => t.id == task.id);
            if (index >= 0) {
              _tasks[index] = _tasks[index].copyWith(
                fileExtension: effectiveExtension,
                savedPath: finalPath,
                specSummary: 'M4A (no se pudo convertir a MP3)',
              );
              _notifyListeners();
            }
            extracted = await extract();
          }
          final File sourceToSave = extracted ? extractedOut : tempFile!;

          if (task.mediaType == MediaType.audio) {
            await SongTagger.tag(
              sourceToSave,
              title: resolvedTitle,
              author: resolvedAuthor,
              thumbnailUrl: resolvedThumb,
              fetch: _coverFetcher,
            );
          }

          final saved = await _saveFinalFile(
            sourceToSave,
            finalPath: finalPath,
            mediaType: task.mediaType,
            mimeType: mimeType,
          );
          resolvedSavedPath = saved.savedPath;
          actualFinalBytes = saved.fileSize;
          savedViaMediaStore = saved.savedViaMediaStore;
          await _safeDeleteFile(tempFile!);
          await _safeDeleteFile(extractedOut);
        } else {
          if (task.mediaType == MediaType.audio) {
            await SongTagger.tag(
              tempFile!,
              title: resolvedTitle,
              author: resolvedAuthor,
              thumbnailUrl: resolvedThumb,
              fetch: _coverFetcher,
            );
          }
          final saved = await _saveFinalFile(
            tempFile!,
            finalPath: finalPath,
            mediaType: task.mediaType,
            mimeType: mimeType,
          );
          resolvedSavedPath = saved.savedPath;
          actualFinalBytes = saved.fileSize;
          savedViaMediaStore = saved.savedViaMediaStore;
        }
      } else {
        throw Exception('No se encontró el archivo descargado temporal');
      }

      // 5. Notify Android MediaScanner when saved directly via filesystem
      if (scanMedia && Platform.isAndroid && !savedViaMediaStore) {
        await NativePlatformService.instance.scanMediaFile(
          resolvedSavedPath,
          mimeType: mimeType,
        );
      }

      // 6. Mark as completed
      if (actualFinalBytes <= 0) {
        actualFinalBytes = cumulativeDownloaded;
      }

      final completedIndex = _tasks.indexWhere((t) => t.id == task.id);
      if (completedIndex >= 0) {
        _tasks[completedIndex] = _tasks[completedIndex].copyWith(
          status: DownloadStatus.completed,
          downloadedBytes: actualFinalBytes,
          totalBytes: actualFinalBytes,
          speedBytesPerSec: 0.0,
          completedAt: DateTime.now(),
          savedPath: resolvedSavedPath,
          retryAttempt: 0,
          clearRetryAt: true,
        );
        _notifyListeners();
      }

      _runningTasks.remove(task.id);
      _expiredUrlRefreshed.remove(task.id);

      await _notificationService.showCompletedNotification(
        id: task.notificationId,
        title: task.title,
        filePath: resolvedSavedPath,
      );

      _processQueue();
    } catch (e) {
      if (execution.isCanceled || execution.isPaused) return;

      try {
        await sink?.flush();
        await sink?.close();
      } catch (_) {}

      if (tempFile != null) {
        await _safeDeleteFile(tempFile!);
      }
      if (secondaryAudioTempFile != null) {
        await _safeDeleteFile(secondaryAudioTempFile!);
      }
      if (muxedTempFile != null) {
        await _safeDeleteFile(muxedTempFile!);
      }

      // A cancel/pause may have landed while temp files were being cleaned up.
      if (execution.isCanceled || execution.isPaused) return;

      final errIndex = _tasks.indexWhere((t) => t.id == task.id);
      // Never the raw exception: it can carry signed URLs.
      final errorText = e is DownloadHttpException
          ? 'El servidor respondió con un error (${e.statusCode}). '
                'Vuelve a intentarlo.'
          : friendlyError(e, fallback: 'Error de descarga. Vuelve a intentarlo.');

      // Automatic retry with backoff for transient failures. Partial temp
      // files were deleted above: the extractor streams always restart from
      // byte 0 (no ranged resume), so each attempt starts clean.
      if (errIndex >= 0 &&
          _tasks[errIndex].status == DownloadStatus.downloading) {
        final current = _tasks[errIndex];
        final decision = _retryPolicy.decide(
          e,
          retriesDone: current.retryAttempt,
          canRefreshUrlOnForbidden: YoutubeExtractor.isYoutubeUrl(current.url),
          expiredUrlRefreshUsed: _expiredUrlRefreshed.contains(task.id),
        );
        if (decision.retry) {
          _runningTasks.remove(task.id);
          _scheduleRetry(task.id, decision, errorText);
          final secs = decision.delay.inSeconds;
          unawaited(
            _notificationService.showProgressNotification(
              id: task.notificationId,
              title: task.title,
              progress: 0,
              subText:
                  'Reintentando en $secs s (${decision.retryNumber}/${_retryPolicy.maxRetries})',
            ),
          );
          _processQueue();
          return;
        }
      }

      if (errIndex >= 0) {
        _tasks[errIndex] = _tasks[errIndex].copyWith(
          status: DownloadStatus.failed,
          errorMessage: errorText,
          speedBytesPerSec: 0.0,
          clearRetryAt: true,
        );
        _notifyListeners();
      }

      _runningTasks.remove(task.id);
      _expiredUrlRefreshed.remove(task.id);

      await _notificationService.showErrorNotification(
        id: task.notificationId,
        title: task.title,
        error: errorText,
      );

      _processQueue();
    }
  }

  Future<bool> _ensureSettingsSafe() async {
    try {
      await SettingsService.instance.reload();
      return true;
    } catch (_) {
      return false;
    }
  }
}
