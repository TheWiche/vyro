import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/data/models/media_metadata.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/downloader/presentation/screens/home_tab.dart';
import 'package:vyro/features/music_recognition/data/datasources/audio_capture_service.dart';
import 'package:vyro/features/music_recognition/data/datasources/shazam_recognition_service.dart';
import 'package:vyro/features/music_recognition/data/models/recognized_track.dart';
import 'package:vyro/features/music_recognition/presentation/bloc/music_recognition_cubit.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab.dart';

Uint8List _generateTonePcm({
  int sampleRate = 44100,
  double durationSeconds = 3.0,
  double amplitude = 0.5,
}) {
  final sampleCount = (sampleRate * durationSeconds).round();
  final data = ByteData(sampleCount * 2);
  for (int i = 0; i < sampleCount; i++) {
    final value =
        (math.sin(2 * math.pi * 440 * i / sampleRate) * 32767 * amplitude)
            .round()
            .clamp(-32768, 32767);
    data.setInt16(i * 2, value, Endian.little);
  }
  return data.buffer.asUint8List();
}

CapturedAudioClip _makeLoudClip({double durationSeconds = 3.0}) {
  final pcm = _generateTonePcm(durationSeconds: durationSeconds, amplitude: 0.45);
  final energy = CapturedAudioClip.analyzePcmEnergy(pcm);
  return CapturedAudioClip(
    pcmBytes: pcm,
    sampleRate: 44100,
    channels: 1,
    duration: Duration(milliseconds: (durationSeconds * 1000).round()),
    rmsLevel: energy.rms,
    peakLevel: energy.peak,
  );
}

class _FakeAudioCaptureService implements AudioCaptureService {
  final StreamController<double> _controller =
      StreamController<double>.broadcast();
  final StreamController<Map<String, dynamic>> _floatingCtrl =
      StreamController<Map<String, dynamic>>.broadcast();

  CapturedAudioClip? clipToReturn;
  int startCount = 0;
  int stopCount = 0;
  int cancelCount = 0;
  bool overlayGranted = true;
  bool bubbleRunning = false;
  bool overlayRequested = false;
  String? lastBubbleResultTitle;
  String? lastBubbleResultUrl;

  @override
  Stream<double> get amplitudeStream => _controller.stream;

  @override
  Stream<Map<String, dynamic>> get floatingCaptureStream =>
      _floatingCtrl.stream;

  void emitAmplitude(double value) {
    if (!_controller.isClosed) _controller.add(value);
  }

  void emitFloatingCapture(Map<String, dynamic> info) {
    if (!_floatingCtrl.isClosed) _floatingCtrl.add(info);
  }

  @override
  Future<void> startCapture({int sampleRate = 44100}) async {
    startCount++;
  }

  @override
  Future<CapturedAudioClip> stopCapture() async {
    stopCount++;
    return clipToReturn ?? _makeLoudClip();
  }

  @override
  Future<CapturedAudioClip> readCapturedPcmFile(
    Map<String, dynamic> info,
  ) async {
    return clipToReturn ?? _makeLoudClip();
  }

  @override
  Future<void> cancelCapture() async {
    cancelCount++;
  }

  @override
  Future<bool> canDrawOverlays() async => overlayGranted;

  @override
  Future<bool> requestOverlayPermission() async {
    overlayRequested = true;
    return true;
  }

  @override
  Future<bool> isFloatingBubbleActive() async => bubbleRunning;

  @override
  Future<bool> startFloatingBubble({bool minimizeApp = true}) async {
    bubbleRunning = true;
    return true;
  }

  @override
  Future<void> stopFloatingBubble() async {
    bubbleRunning = false;
  }

  @override
  Future<void> updateFloatingBubbleResult({
    required String title,
    required String artist,
    String? youtubeUrl,
    String? error,
  }) async {
    lastBubbleResultTitle = title;
    lastBubbleResultUrl = youtubeUrl;
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
    await _floatingCtrl.close();
  }
}

class _FakeYoutubeExtractor extends YoutubeExtractor {
  YoutubeSearchMatch? searchMatch;
  String? lastSearchedArtist;
  String? lastSearchedTitle;
  MediaMetadata? metadataToReturn;

  @override
  Future<YoutubeSearchMatch?> searchTrackOnYoutube(
    String artist,
    String title, {
    Duration? duration,
  }) async {
    lastSearchedArtist = artist;
    lastSearchedTitle = title;
    return searchMatch;
  }

  @override
  Future<MediaMetadata> fetchMetadataProgressive(
    String url, {
    required void Function(MediaMetadata partial) onProgress,
  }) async {
    final meta = metadataToReturn ??
        MediaMetadata(
          url: url,
          title: 'Instant Crush (Official Audio)',
          author: 'Daft Punk',
          platform: 'YouTube',
        );
    onProgress(meta);
    return meta;
  }

  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
  });

  group('CapturedAudioClip & WAV encoding', () {
    test('Detects silent PCM vs loud PCM accurately', () {
      final silentPcm = Uint8List(44100 * 2 * 3); // 3s of zeros
      final silentEnergy = CapturedAudioClip.analyzePcmEnergy(silentPcm);
      final silentClip = CapturedAudioClip(
        pcmBytes: silentPcm,
        duration: const Duration(seconds: 3),
        rmsLevel: silentEnergy.rms,
        peakLevel: silentEnergy.peak,
      );
      expect(silentClip.isSilent, isTrue);

      final loudClip = _makeLoudClip();
      expect(loudClip.isSilent, isFalse);
      expect(loudClip.rmsLevel, greaterThan(0.2));
    });

    test('Builds valid 44-byte RIFF/WAVE header and trims PCM cleanly', () {
      final longClip = _makeLoudClip(durationSeconds: 6.5);
      final trimmed = longClip.trimmedPcmForShazam(maxBytes: 480000);
      expect(trimmed.length, 480000);
      expect(trimmed.length.isEven, isTrue);

      final wav = longClip.toWavBytes(maxPcmBytes: 10000);
      expect(wav.length, 44 + 10000);
      expect(utf8.decode(wav.sublist(0, 4)), 'RIFF');
      expect(utf8.decode(wav.sublist(8, 12)), 'WAVE');
      expect(utf8.decode(wav.sublist(12, 16)), 'fmt ');
      expect(utf8.decode(wav.sublist(36, 40)), 'data');
    });
  });

  group('ShazamRecognitionService', () {
    test('Rejects silent audio BEFORE making any network request', () async {
      int httpCalls = 0;
      final client = MockClient((_) async {
        httpCalls++;
        return http.Response('{}', 200);
      });
      await SettingsService.instance.setShazamApiKey('test-key');

      final service = ShazamRecognitionService(
        httpClient: client,
        youtubeExtractor: _FakeYoutubeExtractor(),
      );

      final silentClip = CapturedAudioClip(
        pcmBytes: Uint8List(44100 * 2 * 3),
        duration: const Duration(seconds: 3),
        rmsLevel: 0.0,
        peakLevel: 0.0,
      );

      await expectLater(
        () => service.recognizeAudio(silentClip),
        throwsA(
          isA<RecognitionException>().having(
            (e) => e.type,
            'type',
            RecognitionErrorType.silentAudio,
          ),
        ),
      );
      expect(httpCalls, 0);
      expect(SettingsService.instance.getRecognitionUsageCount(), 0);
    });

    test('Parses direct YouTube URL from ShazamAPI JSON without fallback search',
        () async {
      final fakeYt = _FakeYoutubeExtractor();
      final client = MockClient((request) async {
        expect(request.headers['x-rapidapi-key'], 'my-key');
        expect(request.headers['x-rapidapi-host'], 'shazam.p.rapidapi.com');
        return http.Response(
          jsonEncode({
            'matches': [
              {'id': '1'}
            ],
            'track': {
              'title': 'Instant Crush',
              'subtitle': 'Daft Punk',
              'images': {
                'coverarthq': 'https://example.com/cover.jpg',
              },
              'genres': {'primary': 'Electronic'},
              'youtubeurl': {
                'caption': 'Daft Punk - Instant Crush',
                'actions': [
                  {
                    'name': 'weburl',
                    'uri': 'https://www.youtube.com/watch?v=a5uQMwRMHcs&si=abc',
                  }
                ],
              },
            },
          }),
          200,
        );
      });

      await SettingsService.instance.setShazamApiKey('my-key');
      final service = ShazamRecognitionService(
        httpClient: client,
        youtubeExtractor: fakeYt,
      );

      final track = await service.recognizeAudio(_makeLoudClip());
      expect(track.title, 'Instant Crush');
      expect(track.artist, 'Daft Punk');
      expect(track.genre, 'Electronic');
      expect(track.coverArtUrl, 'https://example.com/cover.jpg');
      expect(track.youtubeUrl, 'https://www.youtube.com/watch?v=a5uQMwRMHcs');
      expect(track.source, 'shazam_direct');
      expect(fakeYt.lastSearchedTitle, isNull);
      expect(SettingsService.instance.getRecognitionUsageCount(), 1);
    });

    test('Falls back to YouTube search when Shazam JSON lacks direct watch URL',
        () async {
      final fakeYt = _FakeYoutubeExtractor()
        ..searchMatch = const YoutubeSearchMatch(
          url: 'https://www.youtube.com/watch?v=4NRXx6U8ABQ',
          title: 'The Weeknd - Blinding Lights (Official Audio)',
          author: 'The Weeknd',
        );

      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'track': {
              'title': 'Blinding Lights',
              'subtitle': 'The Weeknd',
              'providers': [
                {
                  'type': 'YOUTUBEMUSIC',
                  'uri':
                      'https://music.youtube.com/search?q=Blinding+Lights&feature=shazam',
                }
              ],
            },
          }),
          200,
        );
      });

      await SettingsService.instance.setShazamApiKey('my-key');
      final service = ShazamRecognitionService(
        httpClient: client,
        youtubeExtractor: fakeYt,
      );

      final track = await service.recognizeAudio(_makeLoudClip());
      expect(track.youtubeUrl, 'https://www.youtube.com/watch?v=4NRXx6U8ABQ');
      expect(track.source, 'youtube_search');
      expect(fakeYt.lastSearchedArtist, 'The Weeknd');
      expect(fakeYt.lastSearchedTitle, 'Blinding Lights');
    });

    test('Supports Shazam API Free multipart upload_file and nested matches[0].track',
        () async {
      final fakeYt = _FakeYoutubeExtractor()
        ..searchMatch = const YoutubeSearchMatch(
          url: 'https://www.youtube.com/watch?v=kJQP7kiw5Fk',
          title: 'Luis Fonsi - Despacito',
          author: 'Luis Fonsi',
        );

      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://shazam-api-free.p.rapidapi.com/shazam/recognize/',
        );
        expect(
          request.headers['x-rapidapi-host'],
          'shazam-api-free.p.rapidapi.com',
        );
        expect(
          latin1.decode(request.bodyBytes).contains('name="upload_file"'),
          isTrue,
        );
        return http.Response(
          jsonEncode({
            'matches': [
              {
                'track': {
                  'title': 'Despacito',
                  'subtitle': 'Luis Fonsi',
                  'images': {
                    'coverart': 'https://example.com/despacito.jpg',
                  },
                },
              }
            ],
          }),
          200,
        );
      });

      await SettingsService.instance.setShazamApiKey('my-key');
      await SettingsService.instance
          .setShazamProvider(ShazamApiProvider.rapidApiShazamFree);
      final service = ShazamRecognitionService(
        httpClient: client,
        youtubeExtractor: fakeYt,
      );

      final track = await service.recognizeAudio(_makeLoudClip());
      expect(track.title, 'Despacito');
      expect(track.artist, 'Luis Fonsi');
      expect(track.coverArtUrl, 'https://example.com/despacito.jpg');
      expect(track.youtubeUrl, 'https://www.youtube.com/watch?v=kJQP7kiw5Fk');
    });

    test('Parses shazam-api-free real result.track envelope accurately', () {
      final parsed = ShazamRecognitionService.parseShazamResponse({
        'status': true,
        'result': {
          'matches': [
            {'id': '624285468', 'offset': 148.98}
          ],
          'location': {'accuracy': 0.01},
          'timestamp': 887536158,
          'track': {
            'layout': '5',
            'type': 'MUSIC',
            'key': '503576063',
            'title': 'Blinding Lights',
            'subtitle': 'The Weeknd',
            'images': {
              'coverart': 'https://example.com/blinding.jpg',
              'coverarthq': 'https://example.com/blinding_hq.jpg',
            },
            'share': {
              'href': 'https://www.shazam.com/track/503576063/blinding-lights',
            },
          },
        },
      });

      expect(parsed, isNotNull);
      expect(parsed!.title, 'Blinding Lights');
      expect(parsed.artist, 'The Weeknd');
      expect(parsed.coverArtUrl, 'https://example.com/blinding_hq.jpg');
      expect(
        parsed.shazamUrl,
        'https://www.shazam.com/track/503576063/blinding-lights',
      );
    });

    test('Parses YouTube Innertube JSON search results cleanly', () {
      final results = YoutubeExtractor.parseInnertubeSearchResults({
        'contents': {
          'twoColumnSearchResultsRenderer': {
            'primaryContents': {
              'sectionListRenderer': {
                'contents': [
                  {
                    'itemSectionRenderer': {
                      'contents': [
                        {
                          'videoRenderer': {
                            'videoId': 'kJQP7kiw5Fk',
                            'title': {
                              'runs': [
                                {'text': 'Luis Fonsi - Despacito ft. Daddy Yankee'}
                              ]
                            },
                            'ownerText': {
                              'runs': [
                                {'text': 'Luis Fonsi'}
                              ]
                            },
                            'lengthText': {'simpleText': '4:42'},
                          },
                        },
                        {
                          'videoRenderer': {
                            'videoId': 'live1234567',
                            'title': {
                              'runs': [
                                {'text': 'Despacito Live Stream'}
                              ]
                            },
                            'badges': [
                              {
                                'metadataBadgeRenderer': {
                                  'style': 'BADGE_STYLE_TYPE_LIVE_NOW'
                                }
                              }
                            ],
                          },
                        },
                      ],
                    },
                  }
                ],
              },
            },
          },
        },
      });

      expect(results.length, 1);
      expect(results.first.url, 'https://www.youtube.com/watch?v=kJQP7kiw5Fk');
      expect(results.first.title, 'Luis Fonsi - Despacito ft. Daddy Yankee');
      expect(results.first.duration, const Duration(minutes: 4, seconds: 42));
    });

    test('Maps HTTP 429 quota exceeded and empty match clearly', () async {
      await SettingsService.instance.setShazamApiKey('my-key');
      final quotaService = ShazamRecognitionService(
        httpClient: MockClient((_) async => http.Response('Too Many', 429)),
        youtubeExtractor: _FakeYoutubeExtractor(),
      );

      await expectLater(
        () => quotaService.recognizeAudio(_makeLoudClip()),
        throwsA(
          isA<RecognitionException>().having(
            (e) => e.type,
            'type',
            RecognitionErrorType.quotaExceeded,
          ),
        ),
      );

      final noMatchService = ShazamRecognitionService(
        httpClient: MockClient((_) async => http.Response('{"matches":[]}', 200)),
        youtubeExtractor: _FakeYoutubeExtractor(),
      );

      await expectLater(
        () => noMatchService.recognizeAudio(_makeLoudClip()),
        throwsA(
          isA<RecognitionException>().having(
            (e) => e.type,
            'type',
            RecognitionErrorType.noMatch,
          ),
        ),
      );
    });
  });

  group('MusicRecognitionCubit', () {
    test('Emits missingApiKey error when no RapidAPI key is configured',
        () async {
      final cubit = MusicRecognitionCubit(
        audioCapture: _FakeAudioCaptureService(),
        recognitionService: ShazamRecognitionService(
          httpClient: MockClient((_) async => http.Response('{}', 200)),
          youtubeExtractor: _FakeYoutubeExtractor(),
        ),
        requestMicPermission: () async => PermissionStatus.granted,
      );

      await cubit.startListening();
      expect(cubit.state.status, RecognitionStatus.error);
      expect(cubit.state.errorType, RecognitionErrorType.missingApiKey);
      await cubit.close();
    });

    test('Emits permissionDenied when user denies microphone access', () async {
      await SettingsService.instance.setShazamApiKey('my-key');
      final cubit = MusicRecognitionCubit(
        audioCapture: _FakeAudioCaptureService(),
        recognitionService: ShazamRecognitionService(
          httpClient: MockClient((_) async => http.Response('{}', 200)),
          youtubeExtractor: _FakeYoutubeExtractor(),
        ),
        requestMicPermission: () async => PermissionStatus.denied,
      );

      await cubit.startListening();
      expect(cubit.state.status, RecognitionStatus.error);
      expect(cubit.state.errorType, RecognitionErrorType.permissionDenied);
      await cubit.close();
    });

    test('Transitions idle -> recording -> analyzing -> success and prevents duplicate calls',
        () async {
      await SettingsService.instance.setShazamApiKey('my-key');
      final fakeCapture = _FakeAudioCaptureService();
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'track': {
              'title': 'Get Lucky',
              'subtitle': 'Daft Punk',
              'youtubeurl': {
                'actions': [
                  {'uri': 'https://www.youtube.com/watch?v=5NV6Rdv1a3I'}
                ],
              },
            },
          }),
          200,
        );
      });

      final cubit = MusicRecognitionCubit(
        audioCapture: fakeCapture,
        recognitionService: ShazamRecognitionService(
          httpClient: client,
          youtubeExtractor: _FakeYoutubeExtractor(),
        ),
        requestMicPermission: () async => PermissionStatus.granted,
        recordingDurationSeconds: 0.3,
      );

      await cubit.startListening();
      expect(cubit.state.status, RecognitionStatus.recording);

      // Duplicate trigger while recording must be ignored.
      await cubit.startListening();
      expect(fakeCapture.startCount, 1);

      fakeCapture.emitAmplitude(0.75);
      await cubit.stopAndAnalyze();

      expect(cubit.state.status, RecognitionStatus.success);
      expect(cubit.state.recognizedTrack?.title, 'Get Lucky');
      expect(
        cubit.state.recognizedTrack?.youtubeUrl,
        'https://www.youtube.com/watch?v=5NV6Rdv1a3I',
      );
      expect(cubit.state.history.length, 1);

      await cubit.clearHistory();
      expect(cubit.state.history, isEmpty);
      await cubit.close();
    });

    test('cancelListening stops capture and returns to idle', () async {
      await SettingsService.instance.setShazamApiKey('my-key');
      final fakeCapture = _FakeAudioCaptureService();
      final cubit = MusicRecognitionCubit(
        audioCapture: fakeCapture,
        recognitionService: ShazamRecognitionService(
          httpClient: MockClient((_) async => http.Response('{}', 200)),
          youtubeExtractor: _FakeYoutubeExtractor(),
        ),
        requestMicPermission: () async => PermissionStatus.granted,
      );

      await cubit.startListening();
      expect(cubit.state.status, RecognitionStatus.recording);

      await cubit.cancelListening();
      expect(cubit.state.status, RecognitionStatus.idle);
      expect(fakeCapture.cancelCount, 1);
      await cubit.close();
    });

    test('Smart auto-stop triggers early (~3.0s) when clear sustained audio is detected',
        () async {
      await SettingsService.instance.setShazamApiKey('my-key');
      final fakeCapture = _FakeAudioCaptureService();
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'status': true,
            'result': {
              'track': {
                'title': 'Sirena',
                'subtitle': '3AM',
                'youtubeurl': {
                  'actions': [
                    {'uri': 'https://www.youtube.com/watch?v=abc123def45'}
                  ],
                },
              },
            },
          }),
          200,
        );
      });

      final cubit = MusicRecognitionCubit(
        audioCapture: fakeCapture,
        recognitionService: ShazamRecognitionService(
          httpClient: client,
          youtubeExtractor: _FakeYoutubeExtractor(),
        ),
        requestMicPermission: () async => PermissionStatus.granted,
        recordingDurationSeconds: 4.5,
      );

      await cubit.startListening();
      expect(cubit.state.status, RecognitionStatus.recording);

      for (int i = 0; i < 15; i++) {
        fakeCapture.emitAmplitude(0.45);
      }

      await Future<void>.delayed(const Duration(milliseconds: 3250));
      expect(cubit.state.status, RecognitionStatus.success);
      expect(cubit.state.recognizedTrack?.title, 'Sirena');
      await cubit.close();
    });
  });

  group('Music Recognition UI Integration', () {
    testWidgets('HomeTab displays Escuchar button and loads recognized track URL',
        (tester) async {
      await SettingsService.instance.setShazamApiKey('my-key');
      final fakeYt = _FakeYoutubeExtractor();
      final downloadBloc = DownloadBloc(
        queueManager: DownloadQueueManager.instance,
        youtubeExtractor: fakeYt,
        useForegroundIsolate: false,
      );

      final fakeCapture = _FakeAudioCaptureService();
      final cubit = MusicRecognitionCubit(
        audioCapture: fakeCapture,
        recognitionService: ShazamRecognitionService(
          httpClient: MockClient((_) async {
            return http.Response(
              jsonEncode({
                'track': {
                  'title': 'Midnight City',
                  'subtitle': 'M83',
                  'youtubeurl': {
                    'actions': [
                      {'uri': 'https://www.youtube.com/watch?v=dX3k_QDnzHE'}
                    ],
                  },
                },
              }),
              200,
            );
          }),
          youtubeExtractor: fakeYt,
        ),
        requestMicPermission: () async => PermissionStatus.granted,
        recordingDurationSeconds: 6.0,
      );

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<DownloadBloc>(create: (_) => downloadBloc),
            BlocProvider<MusicRecognitionCubit>(create: (_) => cubit),
          ],
          child: MaterialApp(
            theme: VyroTheme.buildDark(),
            home: Scaffold(
              body: HomeTab(onNavigateToQueue: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reconocer una canción'), findsOneWidget);
      expect(find.text('Analizar'), findsOneWidget);

      await tester.tap(find.text('Reconocer una canción'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Escuchando…'), findsOneWidget);
      expect(find.text('Burbuja flotante para otras apps'), findsOneWidget);
      expect(find.textContaining('consultas este mes'), findsNothing);
      expect(find.text('Audio del celular'), findsNothing);
      expect(cubit.state.status, RecognitionStatus.recording);

      // Toggle Pop-Up VYRO floating bubble (uses mic FGS + overlay, zero screen projection)
      await tester.ensureVisible(find.text('Burbuja flotante para otras apps'));
      await tester.tap(find.text('Burbuja flotante para otras apps'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      expect(cubit.state.floatingBubbleActive, isTrue);
      expect(fakeCapture.bubbleRunning, isTrue);
      expect(find.text('Desactivar burbuja flotante'), findsOneWidget);

      // Simulate floating bubble capture completing from another app
      fakeCapture.emitFloatingCapture({'path': '/tmp/bubble.pcm'});
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(fakeCapture.lastBubbleResultTitle, 'Midnight City');
      expect(
        fakeCapture.lastBubbleResultUrl,
        'https://www.youtube.com/watch?v=dX3k_QDnzHE',
      );
      expect(find.text('Midnight City'), findsWidgets);
      expect(find.text('Descargar'), findsOneWidget);
      expect(find.text('Formatos'), findsOneWidget);

      // Tap "Ver formatos" to close the sheet cleanly and inspect HomeTab options
      await tester.ensureVisible(find.text('Formatos'));
      await tester.tap(find.text('Formatos'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('https://www.youtube.com/watch?v=dX3k_QDnzHE'),
        findsOneWidget,
      );
      expect(find.text('Instant Crush (Official Audio)'), findsOneWidget);
    });

    testWidgets('SettingsTab renders Shazam recognition configuration section',
        (tester) async {
      await SettingsService.instance.setShazamApiKey('abcd1234efgh');

      await tester.pumpWidget(
        MaterialApp(
          theme: VyroTheme.buildDark(),
          home: Scaffold(
            body: SettingsTab(
              currentThemeMode: ThemeMode.dark,
              onThemeModeChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Reconocimiento Musical (Shazam)'),
        300,
        // The settings search field has its own (inner) Scrollable.
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('Motor ShazamAPI'), findsOneWidget);
      expect(find.text('RapidAPI Key (ShazamAPI)'), findsOneWidget);
      expect(find.text('Configurada · ••••efgh'), findsOneWidget);
      expect(find.text('Consultas este mes'), findsNothing);
    });
  });
}
