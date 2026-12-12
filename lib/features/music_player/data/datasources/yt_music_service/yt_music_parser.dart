import '../../models/vyro_audio_track.dart';
import 'yt_music_models.dart';
import 'yt_music_parser_utils.dart';

/// Parses both tracks, collections, and continuation token out of Innertube
/// `/search` JSON in a single tree traversal.
YtMusicSearchPage parseYtMusicSearchPageResponse(Map<String, dynamic> root) {
  final renderers = <Map<String, dynamic>>[];
  final contHolders = <Map<String, dynamic>>[];
  collectYtMusicSearchNodes(root, renderers, contHolders);

  final seenVids = <String>{};
  final seenBrowse = <String>{};
  final tracks = <VyroAudioTrack>[];
  final collections = <YtMusicCollectionItem>[];
  for (final r in renderers) {
    final track = parseYtMusicResponsiveListItem(r);
    if (track != null) {
      final vid = track.effectiveVideoId;
      if (vid != null && seenVids.add(vid)) {
        tracks.add(track);
      }
      continue;
    }
    final col = parseYtMusicResponsiveCollectionItem(r);
    if (col != null && seenBrowse.add(col.browseId)) {
      collections.add(col);
    }
  }

  String? token;
  for (final c in contHolders) {
    final candidate = (c['continuation'] as String?)?.trim();
    if (candidate != null && candidate.isNotEmpty) {
      token = candidate;
      break;
    }
  }
  return YtMusicSearchPage(
    tracks: tracks,
    collections: collections,
    continuationToken: token,
  );
}

/// Parses `musicCarouselShelfRenderer` & `musicShelfRenderer` discovery shelves
/// from `FEmusic_explore` or `FEmusic_home`.
List<YtMusicShelf> parseYtMusicBrowseShelvesResponse(
  Map<String, dynamic> root,
) {
  final carousels = <Map<String, dynamic>>[];
  collectYtMusicMapsByKey(root, 'musicCarouselShelfRenderer', carousels);

  final shelves = <YtMusicShelf>[];
  for (final c in carousels) {
    final headerTitle = ytMusicExtractRunsTextFromRunsHolder(
      ytMusicReadMap(c, [
        'header',
        'musicCarouselShelfBasicHeaderRenderer',
        'title',
      ]),
    );
    if (headerTitle.isEmpty) continue;
    final contents = c['contents'];
    if (contents is! List) continue;

    final tracks = <VyroAudioTrack>[];
    final collections = <YtMusicCollectionItem>[];
    final seenVids = <String>{};
    final seenCols = <String>{};

    for (final entry in contents) {
      if (entry is! Map<String, dynamic>) continue;
      final twoRow = entry['musicTwoRowItemRenderer'];
      if (twoRow is Map<String, dynamic>) {
        final parsed = parseYtMusicTwoRowItem(twoRow);
        if (parsed.track != null) {
          final vid = parsed.track!.effectiveVideoId;
          if (vid != null && seenVids.add(vid)) {
            tracks.add(parsed.track!);
          }
        } else if (parsed.collection != null) {
          if (seenCols.add(parsed.collection!.browseId)) {
            collections.add(parsed.collection!);
          }
        }
        continue;
      }
      final resp = entry['musicResponsiveListItemRenderer'];
      if (resp is Map<String, dynamic>) {
        final track = parseYtMusicResponsiveListItem(resp);
        if (track != null) {
          final vid = track.effectiveVideoId;
          if (vid != null && seenVids.add(vid)) {
            tracks.add(track);
          }
        } else {
          final col = parseYtMusicResponsiveCollectionItem(resp);
          if (col != null && seenCols.add(col.browseId)) {
            collections.add(col);
          }
        }
      }
    }

    if (tracks.isNotEmpty || collections.isNotEmpty) {
      shelves.add(
        YtMusicShelf(
          title: headerTitle,
          tracks: tracks,
          collections: collections,
        ),
      );
    }
  }
  return shelves;
}

/// Parses `musicResponsiveListItemRenderer` objects out of Innertube `/search` JSON.
List<VyroAudioTrack> parseYtMusicSearchSongsResponse(
  Map<String, dynamic> root,
) {
  final renderers = <Map<String, dynamic>>[];
  collectYtMusicMapsByKey(root, 'musicResponsiveListItemRenderer', renderers);

  final seen = <String>{};
  final tracks = <VyroAudioTrack>[];

  for (final r in renderers) {
    final track = parseYtMusicResponsiveListItem(r);
    if (track == null) continue;
    final vid = track.effectiveVideoId;
    if (vid == null || !seen.add(vid)) continue;
    tracks.add(track);
  }
  return tracks;
}

/// Parses `playlistPanelVideoRenderer` entries and radio continuation token
/// out of Innertube `/next` JSON.
YtMusicUpNextPage parseYtMusicUpNextPageResponse(
  Map<String, dynamic> root, {
  String? excludeVideoId,
}) {
  final renderers = <Map<String, dynamic>>[];
  final radioContNodes = <Map<String, dynamic>>[];
  final nextContNodes = <Map<String, dynamic>>[];
  collectYtMusicUpNextNodes(root, renderers, radioContNodes, nextContNodes);

  final seen = <String>{};
  if (excludeVideoId != null && excludeVideoId.isNotEmpty) {
    seen.add(excludeVideoId);
  }
  final tracks = <VyroAudioTrack>[];

  for (final r in renderers) {
    final track = parseYtMusicPlaylistPanelVideo(r);
    if (track == null) continue;
    final vid = track.effectiveVideoId;
    if (vid == null || !seen.add(vid)) continue;
    tracks.add(track);
  }

  String? nextToken;
  for (final node in [...radioContNodes, ...nextContNodes]) {
    final tok = (node['continuation'] as String?)?.trim();
    if (tok != null && tok.isNotEmpty) {
      nextToken = tok;
      break;
    }
  }

  return YtMusicUpNextPage(tracks: tracks, continuationToken: nextToken);
}

/// Parses `playlistPanelVideoRenderer` entries out of Innertube `/next` JSON.
List<VyroAudioTrack> parseYtMusicUpNextResponse(
  Map<String, dynamic> root, {
  String? excludeVideoId,
}) {
  return parseYtMusicUpNextPageResponse(
    root,
    excludeVideoId: excludeVideoId,
  ).tracks;
}

VyroAudioTrack? parseYtMusicResponsiveListItem(
  Map<String, dynamic> r, {
  String? fallbackArtist,
  String? fallbackAlbum,
  String? fallbackThumb,
}) {
  String? videoId = ytMusicReadString(r, ['playlistItemData', 'videoId']);
  videoId ??= ytMusicReadString(r, [
    'overlay',
    'musicItemThumbnailOverlayRenderer',
    'content',
    'musicPlayButtonRenderer',
    'playNavigationEndpoint',
    'watchEndpoint',
    'videoId',
  ]);
  videoId ??= ytMusicReadString(r, [
    'navigationEndpoint',
    'watchEndpoint',
    'videoId',
  ]);
  if (videoId == null || videoId.isEmpty) return null;

  final flexCols = r['flexColumns'];
  String title = '';
  String? artist;
  String? album;
  int durationMs = 0;

  if (flexCols is List && flexCols.isNotEmpty) {
    final col0 = flexCols[0];
    title = ytMusicExtractRunsText(
      col0 is Map ? col0['musicResponsiveListItemFlexColumnRenderer'] : null,
    );

    if (flexCols.length > 1) {
      final col1 = flexCols[1];
      final runs = ytMusicExtractRunsList(
        col1 is Map ? col1['musicResponsiveListItemFlexColumnRenderer'] : null,
      );
      final parts = <String>[];
      for (final run in runs) {
        final text = (run['text'] as String? ?? '').trim();
        if (text.isEmpty || text == '•' || text == '&' || text == ',') {
          continue;
        }
        if (ytMusicLooksLikeDuration(text)) {
          durationMs = parseYtMusicDurationLabelToMs(text);
        } else if (!ytMusicIsCategoryLabel(text)) {
          parts.add(text);
        }
      }
      if (parts.isNotEmpty) {
        artist = parts.first;
      }
      if (parts.length > 1) {
        album = parts[1];
      }
    }
  }

  if (title.isEmpty) return null;

  if (durationMs == 0) {
    final fixedCols = r['fixedColumns'];
    if (fixedCols is List && fixedCols.isNotEmpty) {
      final col0 = fixedCols[0];
      final durText = ytMusicExtractRunsText(
        col0 is Map ? col0['musicResponsiveListItemFixedColumnRenderer'] : null,
      );
      if (ytMusicLooksLikeDuration(durText)) {
        durationMs = parseYtMusicDurationLabelToMs(durText);
      }
    }
  }

  final thumbUrl =
      ytMusicExtractBestThumbnail(
        ytMusicReadMap(r, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail']),
      ) ??
      fallbackThumb;

  return VyroAudioTrack(
    path: 'ytm://$videoId',
    videoId: videoId,
    title: title,
    artist: artist ?? fallbackArtist,
    album: album ?? fallbackAlbum,
    durationMs: durationMs,
    thumbnailUrl: thumbUrl,
    isOnlineTrack: true,
  );
}

YtMusicCollectionItem? parseYtMusicResponsiveCollectionItem(
  Map<String, dynamic> r,
) {
  final browseId =
      ytMusicReadString(r, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]) ??
      ytMusicReadString(r, [
        'overlay',
        'musicItemThumbnailOverlayRenderer',
        'content',
        'musicPlayButtonRenderer',
        'playNavigationEndpoint',
        'watchPlaylistEndpoint',
        'playlistId',
      ]);
  if (browseId == null || browseId.isEmpty) return null;

  final flexCols = r['flexColumns'];
  String title = '';
  String subtitle = '';
  if (flexCols is List && flexCols.isNotEmpty) {
    final col0 = flexCols[0];
    title = ytMusicExtractRunsText(
      col0 is Map ? col0['musicResponsiveListItemFlexColumnRenderer'] : null,
    );
    if (flexCols.length > 1) {
      final col1 = flexCols[1];
      subtitle = ytMusicExtractRunsText(
        col1 is Map ? col1['musicResponsiveListItemFlexColumnRenderer'] : null,
      );
    }
  }
  if (title.isEmpty) return null;

  final thumbUrl = ytMusicExtractBestThumbnail(
    ytMusicReadMap(r, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail']),
  );
  return YtMusicCollectionItem(
    browseId: browseId,
    title: title,
    subtitle: subtitle,
    thumbnailUrl: thumbUrl,
    type: inferYtMusicCollectionType(browseId),
  );
}

({VyroAudioTrack? track, YtMusicCollectionItem? collection})
parseYtMusicTwoRowItem(Map<String, dynamic> r) {
  final title = ytMusicExtractRunsTextFromRunsHolder(r['title']);
  if (title.isEmpty) return (track: null, collection: null);
  final subtitle = ytMusicExtractRunsTextFromRunsHolder(r['subtitle']);
  final thumbUrl = ytMusicExtractBestThumbnail(
    ytMusicReadMap(r, [
      'thumbnailRenderer',
      'musicThumbnailRenderer',
      'thumbnail',
    ]),
  );

  final videoId = ytMusicReadString(r, [
    'navigationEndpoint',
    'watchEndpoint',
    'videoId',
  ]);
  if (videoId != null && videoId.isNotEmpty) {
    final artistPart = subtitle
        .split('•')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !ytMusicIsCategoryLabel(e))
        .firstOrNull;
    return (
      track: VyroAudioTrack(
        path: 'ytm://$videoId',
        videoId: videoId,
        title: title,
        artist: artistPart ?? subtitle,
        thumbnailUrl: thumbUrl,
        isOnlineTrack: true,
      ),
      collection: null,
    );
  }

  final browseId = ytMusicReadString(r, [
    'navigationEndpoint',
    'browseEndpoint',
    'browseId',
  ]);
  if (browseId != null && browseId.isNotEmpty) {
    return (
      track: null,
      collection: YtMusicCollectionItem(
        browseId: browseId,
        title: title,
        subtitle: subtitle,
        thumbnailUrl: thumbUrl,
        type: inferYtMusicCollectionType(browseId),
      ),
    );
  }
  return (track: null, collection: null);
}

VyroAudioTrack? parseYtMusicPlaylistPanelVideo(Map<String, dynamic> r) {
  final videoId =
      (r['videoId'] as String?)?.trim() ??
      ytMusicReadString(r, ['navigationEndpoint', 'watchEndpoint', 'videoId']);
  if (videoId == null || videoId.isEmpty) return null;

  final title = ytMusicExtractRunsTextFromRunsHolder(r['title']);
  if (title.isEmpty) return null;

  final bylineRuns =
      ytMusicExtractRunsRawList(r['shortBylineText']) ??
      ytMusicExtractRunsRawList(r['longBylineText']);
  String? artist;
  if (bylineRuns != null) {
    for (final run in bylineRuns) {
      final t = (run['text'] as String? ?? '').trim();
      if (t.isNotEmpty && t != '•' && !ytMusicLooksLikeDuration(t)) {
        artist = t;
        break;
      }
    }
  }

  final durText = ytMusicExtractRunsTextFromRunsHolder(r['lengthText']);
  final durationMs = ytMusicLooksLikeDuration(durText)
      ? parseYtMusicDurationLabelToMs(durText)
      : 0;
  final thumbUrl = ytMusicExtractBestThumbnail(
    r['thumbnail'] as Map<String, dynamic>?,
  );

  return VyroAudioTrack(
    path: 'ytm://$videoId',
    videoId: videoId,
    title: title,
    artist: artist,
    durationMs: durationMs,
    thumbnailUrl: thumbUrl,
    isOnlineTrack: true,
  );
}
