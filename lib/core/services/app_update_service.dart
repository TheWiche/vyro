import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import 'native_platform_service.dart';
import 'settings_service.dart';

/// Release asset metadata returned by GitHub Releases.
class VyroUpdateAsset {
  final String name;
  final String downloadUrl;
  final int sizeBytes;

  const VyroUpdateAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
  });

  factory VyroUpdateAsset.fromJson(Map<String, dynamic> json) {
    return VyroUpdateAsset(
      name: (json['name'] ?? '').toString().trim(),
      downloadUrl: (json['browser_download_url'] ?? '').toString().trim(),
      sizeBytes: (json['size'] is num) ? (json['size'] as num).toInt() : 0,
    );
  }
}

/// Parsed GitHub Release metadata for an update candidate.
class VyroUpdateRelease {
  final String tagName;
  final String version;
  final String title;
  final String notes;
  final String htmlUrl;
  final DateTime? publishedAt;
  final List<VyroUpdateAsset> assets;
  final VyroUpdateAsset? recommendedAsset;

  const VyroUpdateRelease({
    required this.tagName,
    required this.version,
    required this.title,
    required this.notes,
    required this.htmlUrl,
    required this.publishedAt,
    required this.assets,
    required this.recommendedAsset,
  });

  factory VyroUpdateRelease.fromGitHubJson(
    Map<String, dynamic> json, {
    List<String> supportedAbis = const [],
  }) {
    final tagName = (json['tag_name'] ?? '').toString().trim();
    final normalizedVersion = AppUpdateService.normalizeVersion(tagName);
    final rawName = (json['name'] ?? '').toString().trim();
    final rawNotes = (json['body'] ?? '').toString().trim();
    final htmlUrl = (json['html_url'] ?? AppConstants.githubReleasesUrl)
        .toString()
        .trim();
    final publishedRaw = (json['published_at'] ?? '').toString().trim();
    final publishedAt =
        publishedRaw.isEmpty ? null : DateTime.tryParse(publishedRaw);

    final rawAssets = (json['assets'] is List) ? json['assets'] as List : const [];
    final assets = rawAssets
        .whereType<Map>()
        .map((e) => VyroUpdateAsset.fromJson(Map<String, dynamic>.from(e)))
        .where((a) => a.name.isNotEmpty && a.downloadUrl.isNotEmpty)
        .toList();

    final recommended =
        AppUpdateService.selectBestPackageAsset(assets, supportedAbis);

    return VyroUpdateRelease(
      tagName: tagName,
      version: normalizedVersion,
      title: rawName.isEmpty ? 'VYRO v$normalizedVersion' : rawName,
      notes: rawNotes,
      htmlUrl: htmlUrl.isEmpty ? AppConstants.githubReleasesUrl : htmlUrl,
      publishedAt: publishedAt,
      assets: assets,
      recommendedAsset: recommended,
    );
  }
}

enum VyroUpdateCheckStatus {
  upToDate,
  updateAvailable,
  skippedByUser,
  error,
}

class VyroUpdateCheckResult {
  final VyroUpdateCheckStatus status;
  final String currentVersion;
  final String deviceAbi;
  final VyroUpdateRelease? release;
  final String? errorMessage;
  final DateTime checkedAt;

  VyroUpdateCheckResult({
    required this.status,
    required this.currentVersion,
    required this.deviceAbi,
    this.release,
    this.errorMessage,
    DateTime? checkedAt,
  }) : checkedAt = checkedAt ?? DateTime.now();

  bool get hasUpdate => status == VyroUpdateCheckStatus.updateAvailable;

  bool get isNewerReleasePresent =>
      release != null &&
      (status == VyroUpdateCheckStatus.updateAvailable ||
          status == VyroUpdateCheckStatus.skippedByUser);
}

class AppUpdateCancelledException implements Exception {
  const AppUpdateCancelledException();
}

/// Checks GitHub Releases for newer VYRO builds, picks the matching ABI APK,
/// downloads it with streaming progress, and hands it off to Android installer.
class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  final ValueNotifier<VyroUpdateCheckResult?> latestCheckNotifier =
      ValueNotifier<VyroUpdateCheckResult?>(null);

  bool _isChecking = false;

  /// Normalizes `"v3.2.0+34"`, `"V3.2.0"`, or `"3.2.0-beta.1"` to `"3.2.0"`.
  static String normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1).trim();
    }
    final plusIdx = v.indexOf('+');
    if (plusIdx >= 0) {
      v = v.substring(0, plusIdx).trim();
    }
    final dashIdx = v.indexOf('-');
    if (dashIdx >= 0) {
      v = v.substring(0, dashIdx).trim();
    }
    return v;
  }

  /// Parses up to 3 numeric semver components (`[major, minor, patch]`).
  static List<int> parseSemverParts(String raw) {
    final normalized = normalizeVersion(raw);
    if (normalized.isEmpty) return const [0, 0, 0];
    final segments = normalized.split('.');
    final parsed = <int>[0, 0, 0];
    for (var i = 0; i < 3 && i < segments.length; i++) {
      final match = RegExp(r'\d+').firstMatch(segments[i]);
      parsed[i] = match != null ? (int.tryParse(match.group(0)!) ?? 0) : 0;
    }
    return parsed;
  }

  /// Compares two version strings by semantic `major.minor.patch` tuples.
  ///
  /// Returns `> 0` when [candidate] is newer than [current], `0` when equal,
  /// and `< 0` when [candidate] is older.
  static int compareVersions(String candidate, String current) {
    final a = parseSemverParts(candidate);
    final b = parseSemverParts(current);
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) {
        return a[i].compareTo(b[i]);
      }
    }
    return 0;
  }

  static bool isNewerVersion(String candidate, String current) {
    return compareVersions(candidate, current) > 0;
  }

  /// Selects the best update package asset for either Windows (`windows-x64`
  /// `.exe` installer / `.zip`) or Android (`.apk` matching ABI or `universal`).
  static VyroUpdateAsset? selectBestPackageAsset(
    List<VyroUpdateAsset> assets,
    List<String> supportedAbis, {
    bool? isWindows,
  }) {
    final targetWindows = isWindows ??
        supportedAbis.any((a) => a.toLowerCase().contains('windows'));
    if (targetWindows) {
      VyroUpdateAsset? findWin(bool Function(String lowerName) test) {
        for (final asset in assets) {
          if (test(asset.name.toLowerCase())) return asset;
        }
        return null;
      }

      return findWin((n) => n.endsWith('.exe') && n.contains('windows')) ??
          findWin((n) => n.endsWith('.exe')) ??
          findWin((n) => n.endsWith('.zip') && n.contains('windows'));
    }
    return selectBestApkAsset(assets, supportedAbis);
  }

  /// Selects the most appropriate `.apk` asset for [supportedAbis], falling
  /// back to `_universal.apk` or the first APK asset when no ABI matches.
  static VyroUpdateAsset? selectBestApkAsset(
    List<VyroUpdateAsset> assets,
    List<String> supportedAbis,
  ) {
    final apkAssets = assets
        .where((a) => a.name.toLowerCase().endsWith('.apk'))
        .toList();
    if (apkAssets.isEmpty) return null;

    VyroUpdateAsset? findByPredicate(bool Function(String lowerName) test) {
      for (final asset in apkAssets) {
        if (test(asset.name.toLowerCase())) return asset;
      }
      return null;
    }

    for (final rawAbi in supportedAbis) {
      final abi = rawAbi.toLowerCase().trim();
      if (abi == 'arm64-v8a' || abi == 'arm64') {
        final hit = findByPredicate(
          (n) => n.contains('arm64-v8a') || n.contains('arm64'),
        );
        if (hit != null) return hit;
      } else if (abi == 'armeabi-v7a' || abi == 'armeabi') {
        final hit = findByPredicate(
          (n) => n.contains('armeabi-v7a') || n.contains('arm-v7a'),
        );
        if (hit != null) return hit;
      } else if (abi == 'x86_64') {
        final hit = findByPredicate((n) => n.contains('x86_64'));
        if (hit != null) return hit;
      } else if (abi == 'x86') {
        final hit = findByPredicate(
          (n) => n.contains('x86') && !n.contains('x86_64'),
        );
        if (hit != null) return hit;
      }
    }

    return findByPredicate((n) => n.contains('universal')) ?? apkAssets.first;
  }

  static String primaryAbiLabel(List<String> supportedAbis) {
    if (supportedAbis.isEmpty) return 'universal';
    return supportedAbis.first.trim();
  }

  /// Queries GitHub Releases `/latest` and evaluates whether a newer release exists.
  ///
  /// When [ignoreSkipped] is `false` (startup check), a previously skipped version
  /// returns [VyroUpdateCheckStatus.skippedByUser]. Manual checks set
  /// [ignoreSkipped] to `true`.
  Future<VyroUpdateCheckResult> checkForUpdates({
    bool ignoreSkipped = false,
    String? currentVersionOverride,
    List<String>? supportedAbisOverride,
    http.Client? client,
  }) async {
    if (_isChecking && !ignoreSkipped && latestCheckNotifier.value != null) {
      return latestCheckNotifier.value!;
    }
    _isChecking = true;
    final ownsClient = client == null;
    final httpClient = client ?? http.Client();

    try {
      final currentVersion =
          currentVersionOverride ?? await NativePlatformService.instance.getAppVersion();
      final supportedAbis =
          supportedAbisOverride ?? await NativePlatformService.instance.getSupportedAbis();
      final abiLabel = primaryAbiLabel(supportedAbis);

      final uri = Uri.parse(AppConstants.githubLatestReleaseApiUrl);
      final response = await httpClient.get(
        uri,
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'VYRO-Updater',
        },
      ).timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) {
        final result = VyroUpdateCheckResult(
          status: VyroUpdateCheckStatus.error,
          currentVersion: currentVersion,
          deviceAbi: abiLabel,
          errorMessage: 'GitHub respondió ${response.statusCode}',
        );
        latestCheckNotifier.value = result;
        return result;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        final result = VyroUpdateCheckResult(
          status: VyroUpdateCheckStatus.error,
          currentVersion: currentVersion,
          deviceAbi: abiLabel,
          errorMessage: 'Respuesta inválida de GitHub Releases',
        );
        latestCheckNotifier.value = result;
        return result;
      }

      if (decoded['draft'] == true) {
        final result = VyroUpdateCheckResult(
          status: VyroUpdateCheckStatus.upToDate,
          currentVersion: currentVersion,
          deviceAbi: abiLabel,
        );
        latestCheckNotifier.value = result;
        return result;
      }

      final release = VyroUpdateRelease.fromGitHubJson(
        decoded,
        supportedAbis: supportedAbis,
      );

      if (release.version.isEmpty) {
        final result = VyroUpdateCheckResult(
          status: VyroUpdateCheckStatus.error,
          currentVersion: currentVersion,
          deviceAbi: abiLabel,
          errorMessage: 'La release no tiene etiqueta de versión válida',
        );
        latestCheckNotifier.value = result;
        return result;
      }

      final isNewer = isNewerVersion(release.version, currentVersion);
      if (!isNewer) {
        final result = VyroUpdateCheckResult(
          status: VyroUpdateCheckStatus.upToDate,
          currentVersion: currentVersion,
          deviceAbi: abiLabel,
          release: release,
        );
        latestCheckNotifier.value = result;
        return result;
      }

      final skippedVersion = SettingsService.instance.getSkippedUpdateVersion();
      final isSkipped =
          skippedVersion.isNotEmpty &&
          compareVersions(skippedVersion, release.version) == 0;

      final result = VyroUpdateCheckResult(
        status: (!ignoreSkipped && isSkipped)
            ? VyroUpdateCheckStatus.skippedByUser
            : VyroUpdateCheckStatus.updateAvailable,
        currentVersion: currentVersion,
        deviceAbi: abiLabel,
        release: release,
      );
      latestCheckNotifier.value = result;
      return result;
    } on TimeoutException {
      final currentVersion =
          currentVersionOverride ?? await NativePlatformService.instance.getAppVersion();
      final supportedAbis =
          supportedAbisOverride ?? await NativePlatformService.instance.getSupportedAbis();
      final result = VyroUpdateCheckResult(
        status: VyroUpdateCheckStatus.error,
        currentVersion: currentVersion,
        deviceAbi: primaryAbiLabel(supportedAbis),
        errorMessage: 'Tiempo de espera agotado al conectar con GitHub',
      );
      latestCheckNotifier.value = result;
      return result;
    } catch (e) {
      final currentVersion =
          currentVersionOverride ?? await NativePlatformService.instance.getAppVersion();
      final supportedAbis =
          supportedAbisOverride ?? await NativePlatformService.instance.getSupportedAbis();
      final result = VyroUpdateCheckResult(
        status: VyroUpdateCheckStatus.error,
        currentVersion: currentVersion,
        deviceAbi: primaryAbiLabel(supportedAbis),
        errorMessage: 'Sin conexión o error al buscar actualizaciones',
      );
      latestCheckNotifier.value = result;
      return result;
    } finally {
      _isChecking = false;
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  /// Downloads the selected APK into the FileProvider-exposed `cacheDir/updates/`.
  Future<String> downloadUpdateApk(
    VyroUpdateRelease release, {
    VyroUpdateAsset? asset,
    void Function(int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
    http.Client? client,
  }) async {
    final targetAsset = asset ?? release.recommendedAsset;
    if (targetAsset == null || targetAsset.downloadUrl.isEmpty) {
      throw StateError('No hay ningún archivo APK compatible en esta release.');
    }

    final nativeCache = await NativePlatformService.instance.getCacheDirectory();
    final baseCachePath = (nativeCache != null && nativeCache.isNotEmpty)
        ? nativeCache
        : Directory.systemTemp.path;
    final updatesDir = Directory('$baseCachePath${Platform.pathSeparator}updates');
    if (await updatesDir.exists()) {
      await for (final entity in updatesDir.list()) {
        if (entity is File) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } else {
      await updatesDir.create(recursive: true);
    }

    final safeName = targetAsset.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final finalPath = '${updatesDir.path}${Platform.pathSeparator}$safeName';
    final partFile = File('$finalPath.part');
    final finalFile = File(finalPath);

    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    IOSink? sink;

    try {
      final request = http.Request('GET', Uri.parse(targetAsset.downloadUrl));
      request.headers['User-Agent'] = 'VYRO-Updater';
      request.headers['Accept'] = 'application/octet-stream';

      final streamed = await httpClient
          .send(request)
          .timeout(const Duration(seconds: 20));
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw HttpException(
          'Error al descargar APK (HTTP ${streamed.statusCode})',
          uri: request.url,
        );
      }

      final totalBytes = streamed.contentLength ??
          (targetAsset.sizeBytes > 0 ? targetAsset.sizeBytes : -1);
      var receivedBytes = 0;

      sink = partFile.openWrite();
      await for (final chunk in streamed.stream) {
        if (isCancelled != null && isCancelled()) {
          throw const AppUpdateCancelledException();
        }
        sink.add(chunk);
        receivedBytes += chunk.length;
        onProgress?.call(receivedBytes, totalBytes);
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (receivedBytes <= 0 || !await partFile.exists()) {
        throw StateError('El archivo APK descargado está vacío.');
      }

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalPath);
      return finalPath;
    } catch (e) {
      await sink?.close();
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  Future<String> installUpdatePackage(String packagePath) async {
    if (Platform.isWindows) {
      final launched =
          await NativePlatformService.instance.launchWindowsInstaller(packagePath);
      return launched ? 'launched' : 'launch_failed';
    }
    return NativePlatformService.instance.installApk(packagePath);
  }

  Future<String> installApk(String apkPath) {
    return installUpdatePackage(apkPath);
  }
}
