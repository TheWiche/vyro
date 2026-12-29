import 'dart:io';
import 'package:flutter/services.dart';
import '../../features/downloader/data/models/download_task.dart';

class InstalledMediaPlayer {
  final String packageName;
  final String appName;
  final Uint8List? iconBytes;

  const InstalledMediaPlayer({
    required this.packageName,
    required this.appName,
    this.iconBytes,
  });
}

/// NativePlatformService — unified bridge to Android-specific capabilities
/// (directory picker, installed media players, MediaScanner, Wi-Fi detection, share modal).
class NativePlatformService {
  NativePlatformService._();
  static final NativePlatformService instance = NativePlatformService._();

  static const MethodChannel _channel = MethodChannel('com.vyro.app/native');

  void Function(String sharedText)? _onNewShareCallback;
  void Function(String url)? _onNewOpenMainUrlCallback;
  void Function(String action)? _onQuickActionCallback;
  void Function(double amplitude)? _onAudioAmplitudeCallback;
  void Function(Map<String, dynamic> payload)? _onFloatingCaptureCallback;
  Future<bool> Function()? _onCloseRequestedCallback;
  bool _handlerRegistered = false;

  /// True on Android TV / Google TV / Fire TV (UiModeManager or leanback feature).
  Future<bool> isTelevision() async {
    if (!Platform.isAndroid) return false;
    try {
      return (await _channel.invokeMethod<bool>('isTelevision')) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Holds the screen on (Android only) so a TV does not enter standby or the
  /// screensaver while music is playing. Safe no-op elsewhere.
  Future<void> setKeepScreenOn(bool keepOn) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setKeepScreenOn', {'keepOn': keepOn});
    } on PlatformException {
      // Best effort.
    } on MissingPluginException {
      // Best effort.
    }
  }

  void _ensureMethodCallHandler() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNewShareIntent') {
        final text = call.arguments as String?;
        if (text != null && text.trim().isNotEmpty) {
          _onNewShareCallback?.call(text.trim());
        }
      } else if (call.method == 'onOpenMainUrl') {
        final url = call.arguments as String?;
        if (url != null && url.trim().isNotEmpty) {
          _onNewOpenMainUrlCallback?.call(url.trim());
        }
      } else if (call.method == 'onQuickAction') {
        final action = call.arguments as String?;
        if (action != null && action.trim().isNotEmpty) {
          _onQuickActionCallback?.call(action.trim());
        }
      } else if (call.method == 'onAudioAmplitude') {
        final raw = call.arguments;
        if (raw is num) {
          _onAudioAmplitudeCallback?.call(raw.toDouble().clamp(0.0, 1.0));
        }
      } else if (call.method == 'onCloseRequested') {
        // Windows: the user hit X / Alt+F4. Native waits for this answer; any
        // failure here means "close", so a bug can never trap the window.
        final handler = _onCloseRequestedCallback;
        if (handler == null) return true;
        try {
          return await handler();
        } catch (_) {
          return true;
        }
      } else if (call.method == 'onFloatingCaptureReady') {
        final raw = call.arguments;
        if (raw is Map) {
          _onFloatingCaptureCallback?.call(Map<String, dynamic>.from(raw));
        }
      }
    });
  }

  /// Windows only. While [enabled], closing the window asks [handler] first;
  /// it resolves to true to let the window close. Safe no-op elsewhere.
  Future<void> setCloseGuard({
    required bool enabled,
    Future<bool> Function()? handler,
  }) async {
    if (!Platform.isWindows) return;
    _onCloseRequestedCallback = handler;
    _ensureMethodCallHandler();
    try {
      await _channel.invokeMethod<bool>('setCloseGuard', {'enabled': enabled});
    } on PlatformException {
      // Best effort: without the guard the window simply closes.
    } on MissingPluginException {
      // Best effort.
    }
  }

  /// Listen for audio clips captured while the floating Pop-Up VYRO bubble was tapped.
  void setFloatingCaptureHandler(
    void Function(Map<String, dynamic> payload)? callback,
  ) {
    _onFloatingCaptureCallback = callback;
    if (callback != null) {
      _ensureMethodCallHandler();
    }
  }

  /// Listen for quick actions triggered from Android Home Widget or app shortcuts.
  void setQuickActionHandler(void Function(String action) callback) {
    _onQuickActionCallback = callback;
    _ensureMethodCallHandler();
  }

  /// Listen for real-time microphone amplitude levels (`0.0..1.0`) while recording.
  void setAudioAmplitudeHandler(void Function(double amplitude)? callback) {
    _onAudioAmplitudeCallback = callback;
    if (callback != null) {
      _ensureMethodCallHandler();
    }
  }

  /// Listen for subsequent share intents delivered to ShareModalActivity via onNewIntent.
  void setNewShareHandler(void Function(String sharedText) callback) {
    _onNewShareCallback = callback;
    _ensureMethodCallHandler();
  }

  /// Listen for URLs forwarded from ShareModalActivity to MainActivity.
  void setOpenMainUrlHandler(void Function(String url) callback) {
    _onNewOpenMainUrlCallback = callback;
    _ensureMethodCallHandler();
  }

  /// Opens native directory picker (SAF on Android, IFileOpenDialog on Windows).
  Future<String?> pickDirectory() async {
    if (!Platform.isAndroid && !Platform.isWindows) return null;
    try {
      return await _channel.invokeMethod<String>('pickDirectory');
    } catch (_) {
      return null;
    }
  }

  /// Queries installed Android apps capable of playing audio or video files.
  Future<List<InstalledMediaPlayer>> getInstalledMediaPlayers(
    MediaType mediaType,
  ) async {
    if (!Platform.isAndroid) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'getInstalledMediaPlayers',
        {'mediaType': mediaType == MediaType.audio ? 'audio' : 'video'},
      );
      if (raw == null) return const [];

      final list = <InstalledMediaPlayer>[];
      for (final item in raw) {
        if (item is Map) {
          final pkg = item['packageName'] as String? ?? '';
          final name = item['appName'] as String? ?? '';
          final rawBytes = item['iconBytes'];
          final Uint8List? icon = (rawBytes is Uint8List && rawBytes.isNotEmpty)
              ? rawBytes
              : null;
          if (pkg.isNotEmpty && name.isNotEmpty) {
            list.add(
              InstalledMediaPlayer(
                packageName: pkg,
                appName: name,
                iconBytes: icon,
              ),
            );
          }
        }
      }
      return list;
    } catch (_) {
      return const [];
    }
  }

  /// Opens a media file using a specific Android package or Windows Shell.
  Future<bool> openMediaFile(
    String path, {
    required String mimeType,
    String? packageName,
  }) async {
    if (!Platform.isAndroid && !Platform.isWindows) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openMediaFile', {
        'path': path,
        'mimeType': mimeType,
        'packageName': packageName,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Notifies Android's MediaScanner so new audio/video files appear immediately.
  Future<bool> scanMediaFile(String path, {String? mimeType}) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('scanMediaFile', {
        'path': path,
        'mimeType': mimeType,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Returns true if the device currently has an active network connection.
  Future<bool> isWifiConnected() async {
    if (!Platform.isAndroid && !Platform.isWindows) return true;
    try {
      final result = await _channel.invokeMethod<bool>('isWifiConnected');
      return result ?? true;
    } catch (_) {
      return true;
    }
  }

  /// True while any app (VYRO included) is playing music.
  Future<bool> isMusicActive() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isMusicActive') ?? false;
    } catch (_) {
      return false;
    }
  }

  static int? _cachedAndroidSdkInt;

  /// Returns Android `Build.VERSION.SDK_INT` (cached once per isolate; 34 on non-Android).
  Future<int> getAndroidSdkInt() async {
    if (_cachedAndroidSdkInt != null) return _cachedAndroidSdkInt!;
    if (!Platform.isAndroid) {
      _cachedAndroidSdkInt = 34;
      return 34;
    }
    try {
      final sdk = await _channel.invokeMethod<int>('getAndroidSdkInt');
      _cachedAndroidSdkInt = sdk ?? 29;
      return _cachedAndroidSdkInt!;
    } catch (_) {
      _cachedAndroidSdkInt = 29;
      return 29;
    }
  }

  /// Reads versionName+versionCode from Android PackageInfo or Windows Runner.
  Future<String> getAppVersion() async {
    if (!Platform.isAndroid && !Platform.isWindows) return '3.12.1+49';
    try {
      final version = await _channel.invokeMethod<String>('getAppVersion');
      return (version != null && version.isNotEmpty) ? version : '3.12.1+49';
    } catch (_) {
      return '3.12.1+49';
    }
  }

  /// Returns device ABIs (e.g. `['arm64-v8a']` on Android or `['windows-x64']` on Windows).
  Future<List<String>> getSupportedAbis() async {
    if (!Platform.isAndroid && !Platform.isWindows) return const [];
    try {
      final abis = await _channel.invokeListMethod<String>('getSupportedAbis');
      return abis ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Returns OS temp/cache directory exposed for OTA downloads.
  Future<String?> getCacheDirectory() async {
    if (!Platform.isAndroid && !Platform.isWindows) return null;
    try {
      return await _channel.invokeMethod<String>('getCacheDir');
    } catch (_) {
      return null;
    }
  }

  /// Whether Android allows this app to launch APK package installs (API 26+).
  Future<bool> canRequestPackageInstalls() async {
    if (!Platform.isAndroid) return false;
    try {
      final allowed = await _channel.invokeMethod<bool>(
        'canRequestPackageInstalls',
      );
      return allowed ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android's "Install unknown apps" settings screen for VYRO.
  Future<bool> openInstallUnknownAppsSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openInstallUnknownAppsSettings',
      );
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Launches the Android system package installer for a downloaded APK.
  ///
  /// Returns `'launched'`, `'permission_required'`, `'file_not_found'`, or `'launch_failed'`.
  Future<String> installApk(String apkPath) async {
    if (!Platform.isAndroid) return 'unsupported';
    try {
      final status = await _channel.invokeMethod<String>('installApk', {
        'path': apkPath,
      });
      return status ?? 'launch_failed';
    } catch (_) {
      return 'launch_failed';
    }
  }

  /// Launches a downloaded Windows `.exe` installer via ShellExecute.
  Future<bool> launchWindowsInstaller(String exePath) async {
    if (!Platform.isWindows) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('launchWindowsInstaller', {
        'path': exePath,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the specified folder in the native file explorer.
  Future<bool> openFolder(String path) async {
    if (!Platform.isAndroid && !Platform.isWindows) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openFolder', {
        'path': path,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Retrieves the initial shared text received by ShareModalActivity.
  Future<String?> getSharePayload() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('getSharePayload');
    } catch (_) {
      return null;
    }
  }

  /// Closes ShareModalActivity and returns cleanly to the source app.
  Future<void> closeShareModal() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('closeShareModal');
    } catch (_) {}
  }

  /// Opens MainActivity, optionally passing a URL to pre-fill.
  Future<void> openMainApp({String? url}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openMainApp', {'url': url});
    } catch (_) {}
  }

  /// Retrieves any pending URL passed when launching MainActivity from ShareModalActivity.
  Future<String?> getMainOpenUrl() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('getMainOpenUrl');
    } catch (_) {
      return null;
    }
  }

  /// Retrieves any pending quick action passed when launching from Widget or Shortcut.
  Future<String?> getPendingQuickAction() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('getPendingQuickAction');
    } catch (_) {
      return null;
    }
  }

  /// Copies a cache file via Android MediaStore when direct Scoped Storage file writes fail.
  Future<String?> saveToMediaStore({
    required String sourcePath,
    required String fileName,
    required String mediaType,
    String? relativeSubdir,
    required String mimeType,
  }) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('saveToMediaStore', {
        'sourcePath': sourcePath,
        'fileName': fileName,
        'mediaType': mediaType,
        'relativeSubdir': relativeSubdir,
        'mimeType': mimeType,
      });
    } catch (_) {
      return null;
    }
  }

  /// Starts native 44.1 kHz mono 16-bit PCM capture (Android or Windows).
  Future<bool> startAudioCapture({int sampleRate = 44100}) async {
    if (!Platform.isAndroid && !Platform.isWindows) return false;
    _ensureMethodCallHandler();
    final ok = await _channel.invokeMethod<bool>('startAudioCapture', {
      'sampleRate': sampleRate,
    });
    return ok ?? false;
  }

  /// Checks whether "Display over other apps" permission is granted.
  Future<bool> canDrawOverlays() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('canDrawOverlays') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android Settings for "Display over other apps" for VYRO.
  Future<bool> requestOverlayPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestOverlayPermission') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isFloatingBubbleActive() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isFloatingBubbleActive') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Launches the Shazam-style floating VYRO bubble (uses mic FGS, zero screen projection).
  Future<bool> startFloatingBubble({bool minimizeApp = true}) async {
    if (!Platform.isAndroid) return false;
    _ensureMethodCallHandler();
    return await _channel.invokeMethod<bool>('startFloatingBubble', {
          'minimizeApp': minimizeApp,
        }) ??
        false;
  }

  Future<void> stopFloatingBubble() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('stopFloatingBubble');
    } catch (_) {}
  }

  Future<void> updateFloatingBubbleResult({
    required String title,
    required String artist,
    String? youtubeUrl,
    String? error,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('updateFloatingBubbleResult', {
        'title': title,
        'artist': artist,
        'youtubeUrl': youtubeUrl ?? '',
        'error': error ?? '',
      });
    } catch (_) {}
  }

  /// Stops native PCM capture and returns metadata including temp file `path`.
  Future<Map<String, dynamic>?> stopAudioCapture() async {
    if (!Platform.isAndroid && !Platform.isWindows) return null;
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'stopAudioCapture',
    );
    if (raw == null) return null;
    return Map<String, dynamic>.from(raw);
  }

  /// Decodes the local audio file at [path] natively and returns [buckets]
  /// raw amplitudes (0..1). Null when unsupported, missing or undecodable.
  Future<List<double>?> computeWaveform(String path, int buckets) async {
    if (!Platform.isAndroid && !Platform.isWindows) return null;
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'computeWaveform',
        {'path': path, 'buckets': buckets},
      );
      if (raw == null || raw.isEmpty) return null;
      return [for (final v in raw) (v as num).toDouble()];
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Cancels any active capture and deletes its temporary audio file.
  Future<void> cancelAudioCapture() async {
    if (!Platform.isAndroid && !Platform.isWindows) return;
    try {
      await _channel.invokeMethod<bool>('cancelAudioCapture');
    } catch (_) {}
  }
}
