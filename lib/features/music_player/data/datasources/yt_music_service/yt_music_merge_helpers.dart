import '../../models/vyro_audio_track.dart';
import 'yt_music_models.dart';

List<YtMusicCollectionItem> appendUniqueYtMusicCollections(
  List<YtMusicCollectionItem> base,
  List<YtMusicCollectionItem> extra,
) {
  final seen = <String>{};
  final out = <YtMusicCollectionItem>[];
  for (final c in base) {
    if (seen.add(c.browseId)) out.add(c);
  }
  for (final c in extra) {
    if (seen.add(c.browseId)) out.add(c);
  }
  return out;
}

List<VyroAudioTrack> appendUniqueYtMusicTracks(
  List<VyroAudioTrack> base,
  List<VyroAudioTrack> extra,
) {
  final seen = <String>{};
  final out = <VyroAudioTrack>[];
  for (final t in base) {
    if (seen.add(t.effectiveVideoId ?? t.path)) {
      out.add(t);
    }
  }
  for (final t in extra) {
    if (seen.add(t.effectiveVideoId ?? t.path)) {
      out.add(t);
    }
  }
  return out;
}

List<VyroAudioTrack> mergeUniqueYtMusicTracks(
  List<List<VyroAudioTrack>> groups,
) {
  final seen = <String>{};
  final out = <VyroAudioTrack>[];
  final maxLen = groups.fold<int>(
    0,
    (prev, g) => g.length > prev ? g.length : prev,
  );
  for (int i = 0; i < maxLen; i++) {
    for (final g in groups) {
      if (i >= g.length) continue;
      final t = g[i];
      final key = t.effectiveVideoId ?? t.path;
      if (seen.add(key)) {
        out.add(t);
      }
    }
  }
  return out;
}
