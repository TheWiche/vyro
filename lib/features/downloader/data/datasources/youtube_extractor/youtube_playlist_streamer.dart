import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide VideoQuality;
import '../../models/playlist_preview.dart';

/// Streams a YouTube / YouTube Music playlist progressively so tracks appear
/// live in the UI immediately instead of blocking until the entire list finishes.
Stream<PlaylistPreview> streamYoutubePlaylist(
  YoutubeExplode yt,
  String rawUrl,
  String? listId,
) async* {
  if (listId == null || listId.isEmpty) {
    throw Exception('El enlace no contiene una playlist de YouTube válida.');
  }

  final isYtMusic = rawUrl.toLowerCase().contains('music.youtube.com');
  final platformLabel = isYtMusic
      ? 'YouTube Music Playlist'
      : 'YouTube Playlist';
  final canonicalPlaylistUrl = isYtMusic
      ? 'https://music.youtube.com/playlist?list=$listId'
      : 'https://www.youtube.com/playlist?list=$listId';

  var currentTitle = 'Cargando playlist...';
  var currentAuthor = isYtMusic ? 'YouTube Music' : 'YouTube';
  String? currentThumb;
  int? expectedCount;
  final items = <PlaylistTrackItem>[];
  final seenVideoIds = <String>{};

  yield PlaylistPreview(
    sourceUrl: canonicalPlaylistUrl,
    title: currentTitle,
    author: currentAuthor,
    thumbnailUrl: currentThumb,
    platformLabel: platformLabel,
    isSpotifySource: false,
    isLoadingItems: true,
  );

  final playlistIdObj = PlaylistId(listId);
  // Start playlist header fetch in parallel with video streaming
  final headerFuture = yt.playlists
      .get(playlistIdObj)
      .timeout(const Duration(seconds: 8))
      .then<Playlist?>((p) => p)
      .catchError((_) => null);

  headerFuture.then((p) {
    if (p == null) return;
    if (p.title.trim().isNotEmpty) currentTitle = p.title.trim();
    if (p.author.trim().isNotEmpty) currentAuthor = p.author.trim();
    currentThumb ??= p.thumbnails.highResUrl.isNotEmpty
        ? p.thumbnails.highResUrl
        : p.thumbnails.mediumResUrl;
    expectedCount = p.videoCount;
  });

  await for (final video in yt.playlists.getVideos(playlistIdObj)) {
    final vid = video.id.value;
    if (seenVideoIds.contains(vid)) continue;
    seenVideoIds.add(vid);

    final thumb = video.thumbnails.mediumResUrl.isNotEmpty
        ? video.thumbnails.mediumResUrl
        : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg';
    currentThumb ??= thumb;

    items.add(
      PlaylistTrackItem(
        id: vid,
        title: video.title,
        artist: video.author,
        duration: video.duration,
        thumbnailUrl: thumb,
        youtubeUrl: 'https://www.youtube.com/watch?v=$vid',
        selected: true,
        resolutionStatus: PlaylistItemResolutionStatus.resolved,
      ),
    );

    // Yield first items immediately, then batch every 4 tracks for 60fps UI updates
    if (items.length <= 2 || items.length % 4 == 0) {
      yield PlaylistPreview(
        sourceUrl: canonicalPlaylistUrl,
        title: currentTitle,
        author: currentAuthor,
        thumbnailUrl: currentThumb,
        platformLabel: platformLabel,
        isSpotifySource: false,
        isLoadingItems: true,
        expectedTotalCount: expectedCount,
        items: List<PlaylistTrackItem>.unmodifiable(items),
      );
    }

    if (items.length >= 250) break;
  }

  // Ensure header metadata settled before emitting final snapshot
  final header = await headerFuture;
  if (header != null) {
    if (header.title.trim().isNotEmpty) currentTitle = header.title.trim();
    if (header.author.trim().isNotEmpty) currentAuthor = header.author.trim();
    if (header.thumbnails.highResUrl.isNotEmpty) {
      currentThumb = header.thumbnails.highResUrl;
    }
    expectedCount = header.videoCount ?? expectedCount;
  }

  if (items.isEmpty) {
    throw Exception('No se encontraron videos públicos en esta playlist.');
  }

  yield PlaylistPreview(
    sourceUrl: canonicalPlaylistUrl,
    title: currentTitle,
    author: currentAuthor,
    thumbnailUrl: currentThumb,
    platformLabel: platformLabel,
    isSpotifySource: false,
    isLoadingItems: false,
    expectedTotalCount: expectedCount ?? items.length,
    items: List<PlaylistTrackItem>.unmodifiable(items),
  );
}
