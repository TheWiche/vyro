import 'package:equatable/equatable.dart';

enum VyroRepeatMode {
  off,
  all,
  one,
}

class VyroAudioTrack extends Equatable {
  final String path;
  final String title;
  final String? artist;
  final String? album;
  final int durationMs;
  final int sizeBytes;
  final int modifiedMs;
  final String? artworkPath;
  final String? thumbnailUrl;
  final String? videoId;
  final bool isOnlineTrack;
  final bool isCachedOffline;

  const VyroAudioTrack({
    required this.path,
    required this.title,
    this.artist,
    this.album,
    this.durationMs = 0,
    this.sizeBytes = 0,
    this.modifiedMs = 0,
    this.artworkPath,
    this.thumbnailUrl,
    this.videoId,
    this.isOnlineTrack = false,
    this.isCachedOffline = false,
  });

  bool get isStreamTrack => isOnlineTrack || path.startsWith('ytm://');

  String? get effectiveVideoId {
    if (videoId != null && videoId!.isNotEmpty) return videoId;
    if (path.startsWith('ytm://') && path.length > 6) {
      return path.substring(6);
    }
    return null;
  }

  String? get shareableUrl {
    final vid = effectiveVideoId;
    if (vid == null || vid.isEmpty) return null;
    return 'https://music.youtube.com/watch?v=$vid';
  }

  String get displayArtist =>
      (artist != null && artist!.trim().isNotEmpty)
          ? artist!.trim()
          : 'Artista desconocido';

  Duration get duration => Duration(milliseconds: durationMs < 0 ? 0 : durationMs);

  VyroAudioTrack copyWith({
    String? path,
    String? title,
    String? artist,
    String? album,
    int? durationMs,
    int? sizeBytes,
    int? modifiedMs,
    String? artworkPath,
    String? thumbnailUrl,
    String? videoId,
    bool? isOnlineTrack,
    bool? isCachedOffline,
  }) {
    return VyroAudioTrack(
      path: path ?? this.path,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      durationMs: durationMs ?? this.durationMs,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      modifiedMs: modifiedMs ?? this.modifiedMs,
      artworkPath: artworkPath ?? this.artworkPath,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      videoId: videoId ?? this.videoId,
      isOnlineTrack: isOnlineTrack ?? this.isOnlineTrack,
      isCachedOffline: isCachedOffline ?? this.isCachedOffline,
    );
  }

  Map<String, dynamic> toJsonMap() => {
        'path': path,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': durationMs,
        'sizeBytes': sizeBytes,
        'modifiedMs': modifiedMs,
        'artworkPath': artworkPath,
        'thumbnailUrl': thumbnailUrl,
        'videoId': effectiveVideoId,
        'isOnlineTrack': isOnlineTrack,
        'isCachedOffline': isCachedOffline,
      };

  factory VyroAudioTrack.fromJsonMap(Map<String, dynamic> map) {
    final vid = (map['videoId'] as String?)?.trim();
    final rawPath = (map['path'] as String? ?? '').trim();
    final path = rawPath.isNotEmpty
        ? rawPath
        : (vid != null && vid.isNotEmpty ? 'ytm://$vid' : '');
    return VyroAudioTrack(
      path: path,
      title: (map['title'] as String? ?? '').trim(),
      artist: (map['artist'] as String?)?.trim(),
      album: (map['album'] as String?)?.trim(),
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      modifiedMs: (map['modifiedMs'] as num?)?.toInt() ?? 0,
      artworkPath: (map['artworkPath'] as String?)?.trim(),
      thumbnailUrl: (map['thumbnailUrl'] as String?)?.trim(),
      videoId: vid,
      isOnlineTrack: map['isOnlineTrack'] as bool? ?? path.startsWith('ytm://'),
      isCachedOffline: map['isCachedOffline'] as bool? ?? false,
    );
  }

  factory VyroAudioTrack.fromNativeMap(Map<dynamic, dynamic> map) {
    final rawPath = (map['path'] as String? ?? '').trim();
    final rawTitle = (map['title'] as String? ?? '').trim();
    final fileName = (map['fileName'] as String? ?? '').trim();
    final fallbackTitle = fileName.contains('.')
        ? fileName.substring(0, fileName.lastIndexOf('.'))
        : (rawPath.split(RegExp(r'[\\/]')).last);

    return VyroAudioTrack(
      path: rawPath,
      title: rawTitle.isNotEmpty ? rawTitle : fallbackTitle,
      artist: (map['artist'] as String?)?.trim(),
      album: (map['album'] as String?)?.trim(),
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      modifiedMs: (map['modifiedMs'] as num?)?.toInt() ?? 0,
      artworkPath: (map['artworkPath'] as String?)?.trim(),
    );
  }

  @override
  List<Object?> get props => [
        path,
        title,
        artist,
        album,
        durationMs,
        sizeBytes,
        modifiedMs,
        artworkPath,
        thumbnailUrl,
        videoId,
        isOnlineTrack,
        isCachedOffline,
      ];
}

class VyroLocalPlaylist extends Equatable {
  final String id;
  final String name;
  final int createdAtMs;
  final List<VyroAudioTrack> tracks;

  /// Link it was imported from, so importing it again completes this list.
  final String? sourceUrl;

  const VyroLocalPlaylist({
    required this.id,
    required this.name,
    this.createdAtMs = 0,
    this.tracks = const [],
    this.sourceUrl,
  });

  String? get coverUrl {
    for (final t in tracks) {
      if (t.thumbnailUrl != null && t.thumbnailUrl!.isNotEmpty) {
        return t.thumbnailUrl;
      }
    }
    return null;
  }

  String? get coverFilePath {
    for (final t in tracks) {
      if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
        return t.artworkPath;
      }
    }
    return null;
  }

  VyroLocalPlaylist copyWith({
    String? id,
    String? name,
    int? createdAtMs,
    List<VyroAudioTrack>? tracks,
    String? sourceUrl,
  }) {
    return VyroLocalPlaylist(
      sourceUrl: sourceUrl ?? this.sourceUrl,
      id: id ?? this.id,
      name: name ?? this.name,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      tracks: tracks ?? this.tracks,
    );
  }

  Map<String, dynamic> toJsonMap() => {
        'id': id,
        'name': name,
        'createdAtMs': createdAtMs,
        'tracks': tracks.map((t) => t.toJsonMap()).toList(),
        if (sourceUrl != null) 'sourceUrl': sourceUrl,
      };

  factory VyroLocalPlaylist.fromJsonMap(Map<String, dynamic> map) {
    final rawTracks = map['tracks'];
    final parsedTracks = <VyroAudioTrack>[];
    if (rawTracks is List) {
      for (final item in rawTracks) {
        if (item is Map) {
          final track = VyroAudioTrack.fromJsonMap(
            Map<String, dynamic>.from(item),
          );
          if (track.path.isNotEmpty) {
            parsedTracks.add(track);
          }
        }
      }
    }
    return VyroLocalPlaylist(
      sourceUrl: map['sourceUrl'] as String?,
      id: (map['id'] as String? ?? '').trim(),
      name: (map['name'] as String? ?? 'Mi lista').trim(),
      createdAtMs: (map['createdAtMs'] as num?)?.toInt() ?? 0,
      tracks: parsedTracks,
    );
  }

  @override
  List<Object?> get props => [id, name, createdAtMs, tracks, sourceUrl];
}
