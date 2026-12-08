import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/music_player/data/datasources/vyro_audio_player_service.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';

class _RadioFakePlayerService implements VyroAudioPlayerService {
  final _stateController = StreamController<NativePlayerStateEvent>.broadcast();
  final _remoteController = StreamController<String>.broadcast();
  final _errorController = StreamController<String>.broadcast();
  final Set<String> _cachedIds = <String>{};

  @override
  Stream<NativePlayerStateEvent> get stateStream => _stateController.stream;
  @override
  Stream<String> get remoteCommandStream => _remoteController.stream;
  @override
  Stream<String> get errorStream => _errorController.stream;

  void emitCompleted(String path) {
    _stateController.add(
      NativePlayerStateEvent(
        path: path,
        isPlaying: false,
        isBuffering: false,
        completed: true,
        position: const Duration(minutes: 3),
        duration: const Duration(minutes: 3),
      ),
    );
  }

  @override
  Future<NativePlayerStateEvent> playFile(
    String path, {
    String? title,
    String? artist,
    String? album,
    String? artworkPath,
    int durationMs = 0,
  }) async {
    return NativePlayerStateEvent(
      path: path,
      isPlaying: true,
      duration: Duration(milliseconds: durationMs),
    );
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
    if (streamUrl != null && streamUrl.isNotEmpty) {
      _cachedIds.add(videoId);
    }
    final ev = NativePlayerStateEvent(
      path: 'ytm://$videoId',
      isPlaying: true,
      isBuffering: false,
      duration: Duration(milliseconds: durationMs > 0 ? durationMs : 180000),
    );
    _stateController.add(ev);
    return ev;
  }

  @override
  Future<List<String>> getCachedVideoIds() async => _cachedIds.toList();
  @override
  Future<MusicCacheStats> getMusicCacheStats() async =>
      MusicCacheStats(sizeBytes: 0, limitMb: 500, count: _cachedIds.length);
  @override
  Future<void> setMusicCacheLimitMb(int limitMb) async {}
  @override
  Future<void> clearMusicCache() async => _cachedIds.clear();
  @override
  Future<void> prefetchStream({
    required String videoId,
    required String streamUrl,
    String? userAgent,
    int maxBytes = 196608,
  }) async {}
  @override
  Future<NativePlayerStateEvent> pause() async =>
      const NativePlayerStateEvent(isPlaying: false);
  @override
  Future<NativePlayerStateEvent> resume() async =>
      const NativePlayerStateEvent(isPlaying: true);
  @override
  Future<NativePlayerStateEvent> seekTo(Duration position) async =>
      NativePlayerStateEvent(position: position, isPlaying: true);
  @override
  Future<NativePlayerStateEvent> stop() async => const NativePlayerStateEvent();
  @override
  Future<List<VyroAudioTrack>> scanDirectories(List<String> directories) async =>
      const [];
  @override
  Future<VyroAudioTrack?> readMetadata(String path) async => null;
  @override
  Future<EqualizerHardwareInfo> getEqualizerInfo() async =>
      const EqualizerHardwareInfo();
  @override
  Future<EqualizerHardwareInfo> setEqualizerEnabled(bool enabled) async =>
      EqualizerHardwareInfo(enabled: enabled);
  @override
  Future<EqualizerHardwareInfo> setEqualizerBand(int band, int levelMb) async =>
      const EqualizerHardwareInfo();
  @override
  Future<EqualizerHardwareInfo> setAllEqualizerBands(List<int> levelsMb) async =>
      EqualizerHardwareInfo(bandLevelsMb: levelsMb);
  @override
  Future<EqualizerHardwareInfo> setBassBoost(int strength) async =>
      EqualizerHardwareInfo(bassStrength: strength);
  @override
  Future<EqualizerHardwareInfo> setVirtualizer(int strength) async =>
      EqualizerHardwareInfo(virtualizerStrength: strength);
  @override
  Future<EqualizerHardwareInfo> setLoudnessGain(int gainMb) async =>
      EqualizerHardwareInfo(loudnessGainMb: gainMb);
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
  @override
  void dispose() {
    _stateController.close();
    _remoteController.close();
    _errorController.close();
  }
}

Map<String, dynamic> _panelTrack(String videoId, String title, String artist) {
  return {
    'playlistPanelVideoRenderer': {
      'videoId': videoId,
      'title': {
        'runs': [
          {'text': title},
        ],
      },
      'shortBylineText': {
        'runs': [
          {'text': artist},
        ],
      },
      'lengthText': {
        'runs': [
          {'text': '3:15'},
        ],
      },
    },
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
  });

  group('YtMusicService RDAMVM Radio & Pagination', () {
    test('sends RDAMVM playlistId + wAEB params and parses continuation token',
        () async {
      final capturedBodies = <Map<String, dynamic>>[];
      final mockHttp = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        capturedBodies.add(body);
        if (body.containsKey('continuation')) {
          return http.Response(
            jsonEncode({
              'continuationContents': {
                'playlistPanelContinuation': {
                  'contents': [
                    _panelTrack('sim_3', 'Similar Three', 'Artist C'),
                  ],
                },
              },
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'contents': {
              'singleColumnMusicWatchNextResultsRenderer': {
                'tabbedRenderer': {
                  'watchNextTabbedResultsRenderer': {
                    'tabs': [
                      {
                        'tabRenderer': {
                          'content': {
                            'musicQueueRenderer': {
                              'content': {
                                'playlistPanelRenderer': {
                                  'contents': [
                                    _panelTrack('seed_1', 'Seed Song', 'Seed'),
                                    _panelTrack('sim_1', 'Similar One', 'Artist A'),
                                    _panelTrack('sim_2', 'Similar Two', 'Artist B'),
                                  ],
                                  'continuations': [
                                    {
                                      'nextRadioContinuationData': {
                                        'continuation': 'radio_cont_token_1',
                                      },
                                    },
                                  ],
                                },
                              },
                            },
                          },
                        },
                      },
                    ],
                  },
                },
              },
            },
          }),
          200,
        );
      });

      final service = YtMusicService(client: mockHttp);
      final page1 = await service.getUpNextRadioPage(videoId: 'seed_1');

      expect(capturedBodies.first['playlistId'], 'RDAMVMseed_1');
      expect(capturedBodies.first['enablePersistentPlaylistPanel'], isTrue);
      expect(capturedBodies.first['params'], 'wAEB');
      expect(page1.tracks.map((t) => t.videoId), ['sim_1', 'sim_2']);
      expect(page1.continuationToken, 'radio_cont_token_1');

      final page2 = await service.getUpNextRadioPage(
        continuationToken: page1.continuationToken,
      );
      expect(capturedBodies.last['continuation'], 'radio_cont_token_1');
      expect(page2.tracks.map((t) => t.videoId), ['sim_3']);
    });
  });

  group('MusicPlayerCubit Continuous Similar Radio', () {
    test('playFromSearch launches radio when enabled and full list when toggled off',
        () async {
      final requestedBodies = <Map<String, dynamic>>[];
      final mockHttp = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        requestedBodies.add(body);
        if (body.containsKey('continuation')) {
          return http.Response(
            jsonEncode({
              'contents': [
                _panelTrack('sim_next_1', 'Auto Next 1', 'Artist X'),
                _panelTrack('sim_next_2', 'Auto Next 2', 'Artist Y'),
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'contents': [
              _panelTrack('search_1', 'Chosen Song', 'Main Artist'),
              _panelTrack('sim_1', 'Similar Vibe 1', 'Similar A'),
              _panelTrack('sim_2', 'Similar Vibe 2', 'Similar B'),
            ],
            'continuations': [
              {
                'nextRadioContinuationData': {'continuation': 'cont_page_2'},
              },
            ],
          }),
          200,
        );
      });

      final fakePlayer = _RadioFakePlayerService();
      final ytService = YtMusicService(client: mockHttp);
      final cubit = MusicPlayerCubit(
        playerService: fakePlayer,
        ytMusicService: ytService,
        streamResolver: (vid, _) async => PlaybackStreamInfo(
          videoId: vid,
          streamUrl: 'https://cdn.example.com/$vid.m4a',
          userAgent: 'TestUA',
        ),
      );

      final searchResults = const [
        VyroAudioTrack(
          path: 'ytm://search_1',
          videoId: 'search_1',
          title: 'Chosen Song',
          artist: 'Main Artist',
          isOnlineTrack: true,
        ),
        VyroAudioTrack(
          path: 'ytm://search_2',
          videoId: 'search_2',
          title: 'Chosen Song (Remix)',
          artist: 'Main Artist',
          isOnlineTrack: true,
        ),
        VyroAudioTrack(
          path: 'ytm://search_3',
          videoId: 'search_3',
          title: 'Chosen Song (Live)',
          artist: 'Main Artist',
          isOnlineTrack: true,
        ),
      ];

      expect(cubit.state.autoRadioEnabled, isTrue);
      await cubit.playFromSearch(
        searchResults.first,
        searchResults: searchResults,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(
        cubit.state.queue.map((t) => t.effectiveVideoId).toList(),
        ['search_1', 'sim_1', 'sim_2'],
      );
      expect(cubit.state.queue.any((t) => t.videoId == 'search_2'), isFalse);

      // Advancing to penultimate track (index 1 -> remaining 1) auto-fetches continuation page
      await cubit.nextTrack();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        cubit.state.queue.map((t) => t.effectiveVideoId).toList(),
        ['search_1', 'sim_1', 'sim_2', 'sim_next_1', 'sim_next_2'],
      );

      // Toggling auto-radio OFF restores playing the full search results list
      await cubit.toggleAutoRadio();
      expect(cubit.state.autoRadioEnabled, isFalse);
      expect(SettingsService.instance.getAutoRadioSimilar(), isFalse);

      await cubit.playFromSearch(
        searchResults.first,
        searchResults: searchResults,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        cubit.state.queue.map((t) => t.effectiveVideoId).toList(),
        ['search_1', 'search_2', 'search_3'],
      );

      await cubit.close();
    });

    test('auto-loads more similar tracks cleanly when completing last song',
        () async {
      final mockHttp = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'contents': [
              _panelTrack('seed_end', 'Last Track', 'Artist'),
              _panelTrack('auto_cont_1', 'Endless Song', 'Artist 2'),
            ],
          }),
          200,
        );
      });

      final fakePlayer = _RadioFakePlayerService();
      final cubit = MusicPlayerCubit(
        playerService: fakePlayer,
        ytMusicService: YtMusicService(client: mockHttp),
        streamResolver: (vid, _) async => PlaybackStreamInfo(
          videoId: vid,
          streamUrl: 'https://cdn.example.com/$vid.m4a',
          userAgent: 'TestUA',
        ),
      );

      final track = const VyroAudioTrack(
        path: 'ytm://seed_end',
        videoId: 'seed_end',
        title: 'Last Track',
        isOnlineTrack: true,
      );

      await cubit.toggleAutoRadio(); // false
      await cubit.playTrack(track, queue: [track]);
      expect(cubit.state.queue.length, 1);

      await cubit.toggleAutoRadio(); // back to true
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        cubit.state.queue.map((t) => t.effectiveVideoId).toList(),
        ['seed_end', 'auto_cont_1'],
      );

      // Simulate finishing track 1 and verifying playback advances to track 2
      fakePlayer.emitCompleted(track.path);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(cubit.state.currentTrack?.effectiveVideoId, 'auto_cont_1');
      expect(cubit.state.isPlaying, isTrue);

      await cubit.close();
    });
  });
}
