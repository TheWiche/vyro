import 'package:equatable/equatable.dart';

enum PlaylistItemResolutionStatus {
  unresolved,
  resolving,
  resolved,
  failed,
}

class PlaylistTrackItem extends Equatable {
  final String id;
  final String title;
  final String artist;
  final Duration? duration;
  final String? thumbnailUrl;
  final String? youtubeUrl;
  final bool selected;
  final PlaylistItemResolutionStatus resolutionStatus;

  const PlaylistTrackItem({
    required this.id,
    required this.title,
    required this.artist,
    this.duration,
    this.thumbnailUrl,
    this.youtubeUrl,
    this.selected = true,
    this.resolutionStatus = PlaylistItemResolutionStatus.unresolved,
  });

  PlaylistTrackItem copyWith({
    String? id,
    String? title,
    String? artist,
    Duration? duration,
    String? thumbnailUrl,
    String? youtubeUrl,
    bool? selected,
    PlaylistItemResolutionStatus? resolutionStatus,
  }) {
    return PlaylistTrackItem(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      duration: duration ?? this.duration,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      youtubeUrl: youtubeUrl ?? this.youtubeUrl,
      selected: selected ?? this.selected,
      resolutionStatus: resolutionStatus ?? this.resolutionStatus,
    );
  }

  @override
  List<Object?> get props => [
        id,
        title,
        artist,
        duration,
        thumbnailUrl,
        youtubeUrl,
        selected,
        resolutionStatus,
      ];
}

class PlaylistPreview extends Equatable {
  final String sourceUrl;
  final String title;
  final String author;
  final String? thumbnailUrl;
  final String platformLabel;
  final bool isSpotifySource;
  final bool isLoadingItems;
  final int? expectedTotalCount;
  final List<PlaylistTrackItem> items;

  const PlaylistPreview({
    required this.sourceUrl,
    required this.title,
    required this.author,
    this.thumbnailUrl,
    this.platformLabel = 'Lista de YouTube',
    this.isSpotifySource = false,
    this.isLoadingItems = false,
    this.expectedTotalCount,
    this.items = const [],
  });

  int get selectedCount => items.where((item) => item.selected).length;

  bool get allSelected =>
      items.isNotEmpty && items.every((item) => item.selected);

  PlaylistPreview copyWith({
    String? sourceUrl,
    String? title,
    String? author,
    String? thumbnailUrl,
    String? platformLabel,
    bool? isSpotifySource,
    bool? isLoadingItems,
    int? expectedTotalCount,
    List<PlaylistTrackItem>? items,
  }) {
    return PlaylistPreview(
      sourceUrl: sourceUrl ?? this.sourceUrl,
      title: title ?? this.title,
      author: author ?? this.author,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      platformLabel: platformLabel ?? this.platformLabel,
      isSpotifySource: isSpotifySource ?? this.isSpotifySource,
      isLoadingItems: isLoadingItems ?? this.isLoadingItems,
      expectedTotalCount: expectedTotalCount ?? this.expectedTotalCount,
      items: items ?? this.items,
    );
  }

  @override
  List<Object?> get props => [
        sourceUrl,
        title,
        author,
        thumbnailUrl,
        platformLabel,
        isSpotifySource,
        isLoadingItems,
        expectedTotalCount,
        items,
      ];
}
