import '../data/models/vyro_audio_track.dart';

/// Pure matching / ranking logic for the unified (local + online) music
/// search. No Flutter, no I/O: everything here is synchronous and testable.

/// Max rows shown per local section before the "Ver todo" affordance.
const int kLocalSectionCap = 5;

const Map<String, String> _foldGroups = {
  'a': 'áàäâãåā',
  'e': 'éèëêē',
  'i': 'íìïîī',
  'o': 'óòöôõō',
  'u': 'úùüûū',
  'n': 'ñ',
  'c': 'ç',
  'y': 'ýÿ',
};

final Map<int, String> _foldMap = {
  for (final e in _foldGroups.entries)
    for (final unit in e.value.codeUnits) unit: e.key,
};

/// Lower-cases [input] and folds Spanish/Latin accents (á->a, ñ->n, ü->u...)
/// so that "Canción" matches "cancion". Also collapses whitespace.
String foldSearchText(String input) {
  if (input.isEmpty) return '';
  final lower = input.toLowerCase();
  final buf = StringBuffer();
  var lastWasSpace = true;
  for (final unit in lower.codeUnits) {
    final mapped = _foldMap[unit];
    if (mapped != null) {
      buf.write(mapped);
      lastWasSpace = false;
      continue;
    }
    final isSpace =
        unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0xA0;
    if (isSpace) {
      if (!lastWasSpace) buf.write(' ');
      lastWasSpace = true;
    } else {
      buf.writeCharCode(unit);
      lastWasSpace = false;
    }
  }
  return buf.toString().trimRight();
}

/// How well a track matches; lower index = better.
enum UnifiedMatchKind { exact, prefix, wordPrefix, substring, allTokens }

/// Scores [track] against an already folded [foldedQuery].
/// Returns null when it does not match. Lower score is better.
/// Fields are weighted title > artist > album.
int? scoreTrackMatch(String foldedQuery, VyroAudioTrack track) {
  if (foldedQuery.isEmpty) return null;
  final fields = <String>[
    foldSearchText(track.title),
    foldSearchText(track.artist ?? ''),
    foldSearchText(track.album ?? ''),
  ];
  int? best;
  for (var f = 0; f < fields.length; f++) {
    final kind = _fieldKind(foldedQuery, fields[f]);
    if (kind == null) continue;
    final score = kind.index * 10 + f;
    if (best == null || score < best) best = score;
  }
  if (best != null) return best;

  // Multi-word query spread over several fields ("gasolina daddy yankee").
  final tokens = foldedQuery.split(' ').where((t) => t.isNotEmpty).toList();
  if (tokens.length > 1) {
    final haystack = fields.join(' ');
    if (tokens.every(haystack.contains)) {
      return UnifiedMatchKind.allTokens.index * 10;
    }
  }
  return null;
}

UnifiedMatchKind? _fieldKind(String q, String field) {
  if (field.isEmpty) return null;
  if (field == q) return UnifiedMatchKind.exact;
  if (field.startsWith(q)) return UnifiedMatchKind.prefix;
  if (!field.contains(q)) return null;
  if (field.contains(' $q')) return UnifiedMatchKind.wordPrefix;
  return UnifiedMatchKind.substring;
}

/// Ranked local matches, split by origin.
class UnifiedLocalResults {
  /// Matches in the saved / offline library, best first.
  final List<VyroAudioTrack> library;

  /// Matches in the current queue that are not already in [library].
  final List<VyroAudioTrack> queue;

  const UnifiedLocalResults({this.library = const [], this.queue = const []});

  static const UnifiedLocalResults empty = UnifiedLocalResults();

  bool get isEmpty => library.isEmpty && queue.isEmpty;
  bool get isNotEmpty => !isEmpty;
  int get total => library.length + queue.length;
}

List<VyroAudioTrack> _rank(String folded, Iterable<VyroAudioTrack> tracks) {
  final scored = <({int score, int order, VyroAudioTrack track})>[];
  var order = 0;
  for (final t in tracks) {
    final s = scoreTrackMatch(folded, t);
    if (s != null) scored.add((score: s, order: order, track: t));
    order++;
  }
  scored.sort((a, b) {
    final c = a.score.compareTo(b.score);
    return c != 0 ? c : a.order.compareTo(b.order);
  });
  return [for (final s in scored) s.track];
}

/// Searches [library] and [queue] for [query] (accent/case-insensitive).
/// Tracks present in both lists (same path) only appear under [library].
UnifiedLocalResults searchLocal({
  required String query,
  required List<VyroAudioTrack> library,
  required List<VyroAudioTrack> queue,
}) {
  final folded = foldSearchText(query);
  if (folded.isEmpty) return UnifiedLocalResults.empty;

  final seen = <String>{};
  final uniqueLibrary = <VyroAudioTrack>[
    for (final t in library)
      if (seen.add(t.path)) t,
  ];
  final uniqueQueue = <VyroAudioTrack>[
    for (final t in queue)
      if (seen.add(t.path)) t,
  ];
  return UnifiedLocalResults(
    library: _rank(folded, uniqueLibrary),
    queue: _rank(folded, uniqueQueue),
  );
}

/// Remembers the last [searchLocal] call so rebuilds (for example while
/// online results stream in) do not re-scan the whole library.
class UnifiedSearchCache {
  String? _query;
  List<VyroAudioTrack>? _library;
  List<VyroAudioTrack>? _queue;
  UnifiedLocalResults _results = UnifiedLocalResults.empty;

  UnifiedLocalResults resolve({
    required String query,
    required List<VyroAudioTrack> library,
    required List<VyroAudioTrack> queue,
  }) {
    if (_query == query &&
        identical(_library, library) &&
        identical(_queue, queue)) {
      return _results;
    }
    _query = query;
    _library = library;
    _queue = queue;
    return _results = searchLocal(query: query, library: library, queue: queue);
  }
}
