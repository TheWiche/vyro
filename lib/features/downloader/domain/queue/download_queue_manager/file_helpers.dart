part of '../download_queue_manager.dart';

String _buildFileBaseName({
  required String title,
  required String? author,
  required bool includeAuthor,
}) {
  if (!includeAuthor || author == null) return title;
  final cleanAuthor = author.trim();
  if (cleanAuthor.isEmpty ||
      cleanAuthor == 'YouTube' ||
      cleanAuthor == 'Web Directo') {
    return title;
  }
  if (title.toLowerCase().contains(cleanAuthor.toLowerCase())) {
    return title;
  }
  return '$cleanAuthor - $title';
}

/// Saves a finished temporary file to its destination, falling back to Android MediaStore
/// if direct Scoped Storage filesystem writes fail.
Future<({String savedPath, int fileSize, bool savedViaMediaStore})>
_saveFinalFile(
  File source, {
  required String finalPath,
  required MediaType mediaType,
  required String mimeType,
}) async {
  final sourceBytes = await source.length();
  if (sourceBytes <= 0) {
    throw Exception('El archivo final está vacío (0 bytes)');
  }

  final destFile = File(finalPath);
  try {
    if (await destFile.exists()) {
      await _safeDeleteFile(destFile);
    }
    await _moveFileSafely(source, finalPath);
    final movedSize = await destFile.exists()
        ? await destFile.length()
        : sourceBytes;
    return (
      savedPath: finalPath,
      fileSize: movedSize,
      savedViaMediaStore: false,
    );
  } on FileSystemException {
    if (!Platform.isAndroid) rethrow;
    final fileName = destFile.uri.pathSegments.isNotEmpty
        ? destFile.uri.pathSegments.last
        : finalPath.split(RegExp(r'[/\\]')).last;
    final relSubdir = _extractAndroidRelativeSubdir(destFile.parent.path);
    final mediaStorePath = await NativePlatformService.instance
        .saveToMediaStore(
          sourcePath: source.path,
          fileName: fileName,
          mediaType: mediaType == MediaType.audio ? 'audio' : 'video',
          relativeSubdir: relSubdir,
          mimeType: mimeType,
        );
    if (mediaStorePath == null || mediaStorePath.isEmpty) {
      rethrow;
    }
    await _safeDeleteFile(source);
    return (
      savedPath: mediaStorePath,
      fileSize: sourceBytes,
      savedViaMediaStore: true,
    );
  }
}

String? _extractAndroidRelativeSubdir(String parentPath) {
  final normalized = parentPath.replaceAll('\\', '/');
  const markers = ['/storage/emulated/0/', '/sdcard/'];
  for (final marker in markers) {
    final idx = normalized.indexOf(marker);
    if (idx >= 0) {
      final sub = normalized.substring(idx + marker.length).trim();
      return sub.isEmpty ? null : sub;
    }
  }
  return null;
}

/// Moves a file safely across mount points (falls back to copy+delete on EXDEV).
Future<void> _moveFileSafely(File source, String destinationPath) async {
  final destFile = File(destinationPath);
  if (destFile.parent != source.parent && !await destFile.parent.exists()) {
    await destFile.parent.create(recursive: true);
  }
  try {
    await source.rename(destinationPath);
  } on FileSystemException {
    await source.copy(destinationPath);
    await _safeDeleteFile(source);
  }
}

Future<void> _safeDeleteFile(File file) async {
  try {
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}
