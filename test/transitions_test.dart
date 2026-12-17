import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor/youtube_playback_resolver.dart';
import 'package:vyro/features/music_player/data/datasources/gapless_player_support.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';

import 'support/vyro_test_fakes.dart';

class _Player extends VyroFakePlayerService implements VyroLoudnessPlayer {
  final gains = <String, double>{};
  final normalizeCalls = <bool>[];

  @override
  Future<void> setStreamGain(String videoId, double gain) async {
    gains[videoId] = gain;
  }

  @override
  Future<void> setNormalizeVolume(bool enabled) async {
    normalizeCalls.add(enabled);
  }
}

VyroAudioTrack _track(String id) => VyroAudioTrack(
  path: 'ytm://$id',
  videoId: id,
  title: id,
  isOnlineTrack: true,
);

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    await SettingsService.instance.setAutoplayEnabled(false);
  });

  late _Player player;

  MusicPlayerCubit build() {
    player = _Player();
    return MusicPlayerCubit(
      playerService: player,
      preloadDelay: Duration.zero,
      ytMusicService: YtMusicService(
        client: MockClient((_) async => http.Response('{}', 200)),
      ),
      streamResolver: (vid, _) async => PlaybackStreamInfo(
        videoId: vid,
        streamUrl: 'https://cdn.example.com/$vid',
        userAgent: 'ua',
        loudnessDb: vid == 'loud' ? 6.0 : -2.0,
      ),
    );
  }

  test('loud songs are turned down, quiet ones are left alone', () {
    expect(volumeGainFor(6), closeTo(0.501, 0.001));
    expect(volumeGainFor(0), 1.0);
    expect(volumeGainFor(-4), 1.0);
    expect(volumeGainFor(null), 1.0);
    expect(volumeGainFor(60), 0.1);
  });

  test('the engine learns each song level, current and next', () async {
    final cubit = build();
    final a = _track('loud');
    final b = _track('soft');
    await cubit.playTrack(a, queue: [a, b]);
    await _settle();

    expect(player.gains['loud'], closeTo(0.501, 0.001));
    expect(player.gains['soft'], 1.0);
    await cubit.close();
  });

  test('levelling can be switched off and stays off', () async {
    final cubit = build();
    await cubit.setNormalizeVolume(false);

    expect(player.normalizeCalls.last, isFalse);
    expect(SettingsService.instance.getNormalizeVolume(), isFalse);
    await cubit.close();
  });

  test('changing the fade queues the next song again', () async {
    final cubit = build();
    final a = _track('a');
    final b = _track('b');
    await cubit.playTrack(a, queue: [a, b]);
    await _settle();
    final before = player.preloadCalls.length;
    expect(before, 1);

    await cubit.setCrossfadeSeconds(9);
    await _settle();

    expect(player.preloadCalls.length, 2);
    await cubit.close();
  });

  test('YouTube loudness is read from the chosen audio format', () async {
    addTearDown(YoutubePlaybackResolver.resetSession);
    YoutubePlaybackResolver.debugClient = MockClient((request) async {
      if (request.url.path.endsWith('visitor_id')) {
        return http.Response('{}', 200);
      }
      return http.Response(
        jsonEncode({
          'playabilityStatus': {'status': 'OK'},
          'streamingData': {
            'adaptiveFormats': [
              {
                'itag': 140,
                'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                'bitrate': 130000,
                'contentLength': '1000',
                'loudnessDb': 5.71,
                'url': 'https://cdn.example.com/a?itag=140',
              },
            ],
          },
        }),
        200,
      );
    });

    final info = await YoutubePlaybackResolver.resolveAndCache(
      'ddddddddddd',
      StreamingAudioQuality.auto,
      (_, {requireMuxed = false}) => throw StateError('no fallback'),
    );

    expect(info.loudnessDb, 5.71);
  });
}
