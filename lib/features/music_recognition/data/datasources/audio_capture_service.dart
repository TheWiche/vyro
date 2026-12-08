import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import '../../../../core/services/native_platform_service.dart';
import '../models/recognized_track.dart';

abstract class AudioCaptureService {
  Stream<double> get amplitudeStream;
  Stream<Map<String, dynamic>> get floatingCaptureStream;
  Future<void> startCapture({int sampleRate = 44100});
  Future<CapturedAudioClip> stopCapture();
  Future<CapturedAudioClip> readCapturedPcmFile(Map<String, dynamic> info);
  Future<void> cancelCapture();

  Future<bool> canDrawOverlays();
  Future<bool> requestOverlayPermission();
  Future<bool> isFloatingBubbleActive();
  Future<bool> startFloatingBubble({bool minimizeApp = true});
  Future<void> stopFloatingBubble();
  Future<void> updateFloatingBubbleResult({
    required String title,
    required String artist,
    String? youtubeUrl,
    String? error,
  });

  Future<void> dispose();
}

/// Captures 44.1 kHz mono 16-bit PCM via Android's native `AudioRecord`
/// (`UNPROCESSED` / `MIC`, never invoking MediaProjection/screen capture),
/// plus Pop-Up VYRO floating bubble lifecycle for recognizing audio playing
/// in other apps on the same device.
class NativeAndroidAudioCaptureService implements AudioCaptureService {
  final NativePlatformService _native;
  final StreamController<double> _amplitudeController =
      StreamController<double>.broadcast();
  final StreamController<Map<String, dynamic>> _floatingCaptureController =
      StreamController<Map<String, dynamic>>.broadcast();

  NativeAndroidAudioCaptureService({NativePlatformService? native})
      : _native = native ?? NativePlatformService.instance {
    if (Platform.isAndroid) {
      _native.setFloatingCaptureHandler((payload) {
        if (!_floatingCaptureController.isClosed) {
          _floatingCaptureController.add(payload);
        }
      });
    }
  }

  @override
  Stream<double> get amplitudeStream => _amplitudeController.stream;

  @override
  Stream<Map<String, dynamic>> get floatingCaptureStream =>
      _floatingCaptureController.stream;

  @override
  Future<void> startCapture({int sampleRate = 44100}) async {
    if (!Platform.isAndroid && !Platform.isWindows) {
      throw const RecognitionException(
        RecognitionErrorType.unsupportedPlatform,
        'El reconocimiento de audio solo está disponible en Android y Windows.',
      );
    }

    _native.setAudioAmplitudeHandler((level) {
      if (!_amplitudeController.isClosed) {
        _amplitudeController.add(level);
      }
    });

    try {
      final started = await _native.startAudioCapture(sampleRate: sampleRate);

      if (!started) {
        throw const RecognitionException(
          RecognitionErrorType.unknown,
          'No se pudo iniciar la captura de audio.',
        );
      }
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        throw const RecognitionException(
          RecognitionErrorType.permissionDenied,
          'No se concedió permiso para usar el micrófono.',
        );
      }
      throw RecognitionException(
        RecognitionErrorType.unknown,
        e.message ?? 'No se pudo iniciar la captura de audio.',
      );
    }
  }

  @override
  Future<CapturedAudioClip> stopCapture() async {
    _native.setAudioAmplitudeHandler(null);
    final info = await _native.stopAudioCapture();
    if (info == null) {
      throw const RecognitionException(
        RecognitionErrorType.tooShort,
        'No se pudo obtener el audio grabado.',
      );
    }
    return readCapturedPcmFile(info);
  }

  @override
  Future<CapturedAudioClip> readCapturedPcmFile(
    Map<String, dynamic> info,
  ) async {
    final path = info['path'] as String?;
    final sampleRate = (info['sampleRate'] as num?)?.toInt() ?? 44100;
    final channels = (info['channels'] as num?)?.toInt() ?? 1;
    final durationMs = (info['durationMs'] as num?)?.toInt() ?? 0;

    if (path == null || path.isEmpty) {
      throw const RecognitionException(
        RecognitionErrorType.tooShort,
        'El archivo temporal de audio no existe.',
      );
    }

    final tempFile = File(path);
    try {
      if (!await tempFile.exists()) {
        throw const RecognitionException(
          RecognitionErrorType.tooShort,
          'No se encontró el clip grabado.',
        );
      }

      final bytes = await tempFile.readAsBytes();
      final computedDurationMs = durationMs > 0
          ? durationMs
          : ((bytes.length / (sampleRate * channels * 2)) * 1000).round();

      final energy = CapturedAudioClip.analyzePcmEnergy(
        Uint8List.fromList(bytes),
      );

      return CapturedAudioClip(
        pcmBytes: Uint8List.fromList(bytes),
        sampleRate: sampleRate,
        channels: channels,
        duration: Duration(milliseconds: computedDurationMs),
        rmsLevel: energy.rms,
        peakLevel: energy.peak,
      );
    } finally {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  @override
  Future<void> cancelCapture() async {
    _native.setAudioAmplitudeHandler(null);
    await _native.cancelAudioCapture();
  }

  @override
  Future<bool> canDrawOverlays() => _native.canDrawOverlays();

  @override
  Future<bool> requestOverlayPermission() => _native.requestOverlayPermission();

  @override
  Future<bool> isFloatingBubbleActive() => _native.isFloatingBubbleActive();

  @override
  Future<bool> startFloatingBubble({bool minimizeApp = true}) =>
      _native.startFloatingBubble(minimizeApp: minimizeApp);

  @override
  Future<void> stopFloatingBubble() => _native.stopFloatingBubble();

  @override
  Future<void> updateFloatingBubbleResult({
    required String title,
    required String artist,
    String? youtubeUrl,
    String? error,
  }) =>
      _native.updateFloatingBubbleResult(
        title: title,
        artist: artist,
        youtubeUrl: youtubeUrl,
        error: error,
      );

  @override
  Future<void> dispose() async {
    _native.setAudioAmplitudeHandler(null);
    if (Platform.isAndroid) {
      _native.setFloatingCaptureHandler(null);
    }
    await _native.cancelAudioCapture();
    await _amplitudeController.close();
    await _floatingCaptureController.close();
  }
}
