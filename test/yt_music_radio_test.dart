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

  void emitError(String message) => _errorController.add(message);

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
  Future<List<VyroAudioTrack>> scanDirectories(
    List<String> directories,
  ) async => const [];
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
  Future<EqualizerHardwareInfo> setAllEqualizerBands(
    List<int> levelsMb,
  ) async => EqualizerHardwareInfo(bandLevelsMb: levelsMb);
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
    test(
      'sends RDAMVM playlistId + wAEB params and parses continuation token',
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
                                      _panelTrack(
                                        'seed_1',
                                        'Seed Song',
                                        'Seed',
                                      ),
                                      _panelTrack(
                                        'sim_1',
                                        'Similar One',
                                        'Artist A',
                                      ),
                                      _panelTrack(
                                        'sim_2',
                                        'Similar Two',
                                        'Artist B',
                                      ),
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
      },
    );
  });

  group('MusicPlayerCubit Continuous Similar Radio', () {
    test(
      'playFromSearch launches radio when enabled and full list when toggled off',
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

        expect(cubit.state.queue.map((t) => t.effectiveVideoId).toList(), [
          'search_1',
          'sim_1',
          'sim_2',
        ]);
        expect(cubit.state.queue.any((t) => t.videoId == 'search_2'), isFalse);

        // Advancing to penultimate track (index 1 -> remaining 1) auto-fetches continuation page
        await cubit.nextTrack();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(cubit.state.queue.map((t) => t.effectiveVideoId).toList(), [
          'search_1',
          'sim_1',
          'sim_2',
          'sim_next_1',
          'sim_next_2',
        ]);

        // Toggling auto-radio OFF restores playing the full search results list
        await cubit.toggleAutoRadio();
        expect(cubit.state.autoRadioEnabled, isFalse);
        expect(SettingsService.instance.getAutoRadioSimilar(), isFalse);

        // Nothing playing: the search results are the list.
        await cubit.stop();
        await cubit.playFromSearch(
          searchResults.first,
          searchResults: searchResults,
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(cubit.state.queue.map((t) => t.effectiveVideoId).toList(), [
          'search_1',
          'search_2',
          'search_3',
        ]);

        await cubit.close();
      },
    );

    MusicPlayerCubit radioCubit(http.Client client) => MusicPlayerCubit(
      playerService: _RadioFakePlayerService(),
      ytMusicService: YtMusicService(client: client),
      streamResolver: (vid, _) async => PlaybackStreamInfo(
        videoId: vid,
        streamUrl: 'https://cdn.example.com/$vid.m4a',
        userAgent: 'TestUA',
      ),
    );

    VyroAudioTrack ytm(String id, String title, String artist) =>
        VyroAudioTrack(
          path: 'ytm://$id',
          videoId: id,
          title: title,
          artist: artist,
          isOnlineTrack: true,
        );

    test(
      'skips re-uploads of songs already queued and spreads artists',
      () async {
        final mockHttp = MockClient((req) async {
          return http.Response(
            jsonEncode({
              'contents': [
                _panelTrack('seed', 'Seed Song', 'Main'),
                // Same song, other video id and decorated title.
                _panelTrack('dup', 'Seed Song (Official Video)', 'Main'),
                _panelTrack('a1', 'Alpha', 'Band A'),
                _panelTrack('a2', 'Beta', 'Band A'),
                _panelTrack('a3', 'Gamma', 'Band A'),
                _panelTrack('b1', 'Delta', 'Band B'),
              ],
            }),
            200,
          );
        });
        final cubit = radioCubit(mockHttp);
        final seed = ytm('seed', 'Seed Song', 'Main');
        await cubit.playTrack(seed, queue: [seed]);
        await Future<void>.delayed(const Duration(milliseconds: 80));

        final ids = cubit.state.queue.map((t) => t.effectiveVideoId).toList();
        expect(ids, isNot(contains('dup')), reason: 'same song, other upload');
        expect(ids.where((i) => i == 'seed').length, 1);
        // Never three songs by Band A in a row.
        final artists = cubit.state.queue.map((t) => t.displayArtist).toList();
        for (var i = 2; i < artists.length; i++) {
          expect(
            artists[i] == artists[i - 1] && artists[i] == artists[i - 2],
            isFalse,
            reason: artists.join(', '),
          );
        }
        await cubit.close();
      },
    );

    test('retries after a failed fetch instead of going silent', () async {
      var calls = 0;
      final mockHttp = MockClient((req) async {
        calls++;
        if (calls <= 2) return http.Response('boom', 500);
        return http.Response(
          jsonEncode({
            'contents': [
              _panelTrack('seed', 'Seed Song', 'Main'),
              _panelTrack('r1', 'Recovered', 'Other'),
            ],
          }),
          200,
        );
      });
      final cubit = radioCubit(mockHttp)
        ..radioRetryDelays = const [
          Duration(milliseconds: 20),
          Duration(milliseconds: 20),
        ];
      final seed = ytm('seed', 'Seed Song', 'Main');
      await cubit.playTrack(seed, queue: [seed]);
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(cubit.state.queue.map((t) => t.effectiveVideoId), contains('r1'));
      expect(calls, greaterThanOrEqualTo(3));
      await cubit.close();
    });

    test('does not retry once autoplay is switched off', () async {
      var calls = 0;
      final mockHttp = MockClient((req) async {
        calls++;
        return http.Response('boom', 500);
      });
      final cubit = radioCubit(mockHttp)
        ..radioRetryDelays = const [Duration(milliseconds: 60)];
      final seed = ytm('seed', 'Seed Song', 'Main');
      await cubit.toggleAutoRadio(); // off
      await cubit.playTrack(seed, queue: [seed]);
      await cubit.toggleAutoRadio(); // on: first fetch fails, retry pending
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await cubit.toggleAutoRadio(); // off again cancels the retry
      final before = calls;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(calls, before);
      await cubit.close();
    });

    test(
      'tops up the queue when 3 songs remain, not only at the very end',
      () async {
        var calls = 0;
        final mockHttp = MockClient((req) async {
          calls++;
          return http.Response(
            jsonEncode({
              'contents': [
                _panelTrack('q3', 'Song 3', 'X'),
                _panelTrack('new1', 'Fresh One', 'Y'),
              ],
            }),
            200,
          );
        });
        final cubit = radioCubit(mockHttp);
        final queue = [
          ytm('q0', 'Song 0', 'A'),
          ytm('q1', 'Song 1', 'B'),
          ytm('q2', 'Song 2', 'C'),
          ytm('q3', 'Song 3', 'X'),
        ];
        await cubit.playTrack(queue[0], queue: queue);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(calls, greaterThan(0));
        expect(
          cubit.state.queue.map((t) => t.effectiveVideoId),
          contains('new1'),
        );
        await cubit.close();
      },
    );

    test(
      'auto-loads more similar tracks cleanly when completing last song',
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
        expect(cubit.state.queue.map((t) => t.effectiveVideoId).toList(), [
          'seed_end',
          'auto_cont_1',
        ]);

        // Simulate finishing track 1 and verifying playback advances to track 2
        fakePlayer.emitCompleted(track.path);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(cubit.state.currentTrack?.effectiveVideoId, 'auto_cont_1');
        expect(cubit.state.isPlaying, isTrue);

        await cubit.close();
      },
    );
  });

  group('MusicPlayerCubit stream error self-heal', () {
    test(
      'a stream that fails to open is retried once with a fresh URL',
      () async {
        final fakePlayer = _RadioFakePlayerService();
        var resolves = 0;
        final cubit = MusicPlayerCubit(
          playerService: fakePlayer,
          ytMusicService: YtMusicService(
            client: MockClient((_) async => http.Response('{}', 200)),
          ),
          streamResolver: (vid, _) async {
            resolves++;
            return PlaybackStreamInfo(
              videoId: vid,
              streamUrl: 'https://cdn.example.com/$vid.m4a?n=$resolves',
              userAgent: 'TestUA',
            );
          },
        );
        const track = VyroAudioTrack(
          path: 'ytm://heal_1',
          videoId: 'heal_1',
          title: 'Heal',
          artist: 'A',
          isOnlineTrack: true,
        );
        await cubit.playTrack(track, queue: const [track]);
        expect(resolves, 1);

        fakePlayer.emitError('Source error');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(resolves, 2, reason: 'stale URL must be re-resolved');
        expect(cubit.state.errorMessage, isNull);
        expect(cubit.state.isPlaying, isTrue);

        // One more quiet retry; the third failure in a minute is shown.
        fakePlayer.emitError('Source error');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(resolves, 3);
        fakePlayer.emitError('Source error');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(resolves, 3);
        expect(cubit.state.errorMessage, isNotNull);
        await cubit.close();
      },
    );
  });

  group(
    'MusicPlayerCubit blends favourite seeds into later autoplay fills',
    () {
      test('second fill also pulls a radio from a favourite song', () async {
        SharedPreferences.setMockInitialValues({});
        await SettingsService.instance.initialize();
        await SettingsService.instance.reload();
        if (!SettingsService.instance.getFavoriteTrackPaths().contains(
          'ytm://fav_1',
        )) {
          await SettingsService.instance.toggleFavoriteTrackPath('ytm://fav_1');
        }

        final playlistIds = <String>[];
        final mockHttp = MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final playlistId = body['playlistId']?.toString() ?? '';
          if (playlistId.isNotEmpty) playlistIds.add(playlistId);
          if (playlistId == 'RDAMVMfav_1') {
            return http.Response(
              jsonEncode({
                'contents': [
                  _panelTrack('fav_1', 'Loved Song', 'Loved Artist'),
                  _panelTrack('fav_x1', 'Fav Radio 1', 'Fav Artist A'),
                  _panelTrack('fav_x2', 'Fav Radio 2', 'Fav Artist B'),
                ],
              }),
              200,
            );
          }
          if (body.containsKey('continuation')) {
            return http.Response(
              jsonEncode({
                'contents': [
                  _panelTrack('main_2', 'Main 2', 'Main Artist 2'),
                  _panelTrack('main_3', 'Main 3', 'Main Artist 3'),
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'contents': [
                _panelTrack('seed_1', 'Seed Song', 'Seed Artist'),
                _panelTrack('main_1', 'Main 1', 'Main Artist 1'),
              ],
              'continuations': [
                {
                  'nextRadioContinuationData': {'continuation': 'page_2'},
                },
              ],
            }),
            200,
          );
        });

        final cubit = MusicPlayerCubit(
          playerService: _RadioFakePlayerService(),
          ytMusicService: YtMusicService(client: mockHttp),
          streamResolver: (vid, _) async => PlaybackStreamInfo(
            videoId: vid,
            streamUrl: 'https://cdn.example.com/$vid.m4a',
            userAgent: 'UA',
          ),
        );
        const seed = VyroAudioTrack(
          path: 'ytm://seed_1',
          videoId: 'seed_1',
          title: 'Seed Song',
          artist: 'Seed Artist',
          isOnlineTrack: true,
        );
        await cubit.startSimilarRadio(seed);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          playlistIds,
          isNot(contains('RDAMVMfav_1')),
          reason: 'first fill stays close to the chosen song',
        );

        final added = await cubit.loadMoreRadioTracks();
        expect(added, greaterThan(0));
        expect(playlistIds, contains('RDAMVMfav_1'));
        final ids = cubit.state.queue.map((t) => t.videoId).toList();
        expect(ids, containsAll(['main_2', 'fav_x1']));
        await cubit.close();
      });
    },
  );
}
