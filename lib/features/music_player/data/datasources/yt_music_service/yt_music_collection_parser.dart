import '../../models/vyro_audio_track.dart';
import 'yt_music_models.dart';
import 'yt_music_parser.dart';
import 'yt_music_parser_utils.dart';

/// Parses an Album (`MPREb_...`), Artist (`UC...`), or Playlist (`VL...`) page.
YtMusicCollectionDetail? parseYtMusicCollectionDetailResponse(
  String browseId,
  Map<String, dynamic> root,
) {
  final type = inferYtMusicCollectionType(browseId);

  // 1. Header parsing (responsive header for album/playlist, immersive for artist)
  final immersiveHdr =
      ytMusicReadMap(root, ['header', 'musicImmersiveHeaderRenderer']) ??
      ytMusicReadMap(root, ['header', 'musicVisualHeaderRenderer']);
  final respHeaders = <Map<String, dynamic>>[];
  collectYtMusicMapsByKey(root, 'musicResponsiveHeaderRenderer', respHeaders);
  final respHdr = respHeaders.isNotEmpty ? respHeaders.first : null;
  final detailHdr = ytMusicReadMap(root, [
    'header',
    'musicDetailHeaderRenderer',
  ]);

  String title = '';
  String subtitle = '';
  String? artistName;
  String? artistBrowseId;
  String? thumbUrl;

  if (immersiveHdr != null) {
    title = ytMusicExtractRunsTextFromRunsHolder(immersiveHdr['title']);
    subtitle = ytMusicExtractRunsTextFromRunsHolder(
      immersiveHdr['subscriptionButton']?['subscribeButtonRenderer']?['subscriberCountText'],
    );
    if (subtitle.isEmpty) {
      subtitle = ytMusicExtractRunsTextFromRunsHolder(
        immersiveHdr['monthlyListenerCount'],
      );
    }
    thumbUrl = ytMusicExtractBestThumbnail(
      ytMusicReadMap(immersiveHdr, [
        'thumbnail',
        'musicThumbnailRenderer',
        'thumbnail',
      ]),
    );
  } else if (respHdr != null) {
    title = ytMusicExtractRunsTextFromRunsHolder(respHdr['title']);
    subtitle = ytMusicExtractRunsTextFromRunsHolder(respHdr['subtitle']);
    final strapRuns = ytMusicExtractRunsRawList(respHdr['straplineTextOne']);
    if (strapRuns != null && strapRuns.isNotEmpty) {
      artistName = ytMusicExtractRunsTextFromRunsHolder(
        respHdr['straplineTextOne'],
      );
      artistBrowseId = ytMusicReadString(strapRuns.first, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]);
    }
    thumbUrl = ytMusicExtractBestThumbnail(
      ytMusicReadMap(respHdr, [
        'thumbnail',
        'musicThumbnailRenderer',
        'thumbnail',
      ]),
    );
  } else if (detailHdr != null) {
    title = ytMusicExtractRunsTextFromRunsHolder(detailHdr['title']);
    subtitle = ytMusicExtractRunsTextFromRunsHolder(detailHdr['subtitle']);
    thumbUrl = ytMusicExtractBestThumbnail(
      ytMusicReadMap(detailHdr, [
        'thumbnail',
        'musicThumbnailRenderer',
        'thumbnail',
      ]),
    );
  }

  if (title.isEmpty) return null;

  // 2. Collect main track list (from secondaryContents or artist top shelf)
  final tracks = <VyroAudioTrack>[];
  final seenVids = <String>{};
  final shelfNodes = <Map<String, dynamic>>[];
  collectYtMusicMapsByKey(root, 'musicShelfRenderer', shelfNodes);
  collectYtMusicMapsByKey(root, 'musicPlaylistShelfRenderer', shelfNodes);

  for (final shelf in shelfNodes) {
    final contents = shelf['contents'];
    if (contents is! List) continue;
    for (final entry in contents) {
      if (entry is! Map<String, dynamic>) continue;
      final r = entry['musicResponsiveListItemRenderer'];
      if (r is! Map<String, dynamic>) continue;
      final parsedTrack = parseYtMusicResponsiveListItem(
        r,
        fallbackArtist: artistName,
        fallbackAlbum: type == YtMusicCollectionType.album ? title : null,
        fallbackThumb: thumbUrl,
      );
      if (parsedTrack == null) continue;
      final vid = parsedTrack.effectiveVideoId;
      if (vid != null && seenVids.add(vid)) {
        tracks.add(parsedTrack);
      }
    }
    if (tracks.isNotEmpty && type != YtMusicCollectionType.artist) break;
  }

  // 3. Collect artist/related carousels
  final carousels = parseYtMusicBrowseShelvesResponse(root);
  final albums = <YtMusicCollectionItem>[];
  final singles = <YtMusicCollectionItem>[];
  final related = <YtMusicCollectionItem>[];
  for (final shelf in carousels) {
    final lower = shelf.title.toLowerCase();
    if (lower.contains('single') || lower.contains('ep')) {
      singles.addAll(shelf.collections);
    } else if (lower.contains('álbum') || lower.contains('album')) {
      albums.addAll(shelf.collections);
    } else {
      related.addAll(shelf.collections);
    }
  }

  String? playlistUrl;
  final playlistId = ytMusicReadString(respHdr ?? const {}, [
    'buttons',
    '0',
    'musicPlayButtonRenderer',
    'playNavigationEndpoint',
    'watchPlaylistEndpoint',
    'playlistId',
  ]);
  if (browseId.startsWith('VL')) {
    playlistUrl =
        'https://music.youtube.com/playlist?list=${browseId.substring(2)}';
  } else if (browseId.startsWith('MPREb_') || browseId.startsWith('OLAK5uy_')) {
    final pid = playlistId ?? browseId;
    playlistUrl = pid.startsWith('OLAK5uy_') || pid.startsWith('PL')
        ? 'https://music.youtube.com/playlist?list=$pid'
        : null;
  }
  if (playlistUrl == null) {
    final watchPls = <Map<String, dynamic>>[];
    collectYtMusicMapsByKey(root, 'watchPlaylistEndpoint', watchPls);
    for (final wp in watchPls) {
      final pid = (wp['playlistId'] as String?)?.trim();
      if (pid != null && pid.isNotEmpty) {
        playlistUrl = 'https://music.youtube.com/playlist?list=$pid';
        break;
      }
    }
  }

  return YtMusicCollectionDetail(
    browseId: browseId,
    title: title,
    subtitle: subtitle,
    artistName: artistName,
    artistBrowseId: artistBrowseId,
    thumbnailUrl: thumbUrl,
    type: type,
    tracks: tracks,
    albums: albums,
    singles: singles,
    related: related,
    playlistUrl: playlistUrl,
  );
}
