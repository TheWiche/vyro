import '../../../../music_player/data/models/vyro_audio_track.dart';
import '../../../data/models/download_task.dart';

enum LibraryFilter { all, audio, video, cached }

enum LibrarySort { recent, name, size }

class LibraryEntry {
  final String id;
  final String title;
  final String subtitle;
  final MediaType mediaType;
  final String fileExtension;
  final String path;
  final int sizeBytes;
  final Duration? duration;
  final String? thumbnailUrl;
  final String? artworkPath;
  final int timestampMs;
  final DownloadTask? task;

  const LibraryEntry({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.mediaType,
    required this.fileExtension,
    required this.path,
    required this.sizeBytes,
    this.duration,
    this.thumbnailUrl,
    this.artworkPath,
    required this.timestampMs,
    this.task,
  });

  VyroAudioTrack toTrack() => VyroAudioTrack(
    path: path,
    title: title,
    artist: subtitle,
    durationMs: duration?.inMilliseconds ?? 0,
    sizeBytes: sizeBytes,
    modifiedMs: timestampMs,
    artworkPath: artworkPath,
    thumbnailUrl: thumbnailUrl,
  );
}

/// Merges completed download tasks with scanned device tracks into one list,
/// newest first, de-duplicating files that appear in both sources.
List<LibraryEntry> buildLibraryEntries(
  List<DownloadTask> completedTasks,
  List<VyroAudioTrack> scannedTracks,
) {
  final byPath = <String, LibraryEntry>{};
  final seenFileSignatures = <String>{};

  for (final task in completedTasks) {
    final path = task.savedPath ?? '';
    if (path.startsWith('ytm://')) continue;
    final size = task.totalBytes > 0 ? task.totalBytes : task.downloadedBytes;
    if (size <= 0) continue;

    final key = path.isNotEmpty ? path : task.id;
    if (path.isNotEmpty) {
      final base = path.split(RegExp(r'[\\/]')).last.toLowerCase();
      seenFileSignatures.add('${base}_$size');
    }
    byPath[key] = LibraryEntry(
      id: task.id,
      title: task.title,
      subtitle: (task.author != null && task.author!.isNotEmpty)
          ? task.author!
          : 'VYRO',
      mediaType: task.mediaType,
      fileExtension: task.fileExtension,
      path: path,
      sizeBytes: size,
      thumbnailUrl: task.thumbnailUrl,
      timestampMs: (task.completedAt ?? task.createdAt).millisecondsSinceEpoch,
      task: task,
    );
  }

  for (final track in scannedTracks) {
    if (track.isStreamTrack || track.path.startsWith('ytm://')) continue;
    if (track.sizeBytes <= 0) continue;

    final existing = byPath[track.path];
    if (existing != null) {
      byPath[track.path] = LibraryEntry(
        id: existing.id,
        title: existing.title,
        subtitle: existing.subtitle,
        mediaType: existing.mediaType,
        fileExtension: existing.fileExtension,
        path: track.path,
        sizeBytes: existing.sizeBytes > 0
            ? existing.sizeBytes
            : track.sizeBytes,
        duration:
            existing.duration ?? (track.durationMs > 0 ? track.duration : null),
        thumbnailUrl: existing.thumbnailUrl ?? track.thumbnailUrl,
        artworkPath: track.artworkPath,
        timestampMs: existing.timestampMs,
        task: existing.task,
      );
    } else {
      final base = track.path.split(RegExp(r'[\\/]')).last.toLowerCase();
      final sig = '${base}_${track.sizeBytes}';
      if (!seenFileSignatures.add(sig)) {
        continue;
      }
      final ext = track.path.contains('.')
          ? track.path.split('.').last.toLowerCase()
          : 'm4a';
      byPath[track.path] = LibraryEntry(
        id: track.path,
        title: track.title,
        subtitle: track.displayArtist,
        mediaType: MediaType.audio,
        fileExtension: ext,
        path: track.path,
        sizeBytes: track.sizeBytes,
        duration: track.durationMs > 0 ? track.duration : null,
        thumbnailUrl: track.thumbnailUrl,
        artworkPath: track.artworkPath,
        timestampMs: track.modifiedMs,
      );
    }
  }

  final list = byPath.values.toList()
    ..sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
  return list;
}

List<LibraryEntry> sortLibraryEntries(
  List<LibraryEntry> list,
  LibrarySort sort,
) {
  final out = List<LibraryEntry>.from(list);
  switch (sort) {
    case LibrarySort.recent:
      out.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
    case LibrarySort.name:
      out.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    case LibrarySort.size:
      out.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
  }
  return out;
}

const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

String formatLibraryDate(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}
