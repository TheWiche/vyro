import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/services/share_intent_service.dart';
import 'package:vyro/core/services/task_persistence_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/spotify_extractor.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/data/models/download_task.dart';
import 'package:vyro/features/downloader/data/models/media_metadata.dart';
import 'package:vyro/features/downloader/data/models/playlist_preview.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_event.dart';
import 'package:vyro/features/downloader/presentation/screens/home_tab.dart';
import 'package:vyro/features/downloader/presentation/widgets/playlist_preview_card.dart';
import 'package:vyro/features/music_recognition/data/datasources/audio_capture_service.dart';
import 'package:vyro/features/music_recognition/data/datasources/shazam_recognition_service.dart';
import 'package:vyro/features/music_recognition/data/models/recognized_track.dart';
import 'package:vyro/features/music_recognition/presentation/bloc/music_recognition_cubit.dart';

class _StubAudioCapture implements AudioCaptureService {
  final _ampCtrl = StreamController<double>.broadcast();
  final _floatCtrl = StreamController<Map<String, dynamic>>.broadcast();
  @override
  Stream<double> get amplitudeStream => _ampCtrl.stream;
  @override
  Stream<Map<String, dynamic>> get floatingCaptureStream => _floatCtrl.stream;
  @override
  Future<bool> canDrawOverlays() async => true;
  @override
  Future<void> cancelCapture() async {}
  @override
  Future<void> dispose() async {
    await _ampCtrl.close();
    await _floatCtrl.close();
  }

  @override
  Future<bool> isFloatingBubbleActive() async => false;
  @override
  Future<CapturedAudioClip> readCapturedPcmFile(Map<String, dynamic> info) =>
      throw UnimplementedError();
  @override
  Future<bool> requestOverlayPermission() async => true;
  @override
  Future<void> startCapture({int sampleRate = 44100}) async {}
  @override
  Future<bool> startFloatingBubble({bool minimizeApp = true}) async => true;
  @override
  Future<CapturedAudioClip> stopCapture() => throw UnimplementedError();
  @override
  Future<void> stopFloatingBubble() async {}
  @override
  Future<void> updateFloatingBubbleResult({
    required String title,
    required String artist,
    String? youtubeUrl,
    String? error,
  }) async {}
}

class _MockYoutubeExtractor extends YoutubeExtractor {
  final Map<String, YoutubeSearchMatch> searchResults = {};

  @override
  Future<MediaMetadata> fetchMetadataProgressive(
    String url, {
    required void Function(MediaMetadata partial) onProgress,
  }) async {
    final complete = MediaMetadata(
      url: url,
      title: 'Single Track Title',
      author: 'Official Artist',
      platform: 'YouTube',
      duration: const Duration(minutes: 3, seconds: 15),
      availableQualities: const [VideoQuality.p1080, VideoQuality.p720],
      audioOptions: const [
        AudioStreamOption(
          id: 'mp3',
          format: AudioFileFormat.mp3,
          extension: 'mp3',
          codecLabel: 'MP3 320 kbps',
          bitrateKbps: 320,
          qualityTier: 'Máxima',
          sizeBytes: 4200000,
          itag: 140,
        ),
      ],
      videoOptions: const [
        VideoStreamOption(
          id: '1080p',
          quality: VideoQuality.p1080,
          height: 1080,
          width: 1920,
          fps: 30,
          container: 'mp4',
          videoCodec: 'H.264',
          rawVideoCodec: 'avc1',
          audioCodec: 'AAC',
          videoItag: 137,
          audioItag: 140,
          videoSizeBytes: 18000000,
          audioSizeBytes: 3200000,
        ),
      ],
      analysisStage: AnalysisStage.complete,
    );
    onProgress(complete);
    return complete;
  }

  @override
  Stream<PlaylistPreview> streamPlaylist(String rawUrl) async* {
    const first = PlaylistTrackItem(
      id: 'vid1',
      title: 'First Playlist Song',
      artist: 'Artist 1',
      duration: Duration(minutes: 3, seconds: 10),
      youtubeUrl: 'https://www.youtube.com/watch?v=vid1vid1vid',
      resolutionStatus: PlaylistItemResolutionStatus.resolved,
    );
    const second = PlaylistTrackItem(
      id: 'vid2',
      title: 'Second Playlist Song',
      artist: 'Artist 2',
      duration: Duration(minutes: 2, seconds: 50),
      youtubeUrl: 'https://www.youtube.com/watch?v=vid2vid2vid',
      resolutionStatus: PlaylistItemResolutionStatus.resolved,
    );

    yield const PlaylistPreview(
      sourceUrl: 'https://www.youtube.com/playlist?list=PL123456',
      title: 'Mi Playlist Favorita',
      author: 'Channel X',
      platformLabel: 'YouTube Playlist',
      isLoadingItems: true,
      expectedTotalCount: 2,
      items: [first],
    );

    await Future<void>.delayed(const Duration(milliseconds: 5));
    yield const PlaylistPreview(
      sourceUrl: 'https://www.youtube.com/playlist?list=PL123456',
      title: 'Mi Playlist Favorita',
      author: 'Channel X',
      platformLabel: 'YouTube Playlist',
      isLoadingItems: false,
      expectedTotalCount: 2,
      items: [first, second],
    );
  }

  @override
  Future<YoutubeSearchMatch?> searchTrackOnYoutube(
    String artist,
    String title, {
    Duration? duration,
  }) async {
    return searchResults[title.toLowerCase()] ??
        YoutubeSearchMatch(
          url: 'https://www.youtube.com/watch?v=${title.hashCode.abs()}yt',
          title: '$artist - $title (Official Audio)',
          author: artist,
          duration: const Duration(minutes: 3, seconds: 20),
        );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async {
        if (call.method == 'checkPermissionStatus') {
          return 1; // granted
        }
        if (call.method == 'requestPermissions') {
          final args = (call.arguments as List?) ?? const [];
          return <int, int>{
            for (final code in args.whereType<int>()) code: 1,
          };
        }
        return null;
      },
    );
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
  });

  group('Multi-Link URL Detection & Spotify Extractor', () {
    test('ShareIntentService preserves YouTube playlists, mixed links, and Spotify URLs', () {
      expect(
        ShareIntentService.extractUrlFromText(
          'https://www.youtube.com/playlist?list=PL99887766',
        ),
        'https://www.youtube.com/playlist?list=PL99887766',
      );

      final mixed = ShareIntentService.extractUrlFromText(
        'Mira esta canción https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RDdQw4w9WgXcQ&index=2',
      );
      expect(
        mixed,
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RDdQw4w9WgXcQ',
      );
      expect(YoutubeExtractor.hasBothVideoAndPlaylist(mixed!), isTrue);

      expect(
        ShareIntentService.extractUrlFromText(
          'Escucha en Spotify https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT?si=abc',
        ),
        'https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT?si=abc',
      );
    });

    test('SpotifyExtractor parses track & playlist __NEXT_DATA__ embeds cleanly', () async {
      final trackEmbedJson = jsonEncode({
        'props': {
          'pageProps': {
            'state': {
              'data': {
                'entity': {
                  'name': 'Never Gonna Give You Up',
                  'artists': [
                    {'name': 'Rick Astley'},
                  ],
                  'duration': 213573,
                  'coverArt': {
                    'sources': [
                      {'url': 'https://i.scdn.co/image/cover1'},
                    ],
                  },
                },
              },
            },
          },
        },
      });

      final playlistEmbedJson = jsonEncode({
        'props': {
          'pageProps': {
            'state': {
              'data': {
                'entity': {
                  'name': 'Top Hits 2026',
                  'subtitle': 'Spotify',
                  'trackList': [
                    {
                      'uri': 'spotify:track:t1',
                      'title': 'Midnight City',
                      'subtitle': 'M83',
                      'duration': 243000,
                    },
                    {
                      'uri': 'spotify:track:t2',
                      'title': 'Blinding Lights',
                      'subtitle': 'The Weeknd',
                      'duration': 200000,
                    },
                  ],
                },
              },
            },
          },
        },
      });

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/embed/track/')) {
          return http.Response(
            '<html><script id="__NEXT_DATA__" type="application/json">$trackEmbedJson</script></html>',
            200,
          );
        }
        if (request.url.path.contains('/embed/playlist/')) {
          return http.Response(
            '<html><script id="__NEXT_DATA__" type="application/json">$playlistEmbedJson</script></html>',
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final spotify = SpotifyExtractor(client: mockClient);

      final track = await spotify.fetchTrackInfo(
        'https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT?si=xyz',
      );
      expect(track.title, 'Never Gonna Give You Up');
      expect(track.artist, 'Rick Astley');
      expect(track.duration, const Duration(milliseconds: 213573));
      expect(track.thumbnailUrl, 'https://i.scdn.co/image/cover1');

      final snapshots = await spotify
          .streamPlaylistOrAlbum(
            'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
          )
          .toList();
      final finalSnapshot = snapshots.last;
      expect(finalSnapshot.isLoadingItems, isFalse);
      expect(finalSnapshot.title, 'Top Hits 2026');
      expect(finalSnapshot.items.length, 2);
      expect(finalSnapshot.items[0].title, 'Midnight City');
      expect(finalSnapshot.items[0].artist, 'M83');
      expect(finalSnapshot.items[1].title, 'Blinding Lights');
    });

    test('DownloadBloc resolves Spotify tracks & Spotify playlists onto YouTube queue', () async {
      final trackEmbedJson = jsonEncode({
        'props': {
          'pageProps': {
            'state': {
              'data': {
                'entity': {
                  'name': 'Sirena',
                  'artists': [
                    {'name': '3AM'},
                  ],
                  'duration': 195000,
                },
              },
            },
          },
        },
      });

      final playlistEmbedJson = jsonEncode({
        'props': {
          'pageProps': {
            'state': {
              'data': {
                'entity': {
                  'name': 'Latina Mix',
                  'subtitle': 'User',
                  'trackList': [
                    {
                      'uri': 'spotify:track:a',
                      'title': 'Song Alpha',
                      'subtitle': 'Artist A',
                      'duration': 180000,
                    },
                    {
                      'uri': 'spotify:track:b',
                      'title': 'Song Beta',
                      'subtitle': 'Artist B',
                      'duration': 210000,
                    },
                  ],
                },
              },
            },
          },
        },
      });

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/embed/track/')) {
          return http.Response(
            '<html><script id="__NEXT_DATA__">$trackEmbedJson</script></html>',
            200,
          );
        }
        if (request.url.path.contains('/embed/playlist/')) {
          return http.Response(
            '<html><script id="__NEXT_DATA__">$playlistEmbedJson</script></html>',
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final ytMock = _MockYoutubeExtractor()
        ..searchResults['sirena'] = const YoutubeSearchMatch(
          url: 'https://www.youtube.com/watch?v=sirena12345',
          title: '3AM - Sirena',
          author: '3AM',
        );
      final queueManager = DownloadQueueManager.isolated(
        youtubeExtractor: ytMock,
        manageForegroundService: false,
      )..setMaxConcurrency(3);
      final bloc = DownloadBloc(
        queueManager: queueManager,
        youtubeExtractor: ytMock,
        spotifyExtractor: SpotifyExtractor(client: mockClient),
        useForegroundIsolate: false,
      );

      // 1. Spotify Track -> resolves onto YouTube formats seamlessly
      bloc.add(
        const FetchMetadataEvent(
          'https://open.spotify.com/track/1111111111111111111111',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(bloc.state.previewMetadata, isNotNull);
      expect(bloc.state.previewMetadata!.title, '3AM - Sirena');
      expect(
        bloc.state.previewMetadata!.url,
        'https://www.youtube.com/watch?v=sirena12345',
      );
      expect(bloc.state.previewMetadata!.platform, 'Spotify → YouTube');

      // 2. Spotify Playlist -> streams items, toggles one off, downloads remaining onto YouTube
      bloc.add(
        const FetchMetadataEvent(
          'https://open.spotify.com/playlist/2222222222222222222222',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(bloc.state.playlistPreview, isNotNull);
      expect(bloc.state.playlistPreview!.items.length, 2);

      bloc.add(const TogglePlaylistItemEvent('spotify:track:a#0'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bloc.state.playlistPreview!.selectedCount, 1);

      bloc.add(
        const EnqueuePlaylistDownloadsEvent(
          mediaType: MediaType.audio,
          audioFormat: AudioFileFormat.mp3,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(queueManager.currentTasks.length, 1);
      expect(queueManager.currentTasks.first.title, 'Artist B - Song Beta');
      expect(queueManager.currentTasks.first.fileExtension, 'mp3');

      await bloc.close();
    });

    testWidgets(
        'HomeTab shows Solo este video / Toda la playlist toggle on mixed links and downloads selected tracks',
        (tester) async {
      final ytMock = _MockYoutubeExtractor();
      final queueManager = DownloadQueueManager.isolated(
        youtubeExtractor: ytMock,
        manageForegroundService: false,
      )..setMaxConcurrency(3);
      final bloc = DownloadBloc(
        queueManager: queueManager,
        youtubeExtractor: ytMock,
        useForegroundIsolate: false,
      );
      final recognitionCubit = MusicRecognitionCubit(
        audioCapture: _StubAudioCapture(),
        recognitionService: ShazamRecognitionService(),
      );

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<DownloadBloc>(create: (_) => bloc),
            BlocProvider<MusicRecognitionCubit>(create: (_) => recognitionCubit),
          ],
          child: MaterialApp(
            theme: VyroTheme.buildDark(),
            home: Scaffold(
              body: HomeTab(onNavigateToQueue: () {}),
            ),
          ),
        ),
      );

      // Simulate pasting mixed video + playlist URL
      await tester.enterText(
        find.byType(TextField),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL123456',
      );
      await tester.tap(find.text('Analizar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Should default to single video AND display mixed toggle
      expect(find.text('Solo este video'), findsOneWidget);
      expect(find.text('Toda la lista'), findsOneWidget);
      expect(find.text('Single Track Title'), findsOneWidget);

      // Switch to Toda la playlist
      await tester.tap(find.text('Toda la lista'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.byType(PlaylistPreviewCard), findsOneWidget);
      expect(find.text('Mi Playlist Favorita'), findsOneWidget);
      expect(find.text('First Playlist Song'), findsOneWidget);
      expect(find.text('Second Playlist Song'), findsOneWidget);
      expect(find.text('Guardar (2)'), findsOneWidget);

      // Deselect first item -> the single top action updates to Guardar (1)
      await tester.tap(find.text('First Playlist Song'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Guardar (1)'), findsOneWidget);

      // Enqueue selected playlist item
      await tester.ensureVisible(find.text('Guardar (1)'));
      await tester.tap(find.text('Guardar (1)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      expect(queueManager.currentTasks.length, 1);
      expect(
        queueManager.currentTasks.first.title,
        'Artist 2 - Second Playlist Song',
      );

      // Advance VyroToast auto-dismiss timer cleanly before tearDown
      await tester.pump(const Duration(seconds: 3));
    });

    test('TaskPersistenceService serializes 10 concurrent pending tasks without drops & protects active queue IDs', () async {
      await TaskPersistenceService.instance.clearAllTasks();

      final futures = List.generate(10, (i) {
        return TaskPersistenceService.instance.addPendingEnqueueTask(
          DownloadTask(
            id: 'concurrent_$i',
            notificationId: 100 + i,
            url: 'https://www.youtube.com/watch?v=vid_${i.toString().padLeft(7, '0')}',
            title: 'Track $i',
            mediaType: MediaType.audio,
            fileExtension: 'mp3',
            createdAt: DateTime(2026, 12, 3),
          ),
        );
      });
      await Future.wait(futures);

      final drained = await TaskPersistenceService.instance.takePendingEnqueueTasks();
      expect(drained.length, 10);
      expect(drained.map((t) => t.id).toSet().length, 10);

      // Ensure addTasks does not downgrade an active/downloading task with same ID
      final qm = DownloadQueueManager.isolated(manageForegroundService: false);
      final activeTask = DownloadTask(
        id: 'dup_active',
        notificationId: 500,
        url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        title: 'Original Active',
        mediaType: MediaType.audio,
        fileExtension: 'mp3',
        status: DownloadStatus.downloading,
        createdAt: DateTime(2026, 12, 3),
      );
      qm.seedTasks([activeTask]);
      qm.addTasks([
        activeTask.copyWith(
          title: 'Stale Duplicate Queued',
          status: DownloadStatus.queued,
        ),
      ]);
      expect(qm.currentTasks.length, 1);
      expect(qm.currentTasks.first.status, DownloadStatus.downloading);
      expect(qm.currentTasks.first.title, 'Original Active');
    });

    test('YoutubeExtractor search normalization strips nbsp, feat tags & multiple artists', () {
      expect(
        YoutubeExtractor.extractPrimaryArtist('KAROL G,\u00A0Judeline,\u00A0rusowsky'),
        'KAROL G',
      );
      expect(
        YoutubeExtractor.extractCoreTrackTitle(
          'Flower In A Hurricane (feat. Tame Impala, SZA) [From GTAVI] - Remastered 2026',
        ),
        'Flower In A Hurricane',
      );
    });

    test('100-track Spotify playlist -> deselect all -> select 3 -> queues all 3 atomically and resolves URLs', () async {
      final trackList = List.generate(
        100,
        (i) => {
          'uri': 'spotify:track:sp_$i',
          'title': 'Cancion Numero $i (feat. Guest $i)',
          'subtitle': 'Artista $i,\u00A0Colaborador $i',
          'duration': 185000,
        },
      );
      final playlistEmbedJson = jsonEncode({
        'props': {
          'pageProps': {
            'state': {
              'data': {
                'entity': {
                  'name': 'Top 100 Mix',
                  'subtitle': 'Spotify',
                  'trackList': trackList,
                },
              },
            },
          },
        },
      });

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/embed/playlist/')) {
          return http.Response(
            '<html><script id="__NEXT_DATA__">$playlistEmbedJson</script></html>',
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final ytMock = _MockYoutubeExtractor();
      final queueManager = DownloadQueueManager.isolated(
        youtubeExtractor: ytMock,
        manageForegroundService: false,
      )..setMaxConcurrency(3);
      final bloc = DownloadBloc(
        queueManager: queueManager,
        youtubeExtractor: ytMock,
        spotifyExtractor: SpotifyExtractor(client: mockClient),
        useForegroundIsolate: false,
      );

      bloc.add(
        const FetchMetadataEvent(
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(bloc.state.playlistPreview?.items.length, 100);
      expect(bloc.state.playlistPreview?.selectedCount, 100);

      // User deselects all 100, then selects 3 specific songs
      bloc.add(const SetAllPlaylistItemsSelectedEvent(false));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bloc.state.playlistPreview?.selectedCount, 0);

      bloc.add(const TogglePlaylistItemEvent('spotify:track:sp_5#5'));
      bloc.add(const TogglePlaylistItemEvent('spotify:track:sp_42#42'));
      bloc.add(const TogglePlaylistItemEvent('spotify:track:sp_88#88'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(bloc.state.playlistPreview?.selectedCount, 3);

      // Enqueue all 3 atomically
      bloc.add(
        const EnqueuePlaylistDownloadsEvent(
          mediaType: MediaType.audio,
          audioFormat: AudioFileFormat.mp3,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(queueManager.currentTasks.length, 3);
      expect(
        queueManager.currentTasks.map((t) => t.title).toList(),
        containsAll([
          contains('Cancion Numero 5'),
          contains('Cancion Numero 42'),
          contains('Cancion Numero 88'),
        ]),
      );
      // Verify all 3 resolved from vyro.search onto YouTube URLs inside DownloadQueueManager
      for (final t in queueManager.currentTasks) {
        expect(t.url, startsWith('https://www.youtube.com/watch?v='));
      }

      await bloc.close();
    });
  });
}
