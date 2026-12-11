import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/app_update_service.dart';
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
import 'package:vyro/shared/navigation/vyro_dock.dart';
import 'package:vyro/shared/navigation/vyro_desktop_now_panel.dart';
import 'package:vyro/shared/navigation/vyro_desktop_navigation.dart';

class _DesktopFakePlayerService implements VyroAudioPlayerService {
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
  }) async =>
      NativePlayerStateEvent(path: path, isPlaying: true);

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
  }) async =>
      NativePlayerStateEvent(path: 'ytm://$videoId', isPlaying: true);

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
    _stateCtrl.close();
    _remoteCtrl.close();
    _errCtrl.close();
  }
}

class _DummyCapture implements AudioCaptureService {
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
  });

  test('AppUpdateService picks Windows installer .exe on windows-x64', () {
    const assets = [
      VyroUpdateAsset(
        name: 'vyro_v3.4.0_arm64.apk',
        downloadUrl: 'https://example.com/arm64.apk',
        sizeBytes: 22000000,
      ),
      VyroUpdateAsset(
        name: 'vyro_v3.4.0_universal.apk',
        downloadUrl: 'https://example.com/universal.apk',
        sizeBytes: 60000000,
      ),
      VyroUpdateAsset(
        name: 'vyro_v3.4.0_windows_x64_setup.exe',
        downloadUrl: 'https://example.com/setup.exe',
        sizeBytes: 38000000,
      ),
    ];

    final winPick = AppUpdateService.selectBestPackageAsset(
      assets,
      const ['windows-x64'],
    );
    expect(winPick?.name, 'vyro_v3.4.0_windows_x64_setup.exe');

    final androidPick = AppUpdateService.selectBestPackageAsset(
      assets,
      const ['arm64-v8a'],
      isWindows: false,
    );
    expect(androidPick?.name, 'vyro_v3.4.0_arm64.apk');
  });

  testWidgets(
      'MainScreen and VyroNowPlayingScreen render responsive desktop shell at 1280x800',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final queueManager = DownloadQueueManager.isolated(
      manageForegroundService: false,
    );
    final playerCubit = MusicPlayerCubit(
      playerService: _DesktopFakePlayerService(),
      streamResolver: (vid, _) async => PlaybackStreamInfo(
        videoId: vid,
        streamUrl: 'https://cdn.example.com/$vid.m4a',
        userAgent: 'TestUA',
      ),
    );
    final dlBloc = DownloadBloc(
      queueManager: queueManager,
      useForegroundIsolate: false,
    );
    final recCubit = MusicRecognitionCubit(audioCapture: _DummyCapture());

    await playerCubit.playTrack(
      const VyroAudioTrack(
        path: 'ytm://desk_1',
        videoId: 'desk_1',
        title: 'Desktop Test Track',
        artist: 'VYRO Desktop Artist',
        durationMs: 215000,
        isOnlineTrack: true,
      ),
      queue: const [
        VyroAudioTrack(
          path: 'ytm://desk_1',
          videoId: 'desk_1',
          title: 'Desktop Test Track',
          artist: 'VYRO Desktop Artist',
          durationMs: 215000,
          isOnlineTrack: true,
        ),
      ],
    );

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

    expect(find.byType(VyroDesktopSidebar), findsOneWidget);
    // >= 1240px: persistent Now panel replaces the bottom player bar.
    expect(find.byType(VyroDesktopNowPanel), findsOneWidget);
    expect(find.byType(VyroDesktopPlayerBar), findsNothing);
    expect(find.byType(VyroDock), findsNothing);
    expect(
      find.descendant(
        of: find.byType(VyroDesktopNowPanel),
        matching: find.text('Desktop Test Track'),
      ),
      findsOneWidget,
    );
    expect(find.text('Desktop Test Track'), findsWidgets);

    await tester.pumpWidget(
      MultiBlocProvider(
        key: const ValueKey('now_playing_desktop_tree'),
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
    await tester.pump();

    expect(find.text('Desktop Test Track'), findsWidgets);
    expect(find.text('A continuación'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
