import 'package:youtube_explode_dart/youtube_explode_dart.dart' show VideoId;

import '../../music_player/data/models/vyro_audio_track.dart';
import '../data/datasources/youtube_extractor.dart';
import '../data/models/playlist_preview.dart';

/// The playable song behind a row of a shared list: its own video when it
/// comes from YouTube, otherwise the closest match found there. Null when
/// there is none.
Future<VyroAudioTrack?> resolvePlaylistItem(
  PlaylistTrackItem item,
  YoutubeExtractor youtube,
) async {
  var url = item.youtubeUrl ?? '';
  if (url.isEmpty) {
    final match = await youtube.searchTrackOnYoutube(
      item.artist,
      item.title,
      duration: item.duration,
    );
    url = match?.url ?? '';
  }
  final videoId = VideoId.parseVideoId(url);
  if (videoId == null) return null;
  return VyroAudioTrack(
    path: 'ytm://$videoId',
    videoId: videoId,
    title: item.title,
    artist: item.artist,
    durationMs: item.duration?.inMilliseconds ?? 0,
    thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
    isOnlineTrack: true,
  );
}
