import 'yt_music_models.dart';

YtMusicCollectionType inferYtMusicCollectionType(String browseId) {
  if (browseId.startsWith('UC')) return YtMusicCollectionType.artist;
  if (browseId.startsWith('MPREb_') || browseId.startsWith('OLAK5uy_')) {
    return YtMusicCollectionType.album;
  }
  return YtMusicCollectionType.playlist;
}

void collectYtMusicSearchNodes(
  dynamic node,
  List<Map<String, dynamic>> renderersOut,
  List<Map<String, dynamic>> contOut,
) {
  if (node is Map<String, dynamic>) {
    final item = node['musicResponsiveListItemRenderer'];
    if (item is Map<String, dynamic>) {
      renderersOut.add(item);
    }
    final cont = node['nextContinuationData'];
    if (cont is Map<String, dynamic>) {
      contOut.add(cont);
    }
    for (final value in node.values) {
      collectYtMusicSearchNodes(value, renderersOut, contOut);
    }
  } else if (node is List) {
    for (final item in node) {
      collectYtMusicSearchNodes(item, renderersOut, contOut);
    }
  }
}

void collectYtMusicUpNextNodes(
  dynamic node,
  List<Map<String, dynamic>> renderersOut,
  List<Map<String, dynamic>> radioContOut,
  List<Map<String, dynamic>> nextContOut,
) {
  if (node is Map<String, dynamic>) {
    final renderer = node['playlistPanelVideoRenderer'];
    if (renderer is Map<String, dynamic>) {
      renderersOut.add(renderer);
    }
    final radioCont = node['nextRadioContinuationData'];
    if (radioCont is Map<String, dynamic>) {
      radioContOut.add(radioCont);
    }
    final nextCont = node['nextContinuationData'];
    if (nextCont is Map<String, dynamic>) {
      nextContOut.add(nextCont);
    }
    for (final value in node.values) {
      collectYtMusicUpNextNodes(value, renderersOut, radioContOut, nextContOut);
    }
  } else if (node is List) {
    for (final item in node) {
      collectYtMusicUpNextNodes(item, renderersOut, radioContOut, nextContOut);
    }
  }
}

void collectYtMusicMapsByKey(
  dynamic node,
  String targetKey,
  List<Map<String, dynamic>> out,
) {
  if (node is Map<String, dynamic>) {
    final candidate = node[targetKey];
    if (candidate is Map<String, dynamic>) {
      out.add(candidate);
    }
    for (final value in node.values) {
      collectYtMusicMapsByKey(value, targetKey, out);
    }
  } else if (node is List) {
    for (final item in node) {
      collectYtMusicMapsByKey(item, targetKey, out);
    }
  }
}

String? ytMusicReadString(Map<String, dynamic> map, List<String> path) {
  dynamic cur = map;
  for (final key in path) {
    if (cur is Map && cur.containsKey(key)) {
      cur = cur[key];
    } else {
      return null;
    }
  }
  return cur is String ? cur.trim() : null;
}

Map<String, dynamic>? ytMusicReadMap(
  Map<String, dynamic> map,
  List<String> path,
) {
  dynamic cur = map;
  for (final key in path) {
    if (cur is Map && cur.containsKey(key)) {
      cur = cur[key];
    } else {
      return null;
    }
  }
  return cur is Map<String, dynamic> ? cur : null;
}

String ytMusicExtractRunsText(dynamic renderer) {
  if (renderer is! Map) return '';
  return ytMusicExtractRunsTextFromRunsHolder(renderer['text']);
}

String ytMusicExtractRunsTextFromRunsHolder(dynamic textHolder) {
  final runs = ytMusicExtractRunsRawList(textHolder);
  if (runs == null) {
    if (textHolder is Map && textHolder['simpleText'] is String) {
      return (textHolder['simpleText'] as String).trim();
    }
    return '';
  }
  return runs.map((e) => (e['text'] as String? ?? '')).join().trim();
}

List<Map<String, dynamic>> ytMusicExtractRunsList(dynamic renderer) {
  if (renderer is! Map) return const [];
  return ytMusicExtractRunsRawList(renderer['text']) ?? const [];
}

List<Map<String, dynamic>>? ytMusicExtractRunsRawList(dynamic textHolder) {
  if (textHolder is! Map) return null;
  final runs = textHolder['runs'];
  if (runs is! List) return null;
  return runs.whereType<Map<String, dynamic>>().toList();
}

String? ytMusicExtractBestThumbnail(Map<String, dynamic>? thumbnailMap) {
  if (thumbnailMap == null) return null;
  final thumbs = thumbnailMap['thumbnails'];
  if (thumbs is! List || thumbs.isEmpty) return null;
  Map<String, dynamic>? best;
  int bestWidth = -1;
  for (final item in thumbs) {
    if (item is Map<String, dynamic>) {
      final w = (item['width'] as num?)?.toInt() ?? 0;
      if (w >= bestWidth) {
        bestWidth = w;
        best = item;
      }
    }
  }
  final url = (best?['url'] as String?)?.trim();
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('//')) return 'https:$url';
  return url;
}

bool ytMusicLooksLikeDuration(String text) {
  return RegExp(r'^\d{1,2}(:\d{2}){1,2}$').hasMatch(text.trim());
}

bool ytMusicIsCategoryLabel(String text) {
  final lower = text.toLowerCase();
  return lower == 'song' ||
      lower == 'canción' ||
      lower == 'video' ||
      lower == 'album' ||
      lower == 'álbum' ||
      lower == 'single' ||
      lower == 'ep' ||
      lower.contains('plays') ||
      lower.contains('reproducciones') ||
      lower.contains('views') ||
      lower.contains('vistas');
}

int parseYtMusicDurationLabelToMs(String text) {
  final parts = text.trim().split(':');
  if (parts.length < 2 || parts.length > 3) return 0;
  try {
    final nums = parts.map(int.parse).toList();
    if (nums.length == 2) {
      return (nums[0] * 60 + nums[1]) * 1000;
    }
    return (nums[0] * 3600 + nums[1] * 60 + nums[2]) * 1000;
  } catch (_) {
    return 0;
  }
}
