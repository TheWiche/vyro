import 'youtube_extractor_models.dart';

String normalizeYoutubeSearchText(String input) {
  return input.replaceAll('\u00A0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

String extractYoutubeCoreTrackTitle(String rawTitle) {
  var core = normalizeYoutubeSearchText(rawTitle);
  core = core.replaceAll(
    RegExp(
      r'\s*[\(\[]\s*(?:feat\.?|ft\.?|with|prod\.?|from\b|remaster(?:ed)?|explicit|radio edit|album version|bonus track)[^\)\]]*[\)\]]',
      caseSensitive: false,
    ),
    '',
  );
  core = core.replaceAll(
    RegExp(
      r'\s+-\s+(?:remaster(?:ed)?|single version|album version|radio edit|explicit).*$',
      caseSensitive: false,
    ),
    '',
  );
  final trimmed = normalizeYoutubeSearchText(core);
  return trimmed.isNotEmpty ? trimmed : normalizeYoutubeSearchText(rawTitle);
}

String extractYoutubePrimaryArtist(String rawArtist) {
  final clean = normalizeYoutubeSearchText(rawArtist);
  if (clean.isEmpty) return '';
  return clean
      .split(RegExp(r'[,;&/]|feat\.?|ft\.?', caseSensitive: false))
      .first
      .trim();
}

/// Extracts video candidates from YouTube's Innertube `/youtubei/v1/search` JSON.
List<YoutubeSearchMatch> parseYoutubeInnertubeSearchResults(
  Map<String, dynamic> root,
) {
  final matches = <YoutubeSearchMatch>[];
  final seenIds = <String>{};

  void walk(dynamic node) {
    if (matches.length >= 12) return;
    if (node is Map<String, dynamic>) {
      final vr = node['videoRenderer'];
      if (vr is Map<String, dynamic>) {
        final videoId = (vr['videoId'] as String?)?.trim() ?? '';
        if (videoId.length == 11 && seenIds.add(videoId)) {
          final isLive = isInnertubeLive(vr);
          if (!isLive) {
            final title = extractRunsText(vr['title']);
            final author =
                extractRunsText(vr['ownerText']) ??
                extractRunsText(vr['longBylineText']) ??
                'YouTube';
            final lengthText = (vr['lengthText'] is Map<String, dynamic>)
                ? (vr['lengthText']['simpleText'] as String?)
                : null;
            if (title != null && title.isNotEmpty) {
              matches.add(
                YoutubeSearchMatch(
                  url: 'https://www.youtube.com/watch?v=$videoId',
                  title: title,
                  author: author,
                  duration: parseClockDuration(lengthText),
                ),
              );
            }
          }
        }
        return;
      }
      for (final value in node.values) {
        walk(value);
      }
    } else if (node is List) {
      for (final item in node) {
        walk(item);
      }
    }
  }

  walk(root);
  return matches;
}

String? extractRunsText(dynamic node) {
  if (node is! Map<String, dynamic>) return null;
  final simple = node['simpleText'];
  if (simple is String && simple.trim().isNotEmpty) return simple.trim();
  final runs = node['runs'];
  if (runs is List) {
    final buf = StringBuffer();
    for (final r in runs) {
      if (r is Map<String, dynamic> && r['text'] is String) {
        buf.write(r['text']);
      }
    }
    final joined = buf.toString().trim();
    if (joined.isNotEmpty) return joined;
  }
  return null;
}

bool isInnertubeLive(Map<String, dynamic> vr) {
  final badges = vr['badges'];
  if (badges is List) {
    for (final b in badges) {
      if (b is Map<String, dynamic>) {
        final style = b['metadataBadgeRenderer']?['style'] as String? ?? '';
        if (style.contains('LIVE')) return true;
      }
    }
  }
  return vr['lengthText'] == null;
}

Duration? parseClockDuration(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  final parts = text.trim().split(':').map(int.tryParse).toList();
  if (parts.any((p) => p == null)) return null;
  if (parts.length == 2) {
    return Duration(minutes: parts[0]!, seconds: parts[1]!);
  }
  if (parts.length == 3) {
    return Duration(hours: parts[0]!, minutes: parts[1]!, seconds: parts[2]!);
  }
  return null;
}

YoutubeSearchMatch pickBestYoutubeSearchMatch(
  List<YoutubeSearchMatch> candidates, {
  required String cleanArtist,
  required String cleanTitle,
  String? coreTitle,
  Duration? expectedDuration,
}) {
  final titleLower = cleanTitle.toLowerCase();
  final coreLower = (coreTitle ?? cleanTitle).toLowerCase();
  final primaryArtist = extractYoutubePrimaryArtist(cleanArtist).toLowerCase();
  final coreWords = coreLower
      .split(RegExp(r'[^a-z0-9áéíóúüñ]+'))
      .where((w) => w.length >= 2)
      .toSet();
  final wantsRemix = titleLower.contains('remix');
  final wantsLive = titleLower.contains('live') || titleLower.contains('vivo');

  YoutubeSearchMatch best = candidates.first;
  int bestScore = -9999;

  for (final video in candidates) {
    int score = 0;
    final vTitle = video.title.toLowerCase();
    final vAuthor = video.author.toLowerCase();
    final dur = video.duration;

    // The length of the original is the best clue against extended mixes,
    // sped-up uploads and music videos with a long intro.
    if (dur != null && expectedDuration != null) {
      final off = (dur - expectedDuration).inSeconds.abs();
      if (off <= 3) {
        score += 30;
      } else if (off <= 10) {
        score += 18;
      } else if (off > 90) {
        score -= 45;
      } else if (off > 30) {
        score -= 20;
      }
    }

    if (dur != null && dur.inSeconds < 35) {
      score -= 40;
    } else if (dur != null && dur.inSeconds <= 600) {
      score += 10;
    }

    if (cleanTitle.isNotEmpty && vTitle.contains(titleLower)) {
      score += 35;
    } else if (coreLower.isNotEmpty && vTitle.contains(coreLower)) {
      score += 30;
    } else if (coreWords.isNotEmpty) {
      final matchedWords = coreWords.where((w) => vTitle.contains(w)).length;
      score += ((matchedWords / coreWords.length) * 24).round();
    }

    if (primaryArtist.isNotEmpty &&
        (vTitle.contains(primaryArtist) || vAuthor.contains(primaryArtist))) {
      score += 25;
    }

    if (vTitle.contains('official audio')) score += 22;
    if (vTitle.contains('official video') ||
        vTitle.contains('official music video')) {
      score += 16;
    }
    if (vAuthor.endsWith(' - topic')) score += 24;
    if (vTitle.contains('audio')) score += 8;
    if (vTitle.contains('lyrics') || vTitle.contains('letra')) score += 5;

    if (!wantsRemix && vTitle.contains('remix')) score -= 18;
    if (!wantsLive && (vTitle.contains('live') || vTitle.contains('en vivo'))) {
      score -= 14;
    }
    if (vTitle.contains('cover') ||
        vTitle.contains('karaoke') ||
        vTitle.contains('slowed') ||
        vTitle.contains('nightcore') ||
        vTitle.contains('reaction')) {
      score -= 25;
    }

    if (score > bestScore) {
      bestScore = score;
      best = video;
    }
  }

  return best;
}
