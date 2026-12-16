import '../../../../core/utils/friendly_error.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/services/settings_service.dart';
import '../../data/datasources/audio_capture_service.dart';
import '../../data/datasources/shazam_recognition_service.dart';
import '../../data/models/recognized_track.dart';
import 'music_recognition_state.dart';

typedef MicPermissionRequester = Future<PermissionStatus> Function();

class MusicRecognitionCubit extends Cubit<MusicRecognitionState> {
  static const int _maxHistoryItems = 15;
  static const int _waveformBarCount = 24;

  final AudioCaptureService _audioCapture;
  final ShazamRecognitionService _recognitionService;
  final SettingsService _settings;
  final MicPermissionRequester _requestMicPermission;
  final double _recordingDurationSeconds;

  Timer? _recordingTimer;
  StreamSubscription<double>? _amplitudeSub;
  StreamSubscription<Map<String, dynamic>>? _floatingSub;
  bool _isFinalizingCapture = false;
  final List<double> _recentAmplitudes = [];

  MusicRecognitionCubit({
    AudioCaptureService? audioCapture,
    ShazamRecognitionService? recognitionService,
    SettingsService? settings,
    MicPermissionRequester? requestMicPermission,
    double recordingDurationSeconds = 4.5,
  })  : _audioCapture = audioCapture ?? NativeAndroidAudioCaptureService(),
        _recognitionService =
            recognitionService ?? ShazamRecognitionService(),
        _settings = settings ?? SettingsService.instance,
        _requestMicPermission = requestMicPermission ??
            PermissionService.instance.requestMicrophonePermission,
        _recordingDurationSeconds = recordingDurationSeconds,
        super(
          MusicRecognitionState(
            maxSeconds: recordingDurationSeconds,
            history: _loadHistory(settings ?? SettingsService.instance),
            monthlyUsageCount:
                (settings ?? SettingsService.instance).getRecognitionUsageCount(),
          ),
        ) {
    _settings.changesNotifier.addListener(_onSettingsChanged);
    _floatingSub =
        _audioCapture.floatingCaptureStream.listen(_handleFloatingCapture);
    unawaited(syncFloatingBubbleStatus());
  }

  static List<RecognizedTrack> _loadHistory(SettingsService settings) {
    final raw = settings.getRecognitionHistoryRaw();
    final list = <RecognizedTrack>[];
    for (final entry in raw) {
      try {
        final decoded = jsonDecode(entry);
        if (decoded is Map<String, dynamic>) {
          list.add(RecognizedTrack.fromJson(decoded));
        }
      } catch (_) {}
    }
    return list;
  }

  void _onSettingsChanged() {
    if (isClosed) return;
    emit(
      state.copyWith(
        monthlyUsageCount: _settings.getRecognitionUsageCount(),
        history: _loadHistory(_settings),
      ),
    );
  }

  Future<void> syncFloatingBubbleStatus() async {
    try {
      final active = await _audioCapture.isFloatingBubbleActive();
      if (!isClosed) {
        emit(state.copyWith(floatingBubbleActive: active));
      }
    } catch (_) {}
  }

  /// Toggles Pop-Up VYRO floating bubble (uses Mic FGS, zero screen projection).
  Future<void> toggleFloatingBubble() async {
    if (state.floatingBubbleActive) {
      await _audioCapture.stopFloatingBubble();
      if (!isClosed) {
        emit(
          state.copyWith(
            floatingBubbleActive: false,
            awaitingOverlayPermission: false,
            clearError: true,
          ),
        );
      }
      return;
    }

    if (!_settings.hasValidRecognitionConfig()) {
      emit(
        state.copyWith(
          status: RecognitionStatus.error,
          clearTrack: true,
          errorType: RecognitionErrorType.missingApiKey,
          errorMessage: _settings.getShazamProvider() ==
                  ShazamApiProvider.customProxy
              ? 'Configura la URL de tu servidor proxy en Ajustes para identificar canciones.'
              : 'Configura tu API Key gratuita de RapidAPI (ShazamAPI) para comenzar a identificar canciones.',
        ),
      );
      return;
    }

    final micPerm = await _requestMicPermission();
    if (micPerm.isPermanentlyDenied) {
      emit(
        state.copyWith(
          status: RecognitionStatus.error,
          clearTrack: true,
          errorType: RecognitionErrorType.permissionPermanentlyDenied,
          errorMessage:
              'El permiso de micrófono fue bloqueado. Actívalo en Ajustes del sistema.',
        ),
      );
      return;
    }
    if (!micPerm.isGranted) {
      emit(
        state.copyWith(
          status: RecognitionStatus.error,
          clearTrack: true,
          errorType: RecognitionErrorType.permissionDenied,
          errorMessage:
              'Necesitamos permiso de micrófono para la burbuja flotante.',
        ),
      );
      return;
    }

    final hasOverlay = await _audioCapture.canDrawOverlays();
    if (!hasOverlay) {
      if (state.status == RecognitionStatus.recording) {
        await cancelListening();
      }
      if (!isClosed) {
        emit(state.copyWith(awaitingOverlayPermission: true, clearError: true));
      }
      await _audioCapture.requestOverlayPermission();
      return;
    }

    if (state.status == RecognitionStatus.recording) {
      await cancelListening();
    }

    final started = await _audioCapture.startFloatingBubble(minimizeApp: true);
    if (!isClosed) {
      emit(
        state.copyWith(
          floatingBubbleActive: started,
          awaitingOverlayPermission: false,
          clearError: true,
        ),
      );
    }
  }

  /// Automatically starts the floating bubble when returning from Android Overlay settings.
  Future<void> completePendingBubbleActivation() async {
    await syncFloatingBubbleStatus();
    if (isClosed || !state.awaitingOverlayPermission) return;

    final hasOverlay = await _audioCapture.canDrawOverlays();
    if (!hasOverlay) {
      emit(state.copyWith(awaitingOverlayPermission: false));
      return;
    }

    final started = await _audioCapture.startFloatingBubble(minimizeApp: true);
    if (!isClosed) {
      emit(
        state.copyWith(
          floatingBubbleActive: started,
          awaitingOverlayPermission: false,
          clearError: true,
        ),
      );
    }
  }

  Future<void> _handleFloatingCapture(Map<String, dynamic> info) async {
    if (isClosed || _isFinalizingCapture) return;
    _isFinalizingCapture = true;
    try {
      if (!_settings.hasValidRecognitionConfig()) {
        await _audioCapture.updateFloatingBubbleResult(
          title: '',
          artist: '',
          error: 'Configura tu proxy o API Key en VYRO',
        );
        return;
      }

      if (!isClosed) {
        emit(
          state.copyWith(
            status: RecognitionStatus.analyzing,
            analyzingLabel: 'Identificando desde burbuja...',
            clearError: true,
          ),
        );
      }

      final clip = await _audioCapture.readCapturedPcmFile(info);
      final track = await _recognitionService.recognizeAudio(
        clip,
        onStageChanged: (label) {
          if (!isClosed && state.status == RecognitionStatus.analyzing) {
            emit(state.copyWith(analyzingLabel: label));
          }
        },
      );

      await _appendHistory(track);
      unawaited(
        NotificationService.instance.showRecognitionResultNotification(
          title: track.title,
          artist: track.artist,
        ),
      );
      await _audioCapture.updateFloatingBubbleResult(
        title: track.title,
        artist: track.artist,
        youtubeUrl: track.youtubeUrl,
      );

      if (!isClosed) {
        emit(
          state.copyWith(
            status: RecognitionStatus.success,
            recognizedTrack: track,
            monthlyUsageCount: _settings.getRecognitionUsageCount(),
            clearError: true,
          ),
        );
      }
    } on RecognitionException catch (e) {
      await _audioCapture.updateFloatingBubbleResult(
        title: '',
        artist: '',
        error: e.message,
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            status: RecognitionStatus.error,
            clearTrack: true,
            errorType: e.type,
            errorMessage: e.message,
            monthlyUsageCount: _settings.getRecognitionUsageCount(),
          ),
        );
      }
    } catch (e) {
      await _audioCapture.updateFloatingBubbleResult(
        title: '',
        artist: '',
        error: 'No se pudo identificar el audio',
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            status: RecognitionStatus.error,
            clearTrack: true,
            errorType: RecognitionErrorType.unknown,
            errorMessage: friendlyError(e, fallback: 'No se pudo reconocer la canción.'),
          ),
        );
      }
    } finally {
      _isFinalizingCapture = false;
    }
  }

  /// Starts a single microphone recognition session; ignores duplicate calls while busy.
  Future<void> startListening() async {
    if (state.isBusy || _isFinalizingCapture) return;

    final targetMaxSeconds = _recordingDurationSeconds;

    if (!_settings.hasValidRecognitionConfig()) {
      emit(
        state.copyWith(
          status: RecognitionStatus.error,
          clearTrack: true,
          errorType: RecognitionErrorType.missingApiKey,
          errorMessage: _settings.getShazamProvider() ==
                  ShazamApiProvider.customProxy
              ? 'Configura la URL de tu servidor proxy en Ajustes para identificar canciones.'
              : 'Configura tu API Key gratuita de RapidAPI (ShazamAPI) para comenzar a identificar canciones.',
        ),
      );
      return;
    }

    final permStatus = await _requestMicPermission();
    if (permStatus.isPermanentlyDenied) {
      emit(
        state.copyWith(
          status: RecognitionStatus.error,
          clearTrack: true,
          errorType: RecognitionErrorType.permissionPermanentlyDenied,
          errorMessage:
              'El permiso de micrófono fue bloqueado. Actívalo en los Ajustes del sistema para escuchar música.',
        ),
      );
      return;
    }

    if (!permStatus.isGranted) {
      emit(
        state.copyWith(
          status: RecognitionStatus.error,
          clearTrack: true,
          errorType: RecognitionErrorType.permissionDenied,
          errorMessage:
              'Necesitamos permiso de micrófono para escuchar la canción.',
        ),
      );
      return;
    }

    try {
      _recentAmplitudes.clear();
      await _amplitudeSub?.cancel();
      _amplitudeSub = _audioCapture.amplitudeStream.listen((amp) {
        if (isClosed || state.status != RecognitionStatus.recording) return;
        _recentAmplitudes.add(amp);
        if (_recentAmplitudes.length > 20) {
          _recentAmplitudes.removeAt(0);
        }
        final nextWave = List<double>.from(state.waveformSamples)..add(amp);
        if (nextWave.length > _waveformBarCount) {
          nextWave.removeAt(0);
        }
        emit(
          state.copyWith(
            currentAmplitude: amp,
            waveformSamples: nextWave,
          ),
        );
      });

      await _audioCapture.startCapture();

      emit(
        state.copyWith(
          status: RecognitionStatus.recording,
          elapsedSeconds: 0.0,
          maxSeconds: targetMaxSeconds,
          currentAmplitude: 0.0,
          waveformSamples: List<double>.filled(_waveformBarCount, 0.05),
          clearTrack: true,
          clearError: true,
        ),
      );

      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(
        const Duration(milliseconds: 100),
        (timer) {
          if (isClosed || state.status != RecognitionStatus.recording) {
            timer.cancel();
            return;
          }
          final nextElapsed = state.elapsedSeconds + 0.1;
          final hasClearSustainedSignal = targetMaxSeconds > 3.2 &&
              nextElapsed >= 3.0 &&
              _recentAmplitudes.length >= 12 &&
              (_recentAmplitudes.reduce((a, b) => a + b) /
                      _recentAmplitudes.length) >=
                  0.14;

          if (nextElapsed >= targetMaxSeconds || hasClearSustainedSignal) {
            timer.cancel();
            emit(
              state.copyWith(
                elapsedSeconds: nextElapsed.clamp(0.0, targetMaxSeconds),
              ),
            );
            unawaited(stopAndAnalyze());
          } else {
            emit(state.copyWith(elapsedSeconds: nextElapsed));
          }
        },
      );
    } on RecognitionException catch (e) {
      await _cleanupRecorder();
      emit(
        state.copyWith(
          status: RecognitionStatus.error,
          errorType: e.type,
          errorMessage: e.message,
        ),
      );
    } catch (e) {
      await _cleanupRecorder();
      emit(
        state.copyWith(
          status: RecognitionStatus.error,
          errorType: RecognitionErrorType.unknown,
          errorMessage: 'No se pudo iniciar el micrófono.',
        ),
      );
    }
  }

  /// Stops active recording and sends the captured audio to Shazam + YouTube.
  Future<void> stopAndAnalyze() async {
    if (_isFinalizingCapture || state.status != RecognitionStatus.recording) {
      return;
    }
    _isFinalizingCapture = true;
    _recordingTimer?.cancel();
    _recordingTimer = null;

    emit(
      state.copyWith(
        status: RecognitionStatus.analyzing,
        analyzingLabel: 'Identificando canción...',
        currentAmplitude: 0.0,
      ),
    );

    try {
      final clip = await _audioCapture.stopCapture();
      await _amplitudeSub?.cancel();
      _amplitudeSub = null;

      final track = await _recognitionService.recognizeAudio(
        clip,
        onStageChanged: (label) {
          if (!isClosed && state.status == RecognitionStatus.analyzing) {
            emit(state.copyWith(analyzingLabel: label));
          }
        },
      );

      await _appendHistory(track);
      if (!isClosed) {
        emit(
          state.copyWith(
            status: RecognitionStatus.success,
            recognizedTrack: track,
            monthlyUsageCount: _settings.getRecognitionUsageCount(),
            clearError: true,
          ),
        );
      }
    } on RecognitionException catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: RecognitionStatus.error,
            clearTrack: true,
            errorType: e.type,
            errorMessage: e.message,
            monthlyUsageCount: _settings.getRecognitionUsageCount(),
          ),
        );
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: RecognitionStatus.error,
            clearTrack: true,
            errorType: RecognitionErrorType.unknown,
            errorMessage: friendlyError(e, fallback: 'No se pudo reconocer la canción.'),
          ),
        );
      }
    } finally {
      _isFinalizingCapture = false;
    }
  }

  /// Cancels active listening and cleans up temporary audio immediately.
  Future<void> cancelListening() async {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    await _cleanupRecorder();
    if (!isClosed) {
      emit(
        state.copyWith(
          status: RecognitionStatus.idle,
          elapsedSeconds: 0.0,
          currentAmplitude: 0.0,
          waveformSamples: const [],
          clearTrack: true,
          clearError: true,
        ),
      );
    }
  }

  void reset() {
    if (state.isBusy) return;
    emit(
      state.copyWith(
        status: RecognitionStatus.idle,
        elapsedSeconds: 0.0,
        currentAmplitude: 0.0,
        waveformSamples: const [],
        clearTrack: true,
        clearError: true,
      ),
    );
  }

  Future<void> clearHistory() async {
    await _settings.setRecognitionHistoryRaw(const []);
    if (!isClosed) {
      emit(state.copyWith(history: const []));
    }
  }

  Future<void> _appendHistory(RecognizedTrack track) async {
    final current = List<RecognizedTrack>.from(state.history);
    current.removeWhere(
      (t) =>
          t.title.toLowerCase() == track.title.toLowerCase() &&
          t.artist.toLowerCase() == track.artist.toLowerCase(),
    );
    current.insert(0, track);
    if (current.length > _maxHistoryItems) {
      current.removeRange(_maxHistoryItems, current.length);
    }
    final encoded = current.map((e) => jsonEncode(e.toJson())).toList();
    await _settings.setRecognitionHistoryRaw(encoded);
    if (!isClosed) {
      emit(state.copyWith(history: current));
    }
  }

  Future<void> _cleanupRecorder() async {
    await _amplitudeSub?.cancel();
    _amplitudeSub = null;
    try {
      await _audioCapture.cancelCapture();
    } catch (_) {}
  }

  @override
  Future<void> close() async {
    _settings.changesNotifier.removeListener(_onSettingsChanged);
    _recordingTimer?.cancel();
    await _floatingSub?.cancel();
    await _cleanupRecorder();
    await _audioCapture.dispose();
    return super.close();
  }
}
