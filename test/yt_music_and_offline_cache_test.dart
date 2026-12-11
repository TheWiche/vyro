import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/music_player/data/datasources/vyro_audio_player_service.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';

class _TestStreamAudioPlayerService implements VyroAudioPlayerService {
  final StreamController<NativePlayerStateEvent> _stateCtrl =
      StreamController<NativePlayerStateEvent>.broadcast();
  final StreamController<String> _remoteCtrl =
      StreamController<String>.broadcast();
  final StreamController<String> _errCtrl =
      StreamController<String>.broadcast();

  List<VyroAudioTrack> localTracks = const [];
  final Set<String> cachedVideoIds = {};
  final List<String> prefetchedVideoIds = [];
  bool emitBufferingInitially = false;
  int playStreamCalls = 0;

  void emitReadyState(String videoId, {int durationMs = 210000}) {
    _stateCtrl.add(
      NativePlayerStateEvent(
        path: 'ytm://$videoId',
        isPlaying: true,
        isBuffering: false,
        duration: Duration(milliseconds: durationMs),
      ),
    );
  }
  String? lastStreamVideoId;
  String? lastStreamUrl;
  int configuredLimitMb = 500;
  int simulatedCacheBytes = 0;

  @override
  Stream<NativePlayerStateEvent> get stateStream => _stateCtrl.stream;

  @override
  Stream<String> get remoteCommandStream => _remoteCtrl.stream;

  @override
  Stream<String> get errorStream => _errCtrl.stream;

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
    playStreamCalls++;
    lastStreamVideoId = videoId;
    lastStreamUrl = streamUrl;
    if (streamUrl != null && streamUrl.isNotEmpty) {
      cachedVideoIds.add(videoId);
      simulatedCacheBytes += 3200000;
    } else if (!cachedVideoIds.contains(videoId)) {
      throw Exception('NOT_CACHED');
    }
    final ev = NativePlayerStateEvent(
      path: 'ytm://$videoId',
      isPlaying: !emitBufferingInitially,
      isBuffering: emitBufferingInitially,
      duration: Duration(milliseconds: durationMs > 0 ? durationMs : 210000),
    );
    _stateCtrl.add(ev);
    return ev;
  }

  @override
  Future<List<String>> getCachedVideoIds() async => cachedVideoIds.toList();

  @override
  Future<MusicCacheStats> getMusicCacheStats() async => MusicCacheStats(
        sizeBytes: simulatedCacheBytes,
        limitMb: configuredLimitMb,
        count: cachedVideoIds.length,
      );

  @override
  Future<void> setMusicCacheLimitMb(int limitMb) async {
    configuredLimitMb = limitMb;
  }

  @override
  Future<void> clearMusicCache() async {
    cachedVideoIds.clear();
    simulatedCacheBytes = 0;
  }

  @override
  Future<void> prefetchStream({
    required String videoId,
    required String streamUrl,
    String? userAgent,
    int maxBytes = 196608,
  }) async {
    prefetchedVideoIds.add(videoId);
  }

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
      localTracks;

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
    _stateCtrl.close();
    _remoteCtrl.close();
    _errCtrl.close();
  }
}

class _FakeYtMusicService extends YtMusicService {
  List<VyroAudioTrack> searchResults = const [];
  List<VyroAudioTrack> page2Results = const [];
  List<VyroAudioTrack> videoResults = const [];
  String? nextContinuation;
  List<VyroAudioTrack> upNextResults = const [];

  @override
  Future<YtMusicSearchPage> searchCatalogPage(
    String query, {
    YtMusicSearchFilter filter = YtMusicSearchFilter.all,
    String? continuationToken,
  }) async {
    if (continuationToken != null && continuationToken.isNotEmpty) {
      return YtMusicSearchPage(tracks: page2Results, continuationToken: null);
    }
    if (filter == YtMusicSearchFilter.videos && videoResults.isNotEmpty) {
      return YtMusicSearchPage(
        tracks: videoResults,
        continuationToken: nextContinuation,
      );
    }
    return YtMusicSearchPage(
      tracks: searchResults,
      continuationToken: nextContinuation,
    );
  }

  @override
  Future<List<VyroAudioTrack>> searchSongs(String query, {int limit = 40}) async =>
      searchResults;

  @override
  Future<List<VyroAudioTrack>> getUpNext(String videoId, {int limit = 20}) async =>
      upNextResults;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
  });

  group('YouTube Music Innertube Parser & Offline Cache Flow', () {
    test('parseSearchSongsResponse parses musicResponsiveListItemRenderer entries',
        () {
      final sampleJson = <String, dynamic>{
        'contents': {
          'sectionListRenderer': {
            'contents': [
              {
                'musicShelfRenderer': {
                  'contents': [
                    {
                      'musicResponsiveListItemRenderer': {
                        'playlistItemData': {'videoId': 'dQw4w9WgXcQ'},
                        'flexColumns': [
                          {
                            'musicResponsiveListItemFlexColumnRenderer': {
                              'text': {
                                'runs': [
                                  {'text': 'Never Gonna Give You Up'}
                                ]
                              }
                            }
                          },
                          {
                            'musicResponsiveListItemFlexColumnRenderer': {
                              'text': {
                                'runs': [
                                  {'text': 'Canción'},
                                  {'text': ' • '},
                                  {'text': 'Rick Astley'},
                                  {'text': ' • '},
                                  {'text': 'Whenever You Need Somebody'},
                                  {'text': ' • '},
                                  {'text': '3:33'},
                                ]
                              }
                            }
                          },
                        ],
                        'thumbnail': {
                          'musicThumbnailRenderer': {
                            'thumbnail': {
                              'thumbnails': [
                                {
                                  'url': '//lh3.googleusercontent.com/small',
                                  'width': 60,
                                },
                                {
                                  'url': '//lh3.googleusercontent.com/large',
                                  'width': 544,
                                },
                              ]
                            }
                          }
                        }
                      }
                    }
                  ]
                }
              }
            ]
          }
        }
      };

      final tracks = YtMusicService.parseSearchSongsResponse(sampleJson);
      expect(tracks.length, 1);
      final t = tracks.first;
      expect(t.effectiveVideoId, 'dQw4w9WgXcQ');
      expect(t.path, 'ytm://dQw4w9WgXcQ');
      expect(t.title, 'Never Gonna Give You Up');
      expect(t.displayArtist, 'Rick Astley');
      expect(t.album, 'Whenever You Need Somebody');
      expect(t.durationMs, 213000);
      expect(t.thumbnailUrl, 'https://lh3.googleusercontent.com/large');
      expect(t.isStreamTrack, isTrue);
    });

    test('parseUpNextResponse parses radio tracks and excludes seed videoId', () {
      final sampleNext = <String, dynamic>{
        'contents': {
          'singleColumnMusicWatchNextResultsRenderer': {
            'playlist': {
              'playlistPanelRenderer': {
                'contents': [
                  {
                    'playlistPanelVideoRenderer': {
                      'videoId': 'seed_1',
                      'title': {
                        'runs': [
                          {'text': 'Seed Song'}
                        ]
                      },
                      'shortBylineText': {
                        'runs': [
                          {'text': 'Artist 1'}
                        ]
                      },
                      'lengthText': {
                        'runs': [
                          {'text': '3:00'}
                        ]
                      },
                    }
                  },
                  {
                    'playlistPanelVideoRenderer': {
                      'videoId': 'next_2',
                      'title': {
                        'runs': [
                          {'text': 'Up Next Radio Song'}
                        ]
                      },
                      'shortBylineText': {
                        'runs': [
                          {'text': 'Artist 2'}
                        ]
                      },
                      'lengthText': {
                        'runs': [
                          {'text': '4:15'}
                        ]
                      },
                    }
                  },
                ]
              }
            }
          }
        }
      };

      final radio = YtMusicService.parseUpNextResponse(
        sampleNext,
        excludeVideoId: 'seed_1',
      );
      expect(radio.length, 1);
      expect(radio.first.effectiveVideoId, 'next_2');
      expect(radio.first.title, 'Up Next Radio Song');
      expect(radio.first.durationMs, 255000);
    });

    test(
        'Streams YT Music online, auto-indexes offline cache, replays cached track without streamResolver, and clears cache without deleting local files',
        () async {
      final fakeService = _TestStreamAudioPlayerService()
        ..localTracks = const [
          VyroAudioTrack(
            path: '/storage/Download/VYRO/Audio/local_saved.m4a',
            title: 'Local Saved Track',
            artist: 'Offline Artist',
            durationMs: 190000,
            modifiedMs: 1000,
          ),
        ];

      final onlineTrack = const VyroAudioTrack(
        path: 'ytm://vid_online_1',
        videoId: 'vid_online_1',
        title: 'Midnight Mirage',
        artist: 'Neon Wave',
        durationMs: 205000,
        thumbnailUrl: 'https://example.com/thumb.jpg',
        isOnlineTrack: true,
      );

      final fakeYtMusic = _FakeYtMusicService()
        ..searchResults = [onlineTrack]
        ..upNextResults = const [
          VyroAudioTrack(
            path: 'ytm://vid_radio_2',
            videoId: 'vid_radio_2',
            title: 'Radio Followup',
            artist: 'Synth Radio',
            durationMs: 195000,
            isOnlineTrack: true,
          ),
        ];

      int resolverCalls = 0;
      final cubit = MusicPlayerCubit(
        playerService: fakeService,
        ytMusicService: fakeYtMusic,
        streamResolver: (videoId, quality) async {
          resolverCalls++;
          return PlaybackStreamInfo(
            videoId: videoId,
            streamUrl: 'https://cdn.example.com/$videoId.m4a',
            userAgent: 'TestUA/1.0',
          );
        },
      );

      await cubit.searchOnlineMusic('Midnight Mirage');
      expect(cubit.state.exploreTracks.length, 1);

      // Play online stream (hits pre-warmed URL cache if already warmed, populates SimpleCache + Up Next radio)
      await cubit.playTrack(onlineTrack, queue: [onlineTrack]);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(resolverCalls, 1);
      expect(fakeService.lastStreamVideoId, 'vid_online_1');
      expect(fakeService.lastStreamUrl, 'https://cdn.example.com/vid_online_1.m4a');
      expect(cubit.state.queue.length, 2);
      expect(cubit.state.queue[1].effectiveVideoId, 'vid_radio_2');

      // Simulate offline library refresh: both local file & cached YT Music appear in Sin conexión!
      await cubit.refreshLibrary();
      expect(cubit.state.localSavedTracks.length, 1);
      expect(cubit.state.cachedOfflineTracks.length, 1);
      expect(cubit.state.libraryTracks.length, 2);

      // Now replay the cached track cleanly offline without calling streamResolver again!
      final cachedTrack = cubit.state.cachedOfflineTracks.first;
      await cubit.playTrack(cachedTrack);
      expect(resolverCalls, 1);
      expect(fakeService.lastStreamVideoId, 'vid_online_1');
      expect(fakeService.lastStreamUrl, isNull);

      // Clear music cache removes cached YT Music track but leaves local saved file untouched
      await cubit.clearMusicCache();
      expect(cubit.state.cachedOfflineTracks, isEmpty);
      expect(cubit.state.localSavedTracks.length, 1);

      await cubit.close();
    });

    testWidgets(
        'VyroNowPlayingScreen displays offline cache badge, Download action, and interactive queue sheet',
        (tester) async {
      final fakeService = _TestStreamAudioPlayerService();
      final downloadBloc = DownloadBloc(
        queueManager: DownloadQueueManager.isolated(
          manageForegroundService: false,
        ),
        useForegroundIsolate: false,
      );
      const cachedYtTrack = VyroAudioTrack(
        path: 'ytm://vid_ui_1',
        videoId: 'vid_ui_1',
        title: 'Starlight Synth',
        artist: 'Retro Vibes',
        durationMs: 215000,
        isOnlineTrack: true,
        isCachedOffline: true,
      );
      fakeService.cachedVideoIds.add('vid_ui_1');

      final fakeYtMusic = _FakeYtMusicService();
      final cubit = MusicPlayerCubit(
        playerService: fakeService,
        ytMusicService: fakeYtMusic,
      );
      await cubit.playTrack(cachedYtTrack, queue: [cachedYtTrack]);

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<DownloadBloc>.value(value: downloadBloc),
            BlocProvider<MusicPlayerCubit>.value(value: cubit),
          ],
          child: MaterialApp(
            theme: VyroTheme.buildDark(),
            home: const VyroNowPlayingScreen(),
          ),
        ),
      );
      // The now-playing screen runs continuous animations (waveform / pulse),
      // so pumpAndSettle would never settle; advance time explicitly.
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('En caché offline'), findsOneWidget);
      expect(find.byTooltip('Guardar en el dispositivo'), findsOneWidget);
      expect(find.text('Starlight Synth'), findsOneWidget);
      expect(find.text('Retro Vibes'), findsOneWidget);
      expect(find.byTooltip('Cola (1)'), findsOneWidget);

      await tester.tap(find.byTooltip('Cola (1)'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('A continuación'), findsOneWidget);
      expect(find.text('1 canciones en la cola'), findsOneWidget);

      await cubit.close();
    });

    test(
        'parseSearchPageResponse extracts continuationToken and MusicPlayerCubit loads more + switches filters',
        () async {
      final pageJson = <String, dynamic>{
        'contents': {
          'tabbedSearchResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicShelfRenderer': {
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'playlistItemData': {'videoId': 'beele_1'},
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Loco'}
                                          ]
                                        }
                                      }
                                    },
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Beéle'},
                                            {'text': ' • '},
                                            {'text': '3:12'},
                                          ]
                                        }
                                      }
                                    },
                                  ],
                                }
                              }
                            ],
                            'continuations': [
                              {
                                'nextContinuationData': {
                                  'continuation': 'TOK_PAGE_2'
                                }
                              }
                            ],
                          }
                        }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      };

      final parsed = YtMusicService.parseSearchPageResponse(pageJson);
      expect(parsed.tracks.length, 1);
      expect(parsed.continuationToken, 'TOK_PAGE_2');

      final fakeService = _TestStreamAudioPlayerService();
      final fakeYt = _FakeYtMusicService()
        ..searchResults = parsed.tracks
        ..nextContinuation = 'TOK_PAGE_2'
        ..page2Results = const [
          VyroAudioTrack(
            path: 'ytm://beele_2',
            videoId: 'beele_2',
            title: 'Santorini',
            artist: 'Beéle',
            isOnlineTrack: true,
          ),
        ]
        ..videoResults = const [
          VyroAudioTrack(
            path: 'ytm://beele_vid_1',
            videoId: 'beele_vid_1',
            title: 'Morena (Video Oficial)',
            artist: 'Beéle',
            isOnlineTrack: true,
          ),
        ];

      final cubit = MusicPlayerCubit(
        playerService: fakeService,
        ytMusicService: fakeYt,
      );

      await cubit.searchOnlineMusic('beele');
      expect(cubit.state.exploreTracks.length, 1);
      expect(cubit.state.exploreContinuationToken, 'TOK_PAGE_2');

      await cubit.loadMoreOnlineMusic();
      expect(cubit.state.exploreTracks.length, 2);
      expect(cubit.state.exploreContinuationToken, isNull);

      await cubit.setExploreFilter(YtMusicSearchFilter.videos);
      expect(cubit.state.exploreFilter, YtMusicSearchFilter.videos);
      expect(cubit.state.exploreTracks.first.title, 'Morena (Video Oficial)');

      await cubit.close();
    });

    test(
        'Predictively resolves and prefetches the next 2 tracks in queue after playback begins',
        () async {
      final fakeService = _TestStreamAudioPlayerService();
      final qTracks = const [
        VyroAudioTrack(
          path: 'ytm://q_1',
          videoId: 'q_1',
          title: 'Song 1',
          isOnlineTrack: true,
        ),
        VyroAudioTrack(
          path: 'ytm://q_2',
          videoId: 'q_2',
          title: 'Song 2',
          isOnlineTrack: true,
        ),
        VyroAudioTrack(
          path: 'ytm://q_3',
          videoId: 'q_3',
          title: 'Song 3',
          isOnlineTrack: true,
        ),
        VyroAudioTrack(
          path: 'ytm://q_4',
          videoId: 'q_4',
          title: 'Song 4',
          isOnlineTrack: true,
        ),
      ];

      final resolvedIds = <String>[];
      final cubit = MusicPlayerCubit(
        playerService: fakeService,
        streamResolver: (vid, _) async {
          resolvedIds.add(vid);
          return PlaybackStreamInfo(
            videoId: vid,
            streamUrl: 'https://cdn.example.com/$vid.m4a',
            userAgent: 'TestUA',
          );
        },
      );

      await cubit.playTrack(qTracks.first, queue: qTracks);
      expect(resolvedIds, ['q_1']);
      expect(fakeService.prefetchedVideoIds, isEmpty);

      // After 750ms playback grace window, both q_2 and q_3 are predictively prefetched
      await Future<void>.delayed(const Duration(milliseconds: 750));
      expect(resolvedIds, containsAllInOrder(['q_1', 'q_2', 'q_3']));
      expect(resolvedIds.contains('q_4'), isFalse);
      expect(fakeService.prefetchedVideoIds, ['q_2', 'q_3']);

      await cubit.close();
    });

    test(
        'First-song focus defers queue prefetching and secondary tasks while active stream is buffering',
        () async {
      final fakeService = _TestStreamAudioPlayerService()
        ..emitBufferingInitially = true;
      final qTracks = const [
        VyroAudioTrack(
          path: 'ytm://focus_1',
          videoId: 'focus_1',
          title: 'First Song',
          isOnlineTrack: true,
        ),
        VyroAudioTrack(
          path: 'ytm://focus_2',
          videoId: 'focus_2',
          title: 'Second Song',
          isOnlineTrack: true,
        ),
        VyroAudioTrack(
          path: 'ytm://focus_3',
          videoId: 'focus_3',
          title: 'Third Song',
          isOnlineTrack: true,
        ),
      ];

      final resolvedIds = <String>[];
      final cubit = MusicPlayerCubit(
        playerService: fakeService,
        streamResolver: (vid, _) async {
          resolvedIds.add(vid);
          return PlaybackStreamInfo(
            videoId: vid,
            streamUrl: 'https://cdn.example.com/$vid.m4a',
            userAgent: 'TestUA',
          );
        },
      );

      await cubit.playTrack(qTracks.first, queue: qTracks);
      expect(cubit.state.isBuffering, isTrue);

      // Even after 400ms while still buffering, secondary queue prefetches stay deferred
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(resolvedIds, ['focus_1']);
      expect(fakeService.prefetchedVideoIds, isEmpty);

      // Once ExoPlayer reaches STATE_READY & plays, prefetching triggers automatically
      fakeService.emitReadyState('focus_1');
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(cubit.state.isBuffering, isFalse);
      expect(resolvedIds, containsAllInOrder(['focus_1', 'focus_2', 'focus_3']));
      expect(fakeService.prefetchedVideoIds, ['focus_2', 'focus_3']);

      await cubit.close();
    });

    test('Progressive search emits wave 1 immediately while wave 2 continues',
        () async {
      final fakeService = _TestStreamAudioPlayerService();
      final wave2Gate = Completer<void>();

      final progYt = _FakeProgressiveYtMusicService((query) async* {
        yield const YtMusicSearchPage(
          tracks: [
            VyroAudioTrack(
              path: 'ytm://p1',
              videoId: 'p1',
              title: 'Wave 1 Hit',
              artist: 'Beéle',
              isOnlineTrack: true,
            ),
          ],
          continuationToken: 'TOK_NEXT',
          isPartial: true,
        );
        await wave2Gate.future;
        yield const YtMusicSearchPage(
          tracks: [
            VyroAudioTrack(
              path: 'ytm://p1',
              videoId: 'p1',
              title: 'Wave 1 Hit',
              artist: 'Beéle',
              isOnlineTrack: true,
            ),
            VyroAudioTrack(
              path: 'ytm://p2',
              videoId: 'p2',
              title: 'Wave 2 Hit',
              artist: 'Beéle',
              isOnlineTrack: true,
            ),
          ],
          continuationToken: 'TOK_NEXT',
          isPartial: false,
        );
      });

      final cubit = MusicPlayerCubit(
        playerService: fakeService,
        ytMusicService: progYt,
      );

      final searchFuture = cubit.searchOnlineMusic('beele');
      await Future<void>.delayed(const Duration(milliseconds: 40));

      // Wave 1 is visible immediately without waiting for Wave 2!
      expect(cubit.state.isSearchingOnline, isFalse);
      expect(cubit.state.isLoadingMoreOnline, isTrue);
      expect(cubit.state.exploreTracks.map((t) => t.videoId), ['p1']);

      wave2Gate.complete();
      await searchFuture;

      expect(cubit.state.isSearchingOnline, isFalse);
      expect(cubit.state.isLoadingMoreOnline, isFalse);
      expect(cubit.state.exploreTracks.map((t) => t.videoId), ['p1', 'p2']);

      await cubit.close();
    });

    test(
        'Parses Metrolist discovery feed, album detail & supports playlists + queue reorder',
        () async {
      final browseJson = <String, dynamic>{
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Álbumes y singles nuevos'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              {
                                'musicTwoRowItemRenderer': {
                                  'title': {
                                    'runs': [
                                      {'text': 'BORONDO'},
                                    ],
                                  },
                                  'subtitle': {
                                    'runs': [
                                      {'text': 'Álbum • Beéle'},
                                    ],
                                  },
                                  'navigationEndpoint': {
                                    'browseEndpoint': {
                                      'browseId': 'MPREb_4Ji4p0vuNgz',
                                    },
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final shelves = YtMusicService.parseBrowseShelvesResponse(browseJson);
      expect(shelves.length, 1);
      expect(shelves.first.title, 'Álbumes y singles nuevos');
      expect(shelves.first.collections.first.browseId, 'MPREb_4Ji4p0vuNgz');
      expect(
        shelves.first.collections.first.type,
        YtMusicCollectionType.album,
      );

      final fakeService = _TestStreamAudioPlayerService();
      final cubit = MusicPlayerCubit(playerService: fakeService);
      const t1 = VyroAudioTrack(
        path: 'ytm://a1',
        videoId: 'a1',
        title: 'Track A',
        isOnlineTrack: true,
      );
      const t2 = VyroAudioTrack(
        path: 'ytm://b2',
        videoId: 'b2',
        title: 'Track B',
        isOnlineTrack: true,
      );
      const t3 = VyroAudioTrack(
        path: 'ytm://c3',
        videoId: 'c3',
        title: 'Track C',
        isOnlineTrack: true,
      );

      final pl = await cubit.createLocalPlaylist('Gym Hits', initialTracks: [t1]);
      await cubit.addTrackToLocalPlaylist(pl.id, t2);
      expect(cubit.state.localPlaylists.first.tracks.length, 2);
      await cubit.renameLocalPlaylist(pl.id, 'Cardio Mix');
      expect(cubit.state.localPlaylists.first.name, 'Cardio Mix');

      await cubit.playTrack(t2, queue: [t1, t2, t3]);
      expect(cubit.state.currentIndex, 1);
      await cubit.reorderQueue(1, 0); // move Track B (current) to top!
      expect(cubit.state.queue.map((t) => t.videoId), ['b2', 'a1', 'c3']);
      expect(cubit.state.currentIndex, 0);
      expect(cubit.state.currentTrack?.videoId, 'b2');

      await cubit.removeTrackFromLocalPlaylist(pl.id, 0);
      expect(cubit.state.localPlaylists.first.tracks.length, 1);
      await cubit.deleteLocalPlaylist(pl.id);
      expect(cubit.state.localPlaylists, isEmpty);

      await cubit.close();
    });
  });
}

class _FakeProgressiveYtMusicService extends _FakeYtMusicService {
  final Stream<YtMusicSearchPage> Function(String query) onProgressive;

  _FakeProgressiveYtMusicService(this.onProgressive);

  @override
  Stream<YtMusicSearchPage> searchCatalogProgressive(
    String query, {
    YtMusicSearchFilter filter = YtMusicSearchFilter.all,
    bool Function()? isCancelled,
  }) =>
      onProgressive(query);
}
