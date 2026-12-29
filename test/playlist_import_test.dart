import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor/youtube_search_helpers.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';

import 'support/vyro_test_fakes.dart';

VyroAudioTrack _t(String id) => VyroAudioTrack(
  path: 'ytm://$id',
  videoId: id,
  title: id,
  isOnlineTrack: true,
);

/// Finds [id] after [ms], so songs resolve out of order.
Future<VyroAudioTrack?> Function() _song(String? id, [int ms = 0]) => () async {
  await Future<void>.delayed(Duration(milliseconds: ms));
  return id == null ? null : _t(id);
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MusicPlayerCubit cubit;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    cubit = MusicPlayerCubit(playerService: VyroFakePlayerService());
  });

  tearDown(() => cubit.close());

  List<String> songs(String id) => cubit.state.localPlaylists
      .firstWhere((p) => p.id == id)
      .tracks
      .map((t) => t.videoId!)
      .toList();

  test('keeps the order of the original list and counts the missing', () async {
    final result = await cubit.importPlaylist(
      name: 'Ruta',
      sourceUrl: 'https://open.spotify.com/playlist/1',
      songs: [_song('a', 30), _song(null), _song('c', 5), _song('d')],
    );

    expect(songs(result.playlistId), ['a', 'c', 'd']);
    expect(result.found, 3);
    expect(result.missing, 1);
    final saved = SettingsService.instance.getLocalPlaylists().single;
    expect(VyroLocalPlaylist.fromJsonMap(saved).sourceUrl, isNotNull);
  });

  test('importing the same link again only adds what is new', () async {
    const url = 'https://open.spotify.com/playlist/1';
    final first = await cubit.importPlaylist(
      name: 'Ruta',
      sourceUrl: url,
      songs: [_song('a'), _song('b')],
    );
    final again = await cubit.importPlaylist(
      name: 'Ruta',
      sourceUrl: url,
      songs: [_song('a'), _song('b'), _song('c')],
    );

    expect(again.playlistId, first.playlistId);
    expect(cubit.state.localPlaylists, hasLength(1));
    expect(songs(first.playlistId), ['a', 'b', 'c']);
  });

  test('a list with nothing found is not left empty', () async {
    await cubit.importPlaylist(
      name: 'Ruta',
      sourceUrl: 'https://open.spotify.com/playlist/2',
      songs: [_song(null), () async => throw Exception('offline')],
    );

    expect(cubit.state.localPlaylists, isEmpty);
  });

  test('the length of the original picks the right upload', () {
    YoutubeSearchMatch match(String id, int seconds) => YoutubeSearchMatch(
      url: 'https://www.youtube.com/watch?v=$id',
      title: 'Artist - Song (Official Video)',
      author: 'Artist',
      duration: Duration(seconds: seconds),
    );
    final best = pickBestYoutubeSearchMatch(
      [match('longvideo00', 330), match('rightsong00', 201)],
      cleanArtist: 'Artist',
      cleanTitle: 'Song',
      expectedDuration: const Duration(seconds: 200),
    );

    expect(best.url, endsWith('rightsong00'));
  });
}
