import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor/youtube_playback_resolver.dart';
import 'package:vyro/features/music_player/data/datasources/gapless_player_support.dart';
import 'package:vyro/features/music_player/data/datasources/vyro_audio_player_service.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';

import 'support/vyro_test_fakes.dart';

/// Records the URL every stream was opened with.
class _Player extends VyroFakePlayerService {
  final urls = <String?>[];
  final seeks = <Duration>[];
  final states = StreamController<NativePlayerStateEvent>.broadcast();

  @override
  Stream<NativePlayerStateEvent> get stateStream => states.stream;

  @override
  Future<NativePlayerStateEvent> seekTo(Duration position) async {
    seeks.add(position);
    return NativePlayerStateEvent(position: position, isPlaying: true);
  }

  @override
  Future<NativePlayerStateEvent> playStream({
    required String videoId,
    String? streamUrl,
    String? userAgent,
    String? title,
    String? artist,
    String? album,
    String? thumbnailUrl,
    int durationMs = 0,
  }) async {
    urls.add(streamUrl);
    return NativePlayerStateEvent(path: 'ytm://$videoId', isPlaying: true);
  }
}

VyroAudioTrack _track(String id, {bool flaggedOffline = false}) =>
    VyroAudioTrack(
      path: 'ytm://$id',
      videoId: id,
      title: id,
      isOnlineTrack: true,
      isCachedOffline: flaggedOffline,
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
  var resolves = 0;
  var expire = '';

  MusicPlayerCubit build({bool fail = false, int failFirst = 0}) {
    player = _Player();
    resolves = 0;
    return MusicPlayerCubit(
      playerService: player,
      ytMusicService: YtMusicService(
        client: MockClient((_) async => http.Response('{}', 200)),
      ),
      streamResolver: (vid, _) async {
        resolves++;
        if (fail || resolves <= failFirst) {
          throw http.ClientException('Connection closed');
        }
        return PlaybackStreamInfo(
          videoId: vid,
          streamUrl: 'https://cdn.example.com/$vid?n=$resolves$expire',
          userAgent: 'ua',
        );
      },
    );
  }

  test('a song played only for a moment is not treated as cached', () async {
    expire = '';
    final cubit = build();
    final a = _track('a');
    await cubit.playTrack(a, queue: [a]);
    await cubit.playTrack(a, queue: [a]);

    expect(player.urls, everyElement(isNotNull));
    await cubit.close();
  });

  test('an expired URL is not reused later in the session', () async {
    final soon = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 30;
    expire = '&expire=$soon';
    final cubit = build();
    final a = _track('a');
    await cubit.playTrack(a, queue: [a]);
    await cubit.playTrack(a, queue: [a]);

    expect(resolves, 2);
    await cubit.close();
  });

  test('a saved-as-offline song that is not cached still self-heals', () async {
    expire = '';
    final cubit = build();
    final a = _track('a', flaggedOffline: true);
    await cubit.playTrack(a, queue: [a]);
    final before = player.urls.length;

    player.emitError('Source error');
    await _settle();

    expect(player.urls.length, before + 1);
    expect(player.urls.last, isNotNull);
    expect(cubit.state.errorMessage, isNull);
    await cubit.close();
  });

  test('a stream that breaks halfway carries on from the same point', () async {
    expire = '';
    final cubit = build();
    final a = _track('a');
    await cubit.playTrack(a, queue: [a]);
    player.states.add(
      const NativePlayerStateEvent(
        path: 'ytm://a',
        isPlaying: true,
        position: Duration(seconds: 48),
        duration: Duration(minutes: 3),
      ),
    );
    await _settle();

    player.emitError('Source error');
    await _settle();

    expect(player.urls.length, 2);
    expect(player.seeks, [const Duration(seconds: 48)]);
    await cubit.close();
  });

  test('a connection dropped while resolving is retried by itself', () async {
    expire = '';
    final cubit = build(failFirst: 1);
    final a = _track('a');
    await cubit.playTrack(a, queue: [a]);
    await _settle();

    expect(resolves, 2);
    expect(cubit.state.errorMessage, isNull);
    expect(cubit.state.isPlaying, isTrue);
    await cubit.close();
  });

  test('after two retries the person gets a plain sentence', () async {
    expire = '';
    final cubit = build(fail: true);
    final a = _track('a');
    await cubit.playTrack(a, queue: [a]);
    await _settle();

    expect(resolves, 3);
    expect(cubit.state.errorMessage, isNot(contains('Exception')));
    expect(cubit.state.isPlaying, isFalse);
    await cubit.close();
  });

  test('engine errors are turned into something readable', () {
    expect(
      friendlyPlayerError('Source error [ERROR_CODE_IO_BAD_HTTP_STATUS 403]'),
      'El enlace de esta canción venció. Prueba de nuevo.',
    );
    expect(
      friendlyPlayerError('Source error'),
      'No se pudo abrir esta canción. Inténtalo de nuevo.',
    );
  });

  group('playback resolver', () {
    tearDown(YoutubePlaybackResolver.resetSession);

    test('asks YouTube once per song with the VisionOS client', () async {
      final requests = <String>[];
      YoutubePlaybackResolver.debugClient = MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('visitor_id')) {
          return http.Response(
            jsonEncode({
              'responseContext': {'visitorData': 'VD'},
            }),
            200,
          );
        }
        final client =
            (jsonDecode(request.body) as Map)['context']['client'] as Map;
        expect(client['clientName'], 'VISIONOS');
        expect(client['visitorData'], 'VD');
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
                  'url': 'https://cdn.example.com/a?itag=140',
                },
              ],
            },
          }),
          200,
        );
      });

      for (final id in ['aaaaaaaaaaa', 'bbbbbbbbbbb']) {
        final info = await YoutubePlaybackResolver.resolveAndCache(
          id,
          StreamingAudioQuality.auto,
          (_, {requireMuxed = false}) => throw StateError('no fallback'),
        );
        expect(info.streamUrl, contains('itag=140'));
        expect(info.userAgent, contains('visionos'));
      }

      expect(requests.where((p) => p.endsWith('visitor_id')).length, 1);
      expect(requests.where((p) => p.endsWith('player')).length, 2);
    });

    test('a children video refused by VisionOS is asked as YouTube Kids', () async {
      final asked = <String>[];
      YoutubePlaybackResolver.debugClient = MockClient((request) async {
        if (request.url.path.endsWith('visitor_id')) {
          return http.Response('{}', 200);
        }
        final client =
            (jsonDecode(request.body) as Map)['context']['client'] as Map;
        asked.add(client['clientName'] as String);
        if (client['clientName'] == 'VISIONOS') {
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'UNPLAYABLE'},
            }),
            200,
          );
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
                  'url': 'https://cdn.example.com/k?itag=140',
                },
              ],
            },
          }),
          200,
        );
      });

      final info = await YoutubePlaybackResolver.resolveAndCache(
        'ccccccccccc',
        StreamingAudioQuality.auto,
        (_, {requireMuxed = false}) => throw StateError('no fallback'),
      );

      expect(asked, ['VISIONOS', 'ANDROID_KIDS']);
      expect(info.userAgent, contains('youtube.kids'));
    });
  });
}
