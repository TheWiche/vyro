import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/domain/radio_taste.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';

import 'support/vyro_test_fakes.dart';

VyroAudioTrack _t(String id, String artist) => VyroAudioTrack(
  path: 'ytm://$id',
  videoId: id,
  title: 'Song $id',
  artist: artist,
  isOnlineTrack: true,
);

void main() {
  group('RadioTaste', () {
    test('one skip is a nudge, two quick skips mark an artist as disliked', () {
      final taste = RadioTaste();
      taste.recordSkip('Artist A');
      expect(taste.scoreOf('artist a'), lessThan(0));
      expect(taste.scoreOf('Artist A'), greaterThan(RadioTaste.dislikeAt));
      taste.recordSkip('Artist A');
      expect(
        taste.scoreOf('Artist A'),
        lessThanOrEqualTo(RadioTaste.dislikeAt),
      );
    });

    test('rank drops disliked artists, promotes liked ones, keeps order', () {
      final taste = RadioTaste()
        ..recordSkip('Bad')
        ..recordSkip('Bad')
        ..recordFavorite('Loved');
      final ranked = taste.rank([
        _t('1', 'Neutral 1'),
        _t('2', 'Bad'),
        _t('3', 'Loved'),
        _t('4', 'Neutral 2'),
        _t('5', 'Neutral 3'),
        _t('6', 'Neutral 4'),
        _t('7', 'Neutral 5'),
      ]);
      expect(ranked.map((t) => t.videoId), ['3', '1', '4', '5', '6', '7']);
    });

    test('never empties a short list: disliked stay when little remains', () {
      final taste = RadioTaste()
        ..recordSkip('Bad')
        ..recordSkip('Bad');
      final ranked = taste.rank([_t('1', 'Bad'), _t('2', 'Bad')]);
      expect(ranked, hasLength(2));
    });

    test('survives a save/load round trip and ignores garbage', () {
      final taste = RadioTaste()..recordFavorite('Loved');
      final back = RadioTaste.fromJsonString(taste.toJsonString());
      expect(back.scoreOf('Loved'), taste.scoreOf('Loved'));
      expect(RadioTaste.fromJsonString('not json').isEmpty, isTrue);
      expect(RadioTaste.fromJsonString(null).isEmpty, isTrue);
    });
  });

  group('MusicPlayerCubit learns from skips and favourites', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SettingsService.instance.initialize();
    });

    MusicPlayerCubit build() => MusicPlayerCubit(
      playerService: VyroFakePlayerService(),
      ytMusicService: YtMusicService(
        client: MockClient((_) async => http.Response('{}', 200)),
      ),
      streamResolver: (vid, _) async => PlaybackStreamInfo(
        videoId: vid,
        streamUrl: 'https://cdn.example.com/$vid.m4a',
        userAgent: 'UA',
      ),
    );

    test('skipping a song right away lowers its artist', () async {
      final cubit = build();
      final queue = [_t('a1', 'Artist A'), _t('b1', 'Artist B')];
      await cubit.playTrack(queue.first, queue: queue);
      await cubit.nextTrack();
      expect(cubit.radioTasteScore('Artist A'), lessThan(0));
      expect(cubit.radioTasteScore('Artist B'), 0);
      await cubit.close();
    });

    test('hearting a streamed song raises its artist', () async {
      final cubit = build();
      final queue = [_t('a1', 'Artist A')];
      await cubit.playTrack(queue.first, queue: queue);
      await cubit.toggleFavorite(queue.first.path);
      expect(cubit.radioTasteScore('Artist A'), greaterThan(0));
      await cubit.close();
    });
  });
}
