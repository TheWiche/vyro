import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/downloader/presentation/screens/main_screen.dart';
import 'package:vyro/features/music_player/data/datasources/vyro_audio_player_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';
import 'package:vyro/features/music_recognition/data/datasources/audio_capture_service.dart';
import 'package:vyro/features/music_recognition/data/models/recognized_track.dart';
import 'package:vyro/features/music_recognition/presentation/bloc/music_recognition_cubit.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/shared/navigation/vyro_dock.dart';
import 'package:vyro/shared/navigation/vyro_tv_navigation.dart';
import 'package:vyro/shared/navigation/vyro_desktop_navigation.dart';

class _TvFakePlayerService implements VyroAudioPlayerService {
  final _stateCtrl = StreamController<NativePlayerStateEvent>.broadcast();
  final _remoteCtrl = StreamController<String>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();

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
  }) async => NativePlayerStateEvent(path: path, isPlaying: true);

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
  }) async => NativePlayerStateEvent(path: 'ytm://$videoId', isPlaying: true);

  @override
  Future<List<String>> getCachedVideoIds() async => const [];
  @override
  Future<MusicCacheStats> getMusicCacheStats() async => const MusicCacheStats();
  @override
  Future<void> setMusicCacheLimitMb(int limitMb) async {}
  @override
  Future<void> clearMusicCache() async {}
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
    _stateCtrl.close();
    _remoteCtrl.close();
    _errCtrl.close();
  }
}

class _TvDummyCapture implements AudioCaptureService {
  @override
  Stream<double> get amplitudeStream => const Stream.empty();
  @override
  Stream<Map<String, dynamic>> get floatingCaptureStream =>
      const Stream.empty();
  @override
  Future<bool> canDrawOverlays() async => false;
  @override
  Future<void> cancelCapture() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<bool> isFloatingBubbleActive() async => false;
  @override
  Future<CapturedAudioClip> readCapturedPcmFile(Map<String, dynamic> info) =>
      throw UnimplementedError();
  @override
  Future<bool> requestOverlayPermission() async => false;
  @override
  Future<void> startCapture({int sampleRate = 44100}) async {}
  @override
  Future<bool> startFloatingBubble({bool minimizeApp = true}) async => false;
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    VyroDevice.debugIsTv = true;
  });

  tearDown(() => VyroDevice.debugIsTv = false);

  for (final size in const [
    Size(960, 540),
    Size(1280, 720),
    Size(1920, 1080),
  ]) {
    testWidgets(
      'TV shell renders without overflow and D-pad moves focus at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final playerCubit = MusicPlayerCubit(
          playerService: _TvFakePlayerService(),
          streamResolver: (vid, _) async => PlaybackStreamInfo(
            videoId: vid,
            streamUrl: 'https://cdn.example.com/$vid.m4a',
            userAgent: 'TestUA',
          ),
        );
        final dlBloc = DownloadBloc(
          queueManager: DownloadQueueManager.isolated(
            manageForegroundService: false,
          ),
          useForegroundIsolate: false,
        );
        final recCubit = MusicRecognitionCubit(audioCapture: _TvDummyCapture());
        const track = VyroAudioTrack(
          path: 'ytm://tv_1',
          videoId: 'tv_1',
          title: 'TV Test Track',
          artist: 'VYRO TV Artist',
          durationMs: 215000,
          isOnlineTrack: true,
        );
        await playerCubit.playTrack(track, queue: const [track]);

        final prevOnError = FlutterError.onError;
        final layoutErrors = <String>[];
        FlutterError.onError = (d) {
          final creator = (d.informationCollector?.call() ?? [])
              .map((n) => n.toStringDeep())
              .join(' ')
              .split('\n')
              .first;
          layoutErrors.add('${d.exceptionAsString()} @ $creator');
        };
        await tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider<DownloadBloc>(create: (_) => dlBloc),
              BlocProvider<MusicPlayerCubit>(create: (_) => playerCubit),
              BlocProvider<MusicRecognitionCubit>(create: (_) => recCubit),
            ],
            child: MaterialApp(
              theme: VyroTheme.buildDark(),
              home: MainScreen(onThemeModeChanged: (_) {}),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byType(VyroTvRail), findsOneWidget);
        expect(find.byType(VyroTvNowBar), findsOneWidget);
        expect(find.byType(VyroDock), findsNothing);
        expect(find.byType(VyroDesktopSidebar), findsNothing);
        // TV is a music player: saving by link is not offered.
        expect(find.text('Guardar'), findsNothing);
        final ex = tester.takeException();
        if (ex is FlutterError) {
          debugPrint(ex.diagnostics.map((n) => n.toStringDeep()).join('\n'));
        }
        expect(ex, isNull);

        // Remote navigation: arrows must move focus without throwing.
        for (final key in [
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowRight,
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.arrowLeft,
        ]) {
          await tester.sendKeyEvent(key);
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(tester.takeException(), isNull);
        expect(FocusManager.instance.primaryFocus, isNotNull);

        // Every destination must lay out cleanly at TV sizes.
        for (final label in ['Colección', 'Guardadas', 'Guardar', 'Descubrir']) {
          final target = find.descendant(
            of: find.byType(VyroTvRail),
            matching: find.text(label),
          );
          if (target.evaluate().isEmpty) continue;
          await tester.tap(target.first);
          await tester.pump(const Duration(milliseconds: 500));
          final e = tester.takeException();
          if (e != null) {
            // ignore: avoid_print
            print(
              'EXCEPTION on \'$label\' at ${size.width.toInt()}x${size.height.toInt()}: $e',
            );
          }
          expect(e, isNull, reason: 'layout error on "$label"');
          if (label == 'Guardar') {
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pump(const Duration(milliseconds: 500));
            expect(tester.takeException(), isNull);
          }
        }

        // Full player (listening room) in TV mode.
        await tester.pumpWidget(
          MultiBlocProvider(
            key: const ValueKey('tv_now_playing'),
            providers: [
              BlocProvider<DownloadBloc>.value(value: dlBloc),
              BlocProvider<MusicPlayerCubit>.value(value: playerCubit),
            ],
            child: MaterialApp(
              theme: VyroTheme.buildDark(),
              home: const VyroNowPlayingScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        expect(find.text('TV Test Track'), findsWidgets);
        FlutterError.onError = prevOnError;
        expect(layoutErrors, isEmpty, reason: layoutErrors.join('\n'));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 4));
      },
    );
  }
}
