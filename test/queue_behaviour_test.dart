import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';

import 'support/vyro_test_fakes.dart';

VyroAudioTrack _t(String id) => VyroAudioTrack(
  path: 'ytm://$id',
  videoId: id,
  title: id,
  artist: 'artist $id',
  isOnlineTrack: true,
);

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MusicPlayerCubit cubit;
  late VyroFakePlayerService player;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    await SettingsService.instance.setAutoplayEnabled(false);
    player = VyroFakePlayerService();
    cubit = MusicPlayerCubit(
      playerService: player,
      ytMusicService: YtMusicService(
        client: MockClient((_) async => http.Response(jsonEncode({}), 200)),
      ),
      streamResolver: (vid, _) async => PlaybackStreamInfo(
        videoId: vid,
        streamUrl: 'https://cdn.example.com/$vid',
        userAgent: 'ua',
      ),
    );
  });

  tearDown(() => cubit.close());

  List<String> ids() => cubit.state.queue.map((t) => t.videoId!).toList();
  String current() => cubit.state.currentTrack!.videoId!;

  Future<void> playList(List<String> list, {int at = 0, String? name}) async {
    final tracks = list.map(_t).toList();
    await cubit.playTrack(tracks[at], queue: tracks, contextName: name);
    await _settle();
  }

  test('added songs play next, in the order they were added', () async {
    await playList(['a', 'b', 'c']);
    cubit.addToQueue(_t('x'));
    cubit.addToQueue(_t('y'));
    expect(ids(), ['a', 'x', 'y', 'b', 'c']);
    cubit.playNextInQueue(_t('z'));
    expect(ids(), ['a', 'z', 'x', 'y', 'b', 'c']);
  });

  test('a new list keeps the songs still waiting in the queue', () async {
    await playList(['a', 'b'], name: 'Primera');
    cubit.addToQueue(_t('x'));

    await playList(['m', 'n'], name: 'Segunda');

    expect(ids(), ['m', 'x', 'n']);
    expect(cubit.state.contextName, 'Segunda');
  });

  test('a queued song that already played is not carried over', () async {
    await playList(['a', 'b']);
    cubit.addToQueue(_t('x'));
    await cubit.nextTrack();
    expect(current(), 'x');
    expect(cubit.state.queuedPaths, isEmpty);

    await playList(['m', 'n']);

    expect(ids(), ['m', 'n']);
  });

  test('searching a song does not throw the queue away', () async {
    await playList(['a', 'b', 'c'], at: 1);
    cubit.addToQueue(_t('x'));

    await cubit.playFromSearch(_t('s'), searchResults: [_t('s'), _t('other')]);
    await _settle();

    expect(current(), 's');
    expect(ids(), ['a', 'b', 's', 'x', 'c']);
  });

  test('jumping ahead leaves the queued songs next', () async {
    await playList(['a', 'b', 'c', 'd']);
    cubit.addToQueue(_t('x'));

    await cubit.playQueueIndex(ids().indexOf('c'));

    expect(current(), 'c');
    expect(ids(), ['a', 'b', 'c', 'x', 'd']);
  });

  test('shuffle does not skip the queued songs', () async {
    await playList(['a', 'b', 'c', 'd', 'e']);
    cubit.toggleShuffle();
    cubit.addToQueue(_t('x'));

    await cubit.nextTrack();

    expect(current(), 'x');
  });

  test('clearing the queue leaves the list alone', () async {
    await playList(['a', 'b']);
    cubit.addToQueue(_t('x'));
    cubit.addToQueue(_t('y'));

    cubit.clearUserQueue();

    expect(ids(), ['a', 'b']);
    expect(current(), 'a');
  });

  test('previous on the first song does not jump to the end', () async {
    await playList(['a', 'b', 'c']);
    await cubit.previousTrack();
    expect(current(), 'a');
  });

  test('a song saved to the list being played joins it', () async {
    final list = await cubit.createLocalPlaylist(
      'Viaje',
      initialTracks: [_t('a'), _t('b')],
    );
    await cubit.playTrack(
      list.tracks.first,
      queue: list.tracks,
      contextId: list.id,
      contextName: list.name,
    );
    await _settle();

    await cubit.addTrackToLocalPlaylist(list.id, _t('n'));

    expect(ids(), ['a', 'b', 'n']);
    expect(current(), 'a');
  });
}
