import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../platform/vyro_device.dart';
import 'native_platform_service.dart';
import '../utils/friendly_error.dart';
import 'settings_service.dart';

/// Release asset metadata returned by GitHub Releases.
class VyroUpdateAsset {
  final String name;
  final String downloadUrl;
  final int sizeBytes;

  /// Lower-case hex SHA-256 published by GitHub (`digest: sha256:...`), if any.
  final String? sha256;

  const VyroUpdateAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
    this.sha256,
  });

  factory VyroUpdateAsset.fromJson(Map<String, dynamic> json) {
    final digest = (json['digest'] ?? '').toString().trim().toLowerCase();
    return VyroUpdateAsset(
      name: (json['name'] ?? '').toString().trim(),
      downloadUrl: (json['browser_download_url'] ?? '').toString().trim(),
      sizeBytes: (json['size'] is num) ? (json['size'] as num).toInt() : 0,
      sha256: digest.startsWith('sha256:') ? digest.substring(7) : null,
    );
  }
}

/// Independent release stream per platform. Each one has its own GitHub
/// release tag (`android-v3.6.1`, `tv-v3.6.1`, `windows-v3.6.1`), so shipping a
/// fix for one platform never prompts users of the others.
enum VyroUpdateChannel {
  android('android', 'Android'),
  tv('tv', 'Android TV'),
  windows('windows', 'Windows');

  final String tagPrefix;
  final String label;
  const VyroUpdateChannel(this.tagPrefix, this.label);

  /// Channel of the running app.
  static VyroUpdateChannel current() {
    if (Platform.isWindows) return VyroUpdateChannel.windows;
    if (VyroDevice.isTv) return VyroUpdateChannel.tv;
    return VyroUpdateChannel.android;
  }

  /// Parses the channel out of a tag such as `windows-v3.6.1`.
  /// Returns `null` for legacy combined tags (`v3.5.0`).
  static VyroUpdateChannel? fromTag(String tag) {
    final m = RegExp(
      r'^(android|tv|windows)[-_]',
      caseSensitive: false,
    ).firstMatch(tag.trim());
    if (m == null) return null;
    final prefix = m.group(1)!.toLowerCase();
    for (final c in VyroUpdateChannel.values) {
      if (c.tagPrefix == prefix) return c;
    }
    return null;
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

  /// Platform this release targets, or `null` for a legacy combined release
  /// (plain `vX.Y.Z` tag) that serves every platform it has an asset for.
  final VyroUpdateChannel? channel;
  final bool isDraft;
  final bool isPrerelease;

  const VyroUpdateRelease({
    required this.tagName,
    required this.version,
    required this.title,
    required this.notes,
    required this.htmlUrl,
    required this.publishedAt,
    required this.assets,
    required this.recommendedAsset,
    this.channel,
    this.isDraft = false,
    this.isPrerelease = false,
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
    final publishedAt = publishedRaw.isEmpty
        ? null
        : DateTime.tryParse(publishedRaw);

    final rawAssets = (json['assets'] is List)
        ? json['assets'] as List
        : const [];
    final assets = rawAssets
        .whereType<Map>()
        .map((e) => VyroUpdateAsset.fromJson(Map<String, dynamic>.from(e)))
        .where((a) => a.name.isNotEmpty && a.downloadUrl.isNotEmpty)
        .toList();

    final recommended = AppUpdateService.selectBestPackageAsset(
      assets,
      supportedAbis,
    );

    return VyroUpdateRelease(
      tagName: tagName,
      version: normalizedVersion,
      title: rawName.isEmpty ? 'VYRO v$normalizedVersion' : rawName,
      notes: rawNotes,
      htmlUrl: htmlUrl.isEmpty ? AppConstants.githubReleasesUrl : htmlUrl,
      publishedAt: publishedAt,
      assets: assets,
      recommendedAsset: recommended,
      channel: VyroUpdateChannel.fromTag(tagName),
      isDraft: json['draft'] == true,
      isPrerelease: json['prerelease'] == true,
    );
  }
}

enum VyroUpdateCheckStatus { upToDate, updateAvailable, skippedByUser, error }

class VyroUpdateCheckResult {
  final VyroUpdateCheckStatus status;
  final String currentVersion;
  final String deviceAbi;
  final VyroUpdateRelease? release;
  final String? errorMessage;
  final DateTime checkedAt;
  final VyroUpdateChannel channel;

  /// Every release of this platform newer than the installed version, newest
  /// first. Lets the dialog show what changed across skipped versions.
  final List<VyroUpdateRelease> changelog;

  VyroUpdateCheckResult({
    required this.status,
    required this.currentVersion,
    required this.deviceAbi,
    this.release,
    this.errorMessage,
    this.channel = VyroUpdateChannel.android,
    this.changelog = const [],
    DateTime? checkedAt,
  }) : checkedAt = checkedAt ?? DateTime.now();

  bool get hasUpdate => status == VyroUpdateCheckStatus.updateAvailable;

  bool get isNewerReleasePresent =>
      release != null &&
      (status == VyroUpdateCheckStatus.updateAvailable ||
          status == VyroUpdateCheckStatus.skippedByUser);
}

class _ApiOutcome {
  final List<VyroUpdateRelease> releases;
  final Object? error;
  const _ApiOutcome(this.releases, [this.error]);
}

class _UpdateHttpException implements Exception {
  final String message;
  const _UpdateHttpException(this.message);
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
    v = v.replaceFirst(
      RegExp(r'^(android|tv|windows)[-_]', caseSensitive: false),
      '',
    );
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
    final targetWindows =
        isWindows ??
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

  /// Releases that can update [channel], newest first.
  ///
  /// A release qualifies when it targets that channel (`android-v…`, `tv-v…`,
  /// `windows-v…`), or is a legacy combined release (`v…`) that ships a package
  /// for it. Drafts, pre-releases and releases without a compatible package
  /// (for example one still uploading) are ignored.
  static List<VyroUpdateRelease> candidatesForChannel(
    Iterable<VyroUpdateRelease> releases,
    VyroUpdateChannel channel,
  ) {
    final out = releases.where((r) {
      if (r.isDraft || r.isPrerelease) return false;
      // Rolling "android-latest"-style tags carry no version: never offered.
      if (!RegExp(r'^\d+(\.\d+)*$').hasMatch(r.version)) return false;
      if (r.recommendedAsset == null) return false;
      return r.channel == null || r.channel == channel;
    }).toList();
    out.sort((a, b) {
      final byVersion = compareVersions(b.version, a.version);
      if (byVersion != 0) return byVersion;
      // Same version: a channel-specific release wins over a legacy one.
      if ((a.channel != null) != (b.channel != null)) {
        return a.channel != null ? -1 : 1;
      }
      final ad = a.publishedAt, bd = b.publishedAt;
      if (ad != null && bd != null) return bd.compareTo(ad);
      return 0;
    });
    return out;
  }

  /// Parses the project site's `latest.json` into releases for [channel],
  /// newest first: the latest build (with its packages) followed by older
  /// entries used only for the combined changelog. Returns `null` when the
  /// document is malformed or the latest build has no package for this device,
  /// so the caller falls back to the GitHub API.
  static List<VyroUpdateRelease>? parseManifest(
    dynamic decoded,
    VyroUpdateChannel channel, {
    List<String> supportedAbis = const [],
  }) {
    if (decoded is! Map) return null;
    final channels = decoded['channels'];
    if (channels is! Map) return null;
    final entry = channels[channel.tagPrefix];
    if (entry is! Map) return null;

    VyroUpdateRelease? build(Map m) {
      final version = normalizeVersion((m['version'] ?? '').toString());
      if (version.isEmpty) return null;
      final tag = (m['tag'] ?? '${channel.tagPrefix}-v$version').toString();
      final assets = <Map<String, dynamic>>[];
      final rawAssets = m['assets'];
      if (rawAssets is List) {
        for (final a in rawAssets.whereType<Map>()) {
          final sha = (a['sha256'] ?? '').toString().trim().toLowerCase();
          assets.add({
            'name': (a['name'] ?? '').toString(),
            'browser_download_url': (a['url'] ?? '').toString(),
            'size': a['size'],
            if (sha.isNotEmpty) 'digest': 'sha256:$sha',
          });
        }
      }
      return VyroUpdateRelease.fromGitHubJson({
        'tag_name': tag,
        'name': m['title'],
        'body': m['notes'],
        'html_url': m['htmlUrl'],
        'published_at': m['publishedAt'],
        'assets': assets,
      }, supportedAbis: supportedAbis);
    }

    final latest = build(entry);
    if (latest == null || latest.recommendedAsset == null) return null;
    final history = <VyroUpdateRelease>[];
    final rawHistory = entry['history'];
    if (rawHistory is List) {
      for (final h in rawHistory.whereType<Map>()) {
        final r = build(h);
        if (r != null && compareVersions(r.version, latest.version) < 0) {
          history.add(r);
        }
      }
    }
    history.sort((a, b) => compareVersions(b.version, a.version));
    return [latest, ...history];
  }

  /// The newer of two candidate lists (each newest first). Ties keep
  /// [primary], which carries the richer changelog history.
  static List<VyroUpdateRelease> chooseNewest(
    List<VyroUpdateRelease> primary,
    List<VyroUpdateRelease> secondary,
  ) {
    if (secondary.isEmpty) return primary;
    if (primary.isEmpty) return secondary;
    return compareVersions(secondary.first.version, primary.first.version) > 0
        ? secondary
        : primary;
  }

  Future<List<VyroUpdateRelease>> _fetchApiCandidates(
    http.Client client,
    VyroUpdateChannel channel,
    List<String> supportedAbis,
  ) async {
    final raw = await _fetchAllReleases(client);
    final parsed = raw
        .whereType<Map>()
        .map(
          (m) => VyroUpdateRelease.fromGitHubJson(
            Map<String, dynamic>.from(m),
            supportedAbis: supportedAbis,
          ),
        )
        .toList();
    return candidatesForChannel(parsed, channel);
  }

  /// Downloads and parses the project site's manifest. `null` on any problem
  /// (offline, 404 before the site is published, bad JSON).
  Future<List<VyroUpdateRelease>?> _fetchManifest(
    http.Client client,
    VyroUpdateChannel channel,
    List<String> supportedAbis,
  ) async {
    try {
      // Pages sits behind a CDN that caches for minutes; a per-minute query
      // string keeps checks fresh without hammering it.
      final stamp = DateTime.now().millisecondsSinceEpoch ~/ 60000;
      final response = await client
          .get(
            Uri.parse('${AppConstants.updateManifestUrl}?t=$stamp'),
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'VYRO-Updater',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      return parseManifest(
        jsonDecode(utf8.decode(response.bodyBytes)),
        channel,
        supportedAbis: supportedAbis,
      );
    } catch (_) {
      return null;
    }
  }

  /// Every release from the GitHub API, following pages (100 each, up to 3) so
  /// the newest build is found however many releases exist.
  Future<List<dynamic>> _fetchAllReleases(http.Client client) async {
    final out = <dynamic>[];
    for (var page = 1; page <= 3; page++) {
      final uri = Uri.parse(
        '${AppConstants.githubReleasesListApiUrl}&page=$page',
      );
      final response = await client
          .get(
            uri,
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'VYRO-Updater',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        if (page > 1) break; // keep what we already have
        throw _UpdateHttpException(_httpErrorMessage(response));
      }
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        out.add(decoded);
        break;
      }
      if (decoded is! List) {
        if (page > 1) break;
        throw const _UpdateHttpException(
          'Respuesta inválida de GitHub Releases',
        );
      }
      out.addAll(decoded);
      if (decoded.length < 100) break;
    }
    return out;
  }

  static String _httpErrorMessage(http.Response response) {
    if (response.statusCode == 403 || response.statusCode == 429) {
      return 'GitHub limitó las consultas. Inténtalo de nuevo en unos minutos.';
    }
    if (response.statusCode == 404) {
      return 'No se encontró el repositorio de actualizaciones.';
    }
    return 'GitHub respondió ${response.statusCode}';
  }

  /// Queries GitHub Releases and evaluates whether a newer release exists for
  /// this platform ([VyroUpdateChannel.current]).
  ///
  /// When [ignoreSkipped] is `false` (startup check), a previously skipped version
  /// returns [VyroUpdateCheckStatus.skippedByUser]. Manual checks set
  /// [ignoreSkipped] to `true`.
  Future<VyroUpdateCheckResult> checkForUpdates({
    bool ignoreSkipped = false,
    String? currentVersionOverride,
    List<String>? supportedAbisOverride,
    VyroUpdateChannel? channelOverride,
    http.Client? client,
  }) async {
    if (_isChecking && !ignoreSkipped && latestCheckNotifier.value != null) {
      return latestCheckNotifier.value!;
    }
    _isChecking = true;
    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    final channel = channelOverride ?? VyroUpdateChannel.current();

    String currentVersion = '';
    String abiLabel = 'universal';
    List<String> supportedAbis = const [];

    VyroUpdateCheckResult publish(VyroUpdateCheckResult r) {
      latestCheckNotifier.value = r;
      return r;
    }

    VyroUpdateCheckResult failure(String message) => publish(
      VyroUpdateCheckResult(
        status: VyroUpdateCheckStatus.error,
        currentVersion: currentVersion,
        deviceAbi: abiLabel,
        channel: channel,
        errorMessage: message,
      ),
    );

    try {
      currentVersion =
          currentVersionOverride ??
          await NativePlatformService.instance.getAppVersion();
      supportedAbis =
          supportedAbisOverride ??
          await NativePlatformService.instance.getSupportedAbis();
      abiLabel = primaryAbiLabel(supportedAbis);

      // The project site's latest.json is the fast path, but Pages can lag
      // behind a fresh release (CDN cache, failed deploy). GitHub's own list is
      // asked in parallel and whichever knows the NEWER build wins, so a phone
      // is always pointed at the latest release in a single hop.
      final manifestFuture = _fetchManifest(httpClient, channel, supportedAbis);
      final apiFuture = _fetchApiCandidates(httpClient, channel, supportedAbis)
          .then<_ApiOutcome>(
            (releases) => _ApiOutcome(releases),
            onError: (Object e) => _ApiOutcome(const [], e),
          );

      final manifest = await manifestFuture ?? const <VyroUpdateRelease>[];
      var candidates = manifest;
      if (manifest.isEmpty) {
        final api = await apiFuture;
        if (api.error != null) throw api.error!;
        candidates = api.releases;
      } else {
        final api = await apiFuture.timeout(
          const Duration(seconds: 5),
          onTimeout: () => const _ApiOutcome([]),
        );
        candidates = chooseNewest(manifest, api.releases);
      }

      if (candidates.isEmpty) {
        return publish(
          VyroUpdateCheckResult(
            status: VyroUpdateCheckStatus.upToDate,
            currentVersion: currentVersion,
            deviceAbi: abiLabel,
            channel: channel,
          ),
        );
      }

      final release = candidates.first;
      if (!isNewerVersion(release.version, currentVersion)) {
        return publish(
          VyroUpdateCheckResult(
            status: VyroUpdateCheckStatus.upToDate,
            currentVersion: currentVersion,
            deviceAbi: abiLabel,
            release: release,
            channel: channel,
            changelog: [release],
          ),
        );
      }

      final changelog = candidates
          .where((r) => isNewerVersion(r.version, currentVersion))
          .take(8)
          .toList();

      final skippedVersion = SettingsService.instance.getSkippedUpdateVersion();
      final isSkipped =
          skippedVersion.isNotEmpty &&
          compareVersions(skippedVersion, release.version) == 0;

      return publish(
        VyroUpdateCheckResult(
          status: (!ignoreSkipped && isSkipped)
              ? VyroUpdateCheckStatus.skippedByUser
              : VyroUpdateCheckStatus.updateAvailable,
          currentVersion: currentVersion,
          deviceAbi: abiLabel,
          release: release,
          channel: channel,
          changelog: changelog,
        ),
      );
    } on _UpdateHttpException catch (e) {
      return failure(e.message);
    } on TimeoutException {
      return failure('Tiempo de espera agotado al conectar con GitHub');
    } catch (_) {
      return failure('Sin conexión o error al buscar actualizaciones');
    } finally {
      _isChecking = false;
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  /// Pauses between automatic attempts when the connection drops.
  static const List<Duration> downloadRetryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
  ];

  /// Downloads the selected APK into the FileProvider-exposed `cacheDir/updates/`.
  ///
  /// A dropped connection resumes from the bytes already on disk (HTTP Range),
  /// by itself first and, if it keeps failing, when the person taps
  /// "Reintentar": the partial file is kept until then.
  Future<String> downloadUpdateApk(
    VyroUpdateRelease release, {
    VyroUpdateAsset? asset,
    void Function(int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
    http.Client? client,
    List<Duration> retryDelays = downloadRetryDelays,
  }) async {
    final targetAsset = asset ?? release.recommendedAsset;
    if (targetAsset == null || targetAsset.downloadUrl.isEmpty) {
      throw StateError(
        'No hay ningún paquete compatible con este dispositivo en esta versión.',
      );
    }

    final nativeCache = await NativePlatformService.instance
        .getCacheDirectory();
    final baseCachePath = (nativeCache != null && nativeCache.isNotEmpty)
        ? nativeCache
        : Directory.systemTemp.path;
    final updatesDir = Directory(
      '$baseCachePath${Platform.pathSeparator}updates',
    );
    final safeName = targetAsset.name.replaceAll(
      RegExp(r'[^a-zA-Z0-9._-]'),
      '_',
    );
    final finalPath = '${updatesDir.path}${Platform.pathSeparator}$safeName';
    // The version is part of the partial name: a leftover from another release
    // must never be continued.
    final partFile = File('$finalPath.${release.version}.part');
    final finalFile = File(finalPath);

    if (await updatesDir.exists()) {
      await for (final entity in updatesDir.list()) {
        if (entity is File && entity.uri != partFile.uri) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } else {
      await updatesDir.create(recursive: true);
    }

    Future<void> discardPart() async {
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
    }

    void throwIfCancelled() {
      if (isCancelled != null && isCancelled()) {
        throw const AppUpdateCancelledException();
      }
    }

    final ownsClient = client == null;
    final httpClient = client ?? http.Client();

    try {
      var failures = 0;
      while (true) {
        throwIfCancelled();
        var offset = await partFile.exists() ? await partFile.length() : 0;
        if (targetAsset.sizeBytes > 0 && offset >= targetAsset.sizeBytes) {
          if (offset == targetAsset.sizeBytes) break;
          await discardPart();
          offset = 0;
        }
        final startedAt = offset;
        IOSink? sink;
        try {
          final request = http.Request(
            'GET',
            Uri.parse(targetAsset.downloadUrl),
          );
          request.headers['User-Agent'] = 'VYRO-Updater';
          request.headers['Accept'] = 'application/octet-stream';
          if (offset > 0) request.headers['Range'] = 'bytes=$offset-';

          final streamed = await httpClient
              .send(request)
              .timeout(const Duration(seconds: 20));
          final status = streamed.statusCode;
          if (status == 416) {
            await discardPart();
            throw const SocketException('Rango no válido');
          }
          if (status >= 500) {
            throw const SocketException('El servidor no respondió');
          }
          if (status < 200 || status >= 300) {
            throw HttpException(
              'Error al descargar la actualización (HTTP $status)',
            );
          }
          // 200 to a ranged request means the server sends everything again.
          if (status != 206) offset = 0;

          final length = streamed.contentLength;
          final totalBytes = targetAsset.sizeBytes > 0
              ? targetAsset.sizeBytes
              : (length == null ? -1 : length + offset);
          var receivedBytes = offset;

          sink = partFile.openWrite(
            mode: offset > 0 ? FileMode.append : FileMode.write,
          );
          await for (final chunk in streamed.stream.timeout(
            const Duration(seconds: 30),
          )) {
            throwIfCancelled();
            sink.add(chunk);
            receivedBytes += chunk.length;
            onProgress?.call(receivedBytes, totalBytes);
          }
          await sink.flush();
          await sink.close();
          sink = null;

          if (totalBytes > 0 && receivedBytes < totalBytes) {
            throw const SocketException('La descarga quedó incompleta');
          }
          break;
        } catch (e) {
          try {
            await sink?.close();
          } catch (_) {}
          if (e is AppUpdateCancelledException) {
            await discardPart();
            rethrow;
          }
          if (!isNetworkError(e)) rethrow;
          // An attempt that moved forward does not count against the limit.
          final now = await partFile.exists() ? await partFile.length() : 0;
          failures = now > startedAt ? 1 : failures + 1;
          if (failures > retryDelays.length) rethrow;
          await Future<void>.delayed(retryDelays[failures - 1]);
        }
      }

      if (!await partFile.exists() || await partFile.length() <= 0) {
        throw StateError('El archivo descargado está vacío.');
      }
      if (targetAsset.sizeBytes > 0 &&
          await partFile.length() != targetAsset.sizeBytes) {
        await discardPart();
        throw StateError(
          'La descarga quedó incompleta. Comprueba tu conexión e inténtalo de nuevo.',
        );
      }
      final expectedSha = targetAsset.sha256;
      if (expectedSha != null && expectedSha.isNotEmpty) {
        final actual = (await crypto.sha256.bind(partFile.openRead()).first)
            .toString();
        if (actual != expectedSha) {
          await discardPart();
          throw StateError(
            'El archivo descargado no coincide con el publicado. Inténtalo de nuevo.',
          );
        }
      }

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalPath);
      return finalPath;
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  Future<String> installUpdatePackage(String packagePath) async {
    if (Platform.isWindows) {
      final launched = await NativePlatformService.instance
          .launchWindowsInstaller(packagePath);
      return launched ? 'launched' : 'launch_failed';
    }
    return NativePlatformService.instance.installApk(packagePath);
  }

  Future<String> installApk(String apkPath) {
    return installUpdatePackage(apkPath);
  }
}
