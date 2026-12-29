import 'dart:io';
import 'package:flutter/services.dart';

class AudioExtractorService {
  static const MethodChannel _channel =
      MethodChannel('com.vyro.app/audio_extractor');

  static String? _cachedFfmpegExecutable;

  static Future<String?> _resolveFfmpegExecutable() async {
    if (_cachedFfmpegExecutable != null) return _cachedFfmpegExecutable;

    // Prefer bundled ffmpeg.exe next to VYRO.exe when packaged on Windows.
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final bundled =
          File('$exeDir${Platform.pathSeparator}ffmpeg.exe');
      if (await bundled.exists()) {
        _cachedFfmpegExecutable = bundled.path;
        return _cachedFfmpegExecutable;
      }
    } catch (_) {}

    // Fallback to global ffmpeg on PATH (e.g., winget Gyan.FFmpeg).
    try {
      final probe = await Process.run(
        Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg',
        const ['-version'],
      );
      if (probe.exitCode == 0) {
        _cachedFfmpegExecutable = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
        return _cachedFfmpegExecutable;
      }
    } catch (_) {}

    return null;
  }

  /// Writes the audio track of [inputPath] to [outputPath]: converted to MP3
  /// when it ends in `.mp3` (LAME on Android, ffmpeg on Windows), otherwise
  /// copied into a clean, seekable container.
  /// Returns `true` if extraction succeeded, `false` otherwise.
  static Future<bool> extractAudio({
    required String inputPath,
    required String outputPath,
  }) async {
    if (Platform.isWindows) {
      final ffmpeg = await _resolveFfmpegExecutable();
      if (ffmpeg != null) {
        try {
          final dotIdx = outputPath.lastIndexOf('.');
          final ext = dotIdx >= 0
              ? outputPath.substring(dotIdx).toLowerCase()
              : '';
          final args = <String>['-y', '-i', inputPath, '-vn'];
          if (ext == '.mp3') {
            args.addAll(['-c:a', 'libmp3lame', '-q:a', '2']);
          } else if (ext == '.wav') {
            args.addAll(['-c:a', 'pcm_s16le']);
          } else {
            args.addAll(['-c:a', 'copy']);
          }
          args.add(outputPath);
          final res = await Process.run(ffmpeg, args);
          if (res.exitCode == 0 && await File(outputPath).exists()) {
            return true;
          }
        } catch (_) {}
      }
    }

    if (!Platform.isAndroid) {
      // Renaming cannot turn AAC into MP3 or WAV.
      final lower = outputPath.toLowerCase();
      if (lower.endsWith('.mp3') || lower.endsWith('.wav')) return false;
      final inputFile = File(inputPath);
      if (await inputFile.exists()) {
        await inputFile.rename(outputPath);
        return true;
      }
      return false;
    }

    try {
      final result = await _channel.invokeMethod<bool>('extractAudio', {
        'inputPath': inputPath,
        'outputPath': outputPath,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Combines separate adaptive [videoPath] and [audioPath] streams natively
  /// (`MediaMuxer` on Android, bundled/system `ffmpeg.exe -c copy` on Windows).
  static Future<bool> muxVideoAndAudio({
    required String videoPath,
    required String audioPath,
    required String outputPath,
    String containerFormat = 'mp4',
  }) async {
    if (Platform.isWindows) {
      final ffmpeg = await _resolveFfmpegExecutable();
      if (ffmpeg == null) return false;
      try {
        final args = <String>[
          '-y',
          '-i',
          videoPath,
          '-i',
          audioPath,
          '-c',
          'copy',
          if (containerFormat.toLowerCase() != 'webm') ...[
            '-movflags',
            '+faststart',
          ],
          outputPath,
        ];
        final res = await Process.run(ffmpeg, args);
        return res.exitCode == 0 &&
            await File(outputPath).exists() &&
            await File(outputPath).length() > 0;
      } catch (_) {
        return false;
      }
    }

    if (!Platform.isAndroid) {
      return false;
    }

    try {
      final result = await _channel.invokeMethod<bool>('muxVideoAndAudio', {
        'videoPath': videoPath,
        'audioPath': audioPath,
        'outputPath': outputPath,
        'containerFormat': containerFormat,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
