import '../../models/vyro_audio_track.dart';

enum YtMusicSearchFilter { all, songs, videos, albums, artists, playlists }

extension YtMusicSearchFilterExtension on YtMusicSearchFilter {
  String get label => switch (this) {
    YtMusicSearchFilter.all => 'Todo',
    YtMusicSearchFilter.songs => 'Canciones',
    YtMusicSearchFilter.videos => 'Videos',
    YtMusicSearchFilter.albums => 'Álbumes',
    YtMusicSearchFilter.artists => 'Artistas',
    YtMusicSearchFilter.playlists => 'Playlists',
  };

  bool get isCollectionFilter =>
      this == YtMusicSearchFilter.albums ||
      this == YtMusicSearchFilter.artists ||
      this == YtMusicSearchFilter.playlists;
}

enum YtMusicCollectionType { album, artist, playlist }

class YtMusicCollectionItem {
  final String browseId;
  final String title;
  final String subtitle;
  final String? thumbnailUrl;
  final YtMusicCollectionType type;

  const YtMusicCollectionItem({
    required this.browseId,
    required this.title,
    this.subtitle = '',
    this.thumbnailUrl,
    required this.type,
  });

  String? get shareableUrl {
    if (browseId.startsWith('UC')) {
      return 'https://music.youtube.com/channel/$browseId';
    }
    if (browseId.startsWith('VL')) {
      return 'https://music.youtube.com/playlist?list=${browseId.substring(2)}';
    }
    if (browseId.startsWith('PL') || browseId.startsWith('OLAK5uy_')) {
      return 'https://music.youtube.com/playlist?list=$browseId';
    }
    return null;
  }
}

class YtMusicShelf {
  final String title;
  final List<VyroAudioTrack> tracks;
  final List<YtMusicCollectionItem> collections;

  const YtMusicShelf({
    required this.title,
    this.tracks = const [],
    this.collections = const [],
  });

  bool get isEmpty => tracks.isEmpty && collections.isEmpty;
}

class YtMusicUpNextPage {
  final List<VyroAudioTrack> tracks;
  final String? continuationToken;

  const YtMusicUpNextPage({this.tracks = const [], this.continuationToken});
}

class YtMusicCollectionDetail {
  final String browseId;
  final String title;
  final String subtitle;
  final String? artistName;
  final String? artistBrowseId;
  final String? thumbnailUrl;
  final YtMusicCollectionType type;
  final List<VyroAudioTrack> tracks;
  final List<YtMusicCollectionItem> albums;
  final List<YtMusicCollectionItem> singles;
  final List<YtMusicCollectionItem> related;
  final String? playlistUrl;

  const YtMusicCollectionDetail({
    required this.browseId,
    required this.title,
    this.subtitle = '',
    this.artistName,
    this.artistBrowseId,
    this.thumbnailUrl,
    required this.type,
    this.tracks = const [],
    this.albums = const [],
    this.singles = const [],
    this.related = const [],
    this.playlistUrl,
  });
}

class YtMusicSearchPage {
  final List<VyroAudioTrack> tracks;
  final List<YtMusicCollectionItem> collections;
  final String? continuationToken;
  final bool isPartial;

  const YtMusicSearchPage({
    this.tracks = const [],
    this.collections = const [],
    this.continuationToken,
    this.isPartial = false,
  });

  bool get isEmpty => tracks.isEmpty && collections.isEmpty;
}

class YtMusicCategory {
  final String id;
  final String label;
  final String searchQuery;

  const YtMusicCategory({
    required this.id,
    required this.label,
    required this.searchQuery,
  });
}
