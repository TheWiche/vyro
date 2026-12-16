import 'dart:convert';

import '../data/models/vyro_audio_track.dart';

/// What the listener likes, learned from what they do: a quick skip lowers an
/// artist, finishing a song or hearting it raises it. Used to rank autoplay
/// candidates; never blocks anything outright when there is little to choose
/// from. Lives on the device only.
class RadioTaste {
  RadioTaste([Map<String, double>? scores]) : _scores = {...?scores};

  final Map<String, double> _scores;

  /// Two quick skips (with a little decay in between) reach this.
  static const double dislikeAt = -1.8;
  static const double likeAt = 1.5;
  static const double _min = -4.0;
  static const double _max = 6.0;
  static const double _decay = 0.98;
  static const int _maxArtists = 200;

  static String keyOf(String artist) => artist.trim().toLowerCase();

  double scoreOf(String artist) => _scores[keyOf(artist)] ?? 0.0;

  bool get isEmpty => _scores.isEmpty;

  void recordSkip(String artist) => _bump(artist, -1.0);
  void recordListen(String artist) => _bump(artist, 0.5);
  void recordFavorite(String artist) => _bump(artist, 2.0);

  void _bump(String artist, double delta) {
    final key = keyOf(artist);
    if (key.isEmpty) return;
    // Old opinions fade a little with every new one.
    _scores.updateAll((_, v) => v * _decay);
    _scores.removeWhere((_, v) => v.abs() < 0.15);
    _scores[key] = ((_scores[key] ?? 0.0) + delta).clamp(_min, _max);
    if (_scores.length > _maxArtists) {
      final weakest = _scores.entries.toList()
        ..sort((a, b) => a.value.abs().compareTo(b.value.abs()));
      for (final e in weakest.take(_scores.length - _maxArtists)) {
        _scores.remove(e.key);
      }
    }
  }

  /// Drops songs by clearly disliked artists (only while enough remain) and
  /// moves liked artists forward and disliked ones back. Otherwise keeps order.
  List<VyroAudioTrack> rank(
    List<VyroAudioTrack> tracks, {
    int keepAtLeast = 5,
  }) {
    if (_scores.isEmpty || tracks.length < 2) return tracks;
    var pool = tracks;
    final kept = tracks
        .where((t) => scoreOf(t.displayArtist) > dislikeAt)
        .toList();
    if (kept.length >= keepAtLeast) pool = kept;
    int bucket(VyroAudioTrack t) {
      final s = scoreOf(t.displayArtist);
      if (s >= likeAt) return 0;
      if (s <= -1.0) return 2;
      return 1;
    }

    final indexed = [for (var i = 0; i < pool.length; i++) (i, pool[i])];
    indexed.sort((a, b) {
      final byBucket = bucket(a.$2).compareTo(bucket(b.$2));
      return byBucket != 0 ? byBucket : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  String toJsonString() => jsonEncode(_scores);

  static RadioTaste fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return RadioTaste();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return RadioTaste();
      return RadioTaste({
        for (final e in decoded.entries)
          if (e.key is String && e.value is num)
            e.key as String: (e.value as num).toDouble(),
      });
    } catch (_) {
      return RadioTaste();
    }
  }
}
