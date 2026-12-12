import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'native_platform_service.dart';

/// Decodes [path] natively and returns raw per-bucket amplitudes (0..1), or
/// null when the platform cannot decode the file.
typedef VyroWaveformNativeCall =
    Future<List<double>?> Function(String path, int buckets);

/// Resolves the directory used for the on-disk waveform cache.
typedef VyroWaveformCacheDir = Future<Directory?> Function();

/// Turns raw native amplitudes into display peaks in 0..1.
///
/// Scales so the loudest bucket reaches 1.0 and applies a mild square-root
/// compression so quiet tracks still look alive. Returns null when the input
/// is empty or effectively silent (nothing meaningful to draw).
List<double>? vyroNormalizePeaks(List<double> raw) {
  if (raw.isEmpty) return null;
  var maxValue = 0.0;
  for (final v in raw) {
    if (v.isFinite && v > maxValue) maxValue = v;
  }
  if (maxValue < 1e-5) return null;
  return List<double>.generate(raw.length, (i) {
    final v = raw[i];
    if (!v.isFinite || v <= 0) return 0.0;
    return math.sqrt((v / maxValue).clamp(0.0, 1.0));
  }, growable: false);
}

/// Real amplitude envelope of local audio files.
///
/// Decoding happens natively once per file; results are kept in an LRU memory
/// cache and on disk (`waveforms/<hash>.json` in the app support directory).
/// Concurrent requests for the same file share one decode. Never throws.
class VyroWaveformService {
  VyroWaveformService({
    VyroWaveformNativeCall? nativeCompute,
    VyroWaveformCacheDir? cacheDir,
    this.memoryCapacity = 50,
    this.timeout = const Duration(seconds: 75),
  }) : _native =
           nativeCompute ?? NativePlatformService.instance.computeWaveform,
       _cacheDir = cacheDir ?? _defaultCacheDir;

  static final VyroWaveformService instance = VyroWaveformService();

  static const int _diskFormatVersion = 1;
  static const int _failureMemory = 200;

  final VyroWaveformNativeCall _native;
  final VyroWaveformCacheDir _cacheDir;
  final int memoryCapacity;
  final Duration timeout;

  final LinkedHashMap<String, List<double>> _memory = LinkedHashMap();
  final Map<String, Future<List<double>?>> _inFlight = {};
  final LinkedHashSet<String> _failed = LinkedHashSet();
  Directory? _resolvedDir;
  bool _dirResolved = false;

  static Future<Directory?> _defaultCacheDir() async {
    try {
      final base = await getApplicationSupportDirectory();
      return Directory('${base.path}${Platform.pathSeparator}waveforms');
    } catch (_) {
      return null;
    }
  }

  /// Peaks (0..1, [buckets] long) for the local file at [path], or null when
  /// the file cannot be decoded. Cached results return without decoding.
  Future<List<double>?> peaksFor(String path, {int buckets = 200}) async {
    try {
      final trimmed = path.trim();
      if (trimmed.isEmpty || buckets <= 0) return null;
      final memKey = '$trimmed|$buckets';
      final hit = _memory.remove(memKey);
      if (hit != null) {
        _memory[memKey] = hit; // refresh LRU position
        return hit;
      }
      if (_failed.contains(memKey)) return null;
      final pending = _inFlight[memKey];
      if (pending != null) return pending;

      final future = _load(trimmed, buckets, memKey);
      _inFlight[memKey] = future;
      try {
        return await future;
      } finally {
        _inFlight.remove(memKey);
      }
    } catch (_) {
      return null;
    }
  }

  /// Cached peaks without triggering a decode.
  List<double>? cachedPeaks(String path, {int buckets = 200}) {
    final key = '${path.trim()}|$buckets';
    final hit = _memory.remove(key);
    if (hit != null) _memory[key] = hit;
    return hit;
  }

  Future<List<double>?> _load(String path, int buckets, String memKey) async {
    try {
      final stat = await _statOrNull(path);
      final diskFile = await _diskFileFor(path, buckets, stat);

      final fromDisk = await _readDisk(diskFile, buckets);
      if (fromDisk != null) {
        _remember(memKey, fromDisk);
        return fromDisk;
      }

      final raw = await _native(path, buckets).timeout(timeout);
      final peaks = raw == null ? null : vyroNormalizePeaks(raw);
      if (peaks == null) {
        _markFailed(memKey);
        return null;
      }
      _remember(memKey, peaks);
      unawaited(_writeDisk(diskFile, peaks));
      return peaks;
    } catch (_) {
      _markFailed(memKey);
      return null;
    }
  }

  void _remember(String key, List<double> peaks) {
    _memory.remove(key);
    _memory[key] = peaks;
    while (_memory.length > memoryCapacity) {
      _memory.remove(_memory.keys.first);
    }
  }

  void _markFailed(String key) {
    _failed.add(key);
    while (_failed.length > _failureMemory) {
      _failed.remove(_failed.first);
    }
  }

  Future<FileStat?> _statOrNull(String path) async {
    if (path.contains('://')) return null;
    try {
      final stat = await File(path).stat();
      return stat.type == FileSystemEntityType.notFound ? null : stat;
    } catch (_) {
      return null;
    }
  }

  Future<File?> _diskFileFor(String path, int buckets, FileStat? stat) async {
    try {
      if (!_dirResolved) {
        _resolvedDir = await _cacheDir();
        _dirResolved = true;
      }
      final dir = _resolvedDir;
      if (dir == null) return null;
      final id =
          '$path|${stat?.size ?? 0}|${stat?.modified.millisecondsSinceEpoch ?? 0}|$buckets';
      final hash = sha1.convert(utf8.encode(id)).toString();
      return File('${dir.path}${Platform.pathSeparator}$hash.json');
    } catch (_) {
      return null;
    }
  }

  Future<List<double>?> _readDisk(File? file, int buckets) async {
    if (file == null) return null;
    try {
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map || decoded['v'] != _diskFormatVersion) return null;
      final raw = decoded['p'];
      if (raw is! List || raw.length != buckets) return null;
      final out = <double>[];
      for (final v in raw) {
        if (v is! num) return null;
        out.add(v.toDouble().clamp(0.0, 1.0));
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDisk(File? file, List<double> peaks) async {
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'v': _diskFormatVersion,
          'p': [for (final p in peaks) double.parse(p.toStringAsFixed(3))],
        }),
        flush: true,
      );
      await tmp.rename(file.path);
    } catch (_) {
      // Disk cache is best effort.
    }
  }
}
