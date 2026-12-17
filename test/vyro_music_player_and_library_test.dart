import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/data/models/download_task.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/downloader/presentation/screens/downloads_tab.dart';
import 'package:vyro/features/downloader/presentation/screens/library_tab.dart';
import 'package:vyro/features/music_player/data/datasources/vyro_audio_player_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/music_tab.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';
import 'package:vyro/features/music_player/presentation/widgets/vyro_equalizer_sheet.dart';
import 'package:vyro/features/music_player/presentation/widgets/vyro_mini_player.dart';

class _FakeAudioPlayerService implements VyroAudioPlayerService {
  final StreamController<NativePlayerStateEvent> _ctrl =
      StreamController<NativePlayerStateEvent>.broadcast();
  final StreamController<String> _remoteCtrl =
      StreamController<String>.broadcast();
  final StreamController<String> _errCtrl =
      StreamController<String>.broadcast();

  String? lastPlayedPath;
  String? lastPlayedTitle;
  bool paused = false;
  bool resumed = false;
  Duration? lastSeek;
  List<VyroAudioTrack> scannedTracks = const [];
  List<String> cachedVideoIds = const [];
  int cacheLimitMb = 500;
  int cacheSizeBytes = 0;

  bool eqEnabled = false;
  List<int> eqBands = [0, 0, 0, 0, 0];
  int bassStrength = 0;
  int virtualizerStrength = 0;
  int loudnessGainMb = 0;
  double playbackSpeed = 1.0;

  void emitRemoteCommand(String command) => _remoteCtrl.add(command);

  @override
  Stream<NativePlayerStateEvent> get stateStream => _ctrl.stream;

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
    lastPlayedPath = path;
    lastPlayedTitle = title;
    final ev = NativePlayerStateEvent(
      path: path,
      isPlaying: true,
      position: Duration.zero,
      duration: durationMs > 0
          ? Duration(milliseconds: durationMs)
          : const Duration(minutes: 3, seconds: 40),
    );
    _ctrl.add(ev);
    return ev;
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
    final vPath = 'ytm://$videoId';
    lastPlayedPath = vPath;
    lastPlayedTitle = title;
    final ev = NativePlayerStateEvent(
      path: vPath,
      isPlaying: true,
      isBuffering: false,
      position: Duration.zero,
      duration: durationMs > 0
          ? Duration(milliseconds: durationMs)
          : const Duration(minutes: 3, seconds: 20),
    );
    _ctrl.add(ev);
    return ev;
  }

  @override
  Future<List<String>> getCachedVideoIds() async => cachedVideoIds;

  @override
  Future<MusicCacheStats> getMusicCacheStats() async => MusicCacheStats(
    sizeBytes: cacheSizeBytes,
    limitMb: cacheLimitMb,
    count: cachedVideoIds.length,
  );

  @override
  Future<void> setMusicCacheLimitMb(int limitMb) async {
    cacheLimitMb = limitMb;
  }

  @override
  Future<void> clearMusicCache() async {
    cachedVideoIds = const [];
    cacheSizeBytes = 0;
  }

  @override
  Future<void> prefetchStream({
    required String videoId,
    required String streamUrl,
    String? userAgent,
    int maxBytes = 196608,
  }) async {}

  @override
  Future<NativePlayerStateEvent> pause() async {
    paused = true;
    final ev = NativePlayerStateEvent(
      path: lastPlayedPath,
      isPlaying: false,
      position: const Duration(seconds: 12),
      duration: const Duration(minutes: 3, seconds: 40),
    );
    _ctrl.add(ev);
    return ev;
  }

  @override
  Future<NativePlayerStateEvent> resume() async {
    resumed = true;
    final ev = NativePlayerStateEvent(
      path: lastPlayedPath,
      isPlaying: true,
      position: const Duration(seconds: 12),
      duration: const Duration(minutes: 3, seconds: 40),
    );
    _ctrl.add(ev);
    return ev;
  }

  @override
  Future<NativePlayerStateEvent> seekTo(Duration position) async {
    lastSeek = position;
    return NativePlayerStateEvent(
      path: lastPlayedPath,
      isPlaying: true,
      position: position,
      duration: const Duration(minutes: 3, seconds: 40),
    );
  }

  @override
  Future<NativePlayerStateEvent> stop() async => const NativePlayerStateEvent();

  @override
  Future<List<VyroAudioTrack>> scanDirectories(
    List<String> directories,
  ) async => scannedTracks;

  @override
  Future<VyroAudioTrack?> readMetadata(String path) async => null;

  EqualizerHardwareInfo _currentEqInfo() => EqualizerHardwareInfo(
    enabled: eqEnabled,
    bandLevelsMb: List<int>.from(eqBands),
    bassStrength: bassStrength,
    virtualizerStrength: virtualizerStrength,
    loudnessGainMb: loudnessGainMb,
    playbackSpeed: playbackSpeed,
  );

  @override
  Future<EqualizerHardwareInfo> getEqualizerInfo() async => _currentEqInfo();

  @override
  Future<EqualizerHardwareInfo> setEqualizerEnabled(bool enabled) async {
    eqEnabled = enabled;
    return _currentEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setEqualizerBand(int band, int levelMb) async {
    if (band >= 0 && band < eqBands.length) eqBands[band] = levelMb;
    return _currentEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setAllEqualizerBands(List<int> levelsMb) async {
    eqBands = List<int>.from(levelsMb);
    return _currentEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setBassBoost(int strength) async {
    bassStrength = strength;
    return _currentEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setVirtualizer(int strength) async {
    virtualizerStrength = strength;
    return _currentEqInfo();
  }

  @override
  Future<EqualizerHardwareInfo> setLoudnessGain(int gainMb) async {
    loudnessGainMb = gainMb;
    return _currentEqInfo();
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    playbackSpeed = speed;
  }

  @override
  void dispose() {
    _ctrl.close();
    _remoteCtrl.close();
    _errCtrl.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VYRO Internal Music Player, Equalizer & Library', () {
    late _FakeAudioPlayerService fakePlayer;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SettingsService.instance.initialize();
      await SettingsService.instance.reload();
      fakePlayer = _FakeAudioPlayerService();
    });

    test(
      'MusicPlayerCubit plays track, toggles play/pause, shuffle, repeat, favorites, EQ & speed',
      () async {
        const t1 = VyroAudioTrack(
          path: '/storage/Download/VYRO/Audio/song1.mp3',
          title: 'Lost in Dreams',
          artist: 'The Mindight',
          durationMs: 220000,
        );
        const t2 = VyroAudioTrack(
          path: '/storage/Download/VYRO/Audio/song2.mp3',
          title: 'Night Drive',
          artist: 'VYRO Synth',
          durationMs: 185000,
        );
        fakePlayer.scannedTracks = [t1, t2];

        final cubit = MusicPlayerCubit(playerService: fakePlayer);
        await cubit.refreshLibrary();
        expect(cubit.state.libraryTracks.length, 2);

        await cubit.playTrack(t1, queue: [t1, t2]);
        expect(fakePlayer.lastPlayedPath, t1.path);
        expect(cubit.state.currentTrack?.title, 'Lost in Dreams');
        expect(cubit.state.isPlaying, isTrue);

        await cubit.togglePlayPause();
        expect(fakePlayer.paused, isTrue);
        expect(cubit.state.isPlaying, isFalse);

        await cubit.nextTrack();
        expect(fakePlayer.lastPlayedPath, t2.path);
        expect(fakePlayer.lastPlayedTitle, t2.title);
        expect(cubit.state.currentTrack?.title, 'Night Drive');

        await cubit.seekTo(const Duration(seconds: 75));
        expect(fakePlayer.lastSeek, const Duration(seconds: 75));
        expect(cubit.state.position, const Duration(seconds: 75));

        // First 'previous' at >3s resets to 0:00; second switches to previous track
        fakePlayer.emitRemoteCommand('previous');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.position, Duration.zero);

        fakePlayer.emitRemoteCommand('previous');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(fakePlayer.lastPlayedPath, t1.path);
        expect(cubit.state.currentTrack?.title, 'Lost in Dreams');

        fakePlayer.emitRemoteCommand('next');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(fakePlayer.lastPlayedPath, t2.path);

        await cubit.toggleFavorite(t2.path);
        expect(cubit.state.favoritePaths, contains(t2.path));

        cubit.toggleShuffle();
        expect(cubit.state.shuffleEnabled, isTrue);

        cubit.cycleRepeatMode();
        expect(cubit.state.repeatMode, VyroRepeatMode.all);

        // Equalizer presets, custom band, DSP effects & speed persistence
        final rockPreset = kVyroEqualizerPresets.firstWhere(
          (p) => p.name == 'Rock',
        );
        await cubit.applyEqualizerPreset(rockPreset);
        expect(cubit.state.equalizerEnabled, isTrue);
        expect(cubit.state.equalizerPresetName, 'Rock');
        expect(fakePlayer.eqEnabled, isTrue);
        expect(fakePlayer.bassStrength, rockPreset.recommendedBass);

        await cubit.setEqualizerBand(0, 600);
        expect(cubit.state.equalizerPresetName, 'Personalizado');
        expect(cubit.state.eqBandLevelsMb[0], 600);

        await cubit.setLoudnessGain(800);
        expect(cubit.state.loudnessGainMb, 800);

        await cubit.setPlaybackSpeed(1.25);
        expect(cubit.state.playbackSpeed, 1.25);
        expect(fakePlayer.playbackSpeed, 1.25);

        cubit.setSleepAfterCurrentTrack(true);
        expect(cubit.state.hasSleepTimerActive, isTrue);

        await cubit.resetEqualizer();
        expect(cubit.state.equalizerPresetName, 'Plano');
        expect(cubit.state.bassBoostStrength, 0);

        await cubit.close();
      },
    );

    testWidgets(
      'MusicTab renders unclipped sections at 360px width & opens Equalizer DSP sheet',
      (tester) async {
        const track = VyroAudioTrack(
          path: '/storage/Download/VYRO/Audio/song1.mp3',
          title: 'Lost in Dreams',
          artist: 'The Mindight',
          durationMs: 232000,
        );
        fakePlayer.scannedTracks = [track];

        final queueManager = DownloadQueueManager.isolated(
          manageForegroundService: false,
        );
        final downloadBloc = DownloadBloc(
          queueManager: queueManager,
          useForegroundIsolate: false,
        );
        final playerCubit = MusicPlayerCubit(playerService: fakePlayer);
        await playerCubit.refreshLibrary();
        await playerCubit.playTrack(track, queue: [track]);

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider<DownloadBloc>(create: (_) => downloadBloc),
              BlocProvider<MusicPlayerCubit>(create: (_) => playerCubit),
            ],
            child: MaterialApp(
              theme: VyroTheme.buildDark(),
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: MusicTab(onGoToDownloads: () {}, onListenMusic: () {}),
                  bottomNavigationBar: VyroMiniPlayer(
                    onOpenFullPlayer: () => VyroNowPlayingScreen.open(ctx),
                  ),
                ),
              ),
            ),
          ),
        );
        // A track is playing, so the pulse glyph animates continuously and
        // pumpAndSettle would never settle: advance time explicitly instead.
        Future<void> settle() => tester.pump(const Duration(milliseconds: 600));
        await settle();

        // Discover section: editorial header, no clipping at 360px
        expect(find.text('Descubrir'), findsOneWidget);
        expect(find.text('Reproductor'), findsNothing);
        expect(tester.takeException(), isNull);

        // Collection section: unclipped editorial sub-tabs
        await tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider<DownloadBloc>(create: (_) => downloadBloc),
              BlocProvider<MusicPlayerCubit>(create: (_) => playerCubit),
            ],
            child: MaterialApp(
              theme: VyroTheme.buildDark(),
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: MusicTab(
                    section: VyroMusicSection.collection,
                    onGoToDownloads: () {},
                    onListenMusic: () {},
                  ),
                  bottomNavigationBar: VyroMiniPlayer(
                    onOpenFullPlayer: () => VyroNowPlayingScreen.open(ctx),
                  ),
                ),
              ),
            ),
          ),
        );
        await settle();
        expect(find.text('Favoritos'), findsOneWidget);
        expect(find.text('Listas'), findsOneWidget);
        expect(find.text('Recientes'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Open standalone VyroNowPlayingScreen cleanly via VyroMiniPlayer
        await tester.tap(find.byType(VyroMiniPlayer));
        await settle();
        await settle();

        // Player metadata & secondary option controls inside standalone player
        expect(find.text('Lost in Dreams'), findsOneWidget);
        expect(find.text('The Mindight'), findsOneWidget);
        expect(find.byTooltip('Ecualizador'), findsOneWidget);
        expect(find.byTooltip('Guardar en lista'), findsOneWidget);

        // Open Equalizer sheet
        await tester.tap(find.byTooltip('Ecualizador'));
        await settle();
        await settle();

        expect(find.byType(VyroEqualizerSheet), findsOneWidget);
        expect(find.text('Ecualizador'), findsOneWidget);
        expect(find.text('Bass Boost'), findsOneWidget);
        expect(find.text('Refuerzo de graves'), findsOneWidget);

        await tester.tap(find.text('Bass Boost'));
        await settle();
        expect(playerCubit.state.equalizerEnabled, isTrue);
        expect(playerCubit.state.equalizerPresetName, 'Bass Boost');
      },
    );

    testWidgets('DownloadsTab & LibraryTab filter cleanly', (tester) async {
      final queueManager = DownloadQueueManager.isolated(
        manageForegroundService: false,
      );
      queueManager.seedTasks([
        DownloadTask(
          id: 'c1',
          notificationId: 1,
          url: 'https://youtube.com/watch?v=1',
          title: 'Cancion Favorita',
          author: 'Artist A',
          mediaType: MediaType.audio,
          fileExtension: 'mp3',
          savedPath: '/tmp/cancion.mp3',
          totalBytes: 5300000,
          downloadedBytes: 5300000,
          status: DownloadStatus.completed,
          createdAt: DateTime(2026, 12, 1),
          completedAt: DateTime(2026, 12, 1),
        ),
      ]);

      final downloadBloc = DownloadBloc(
        queueManager: queueManager,
        useForegroundIsolate: false,
      );
      final playerCubit = MusicPlayerCubit(playerService: fakePlayer);
      fakePlayer.scannedTracks = const [
        VyroAudioTrack(
          path: '/storage/emulated/0/Music/cancion.mp3',
          title: 'Cancion Favorita',
          artist: 'Artista desconocido',
          sizeBytes: 5300000,
        ),
        VyroAudioTrack(
          path: '/storage/emulated/0/Music/broken_zero.m4a',
          title: 'Archivo Vacio 0B',
          sizeBytes: 0,
        ),
      ];
      fakePlayer.cachedVideoIds = const ['cached_only_1'];
      await SettingsService.instance
          .saveCachedYtMusicTrack('cached_only_1', const {
            'title': 'Efecto Cached Stream',
            'artist': 'Bad Bunny',
            'videoId': 'cached_only_1',
          });
      await playerCubit.refreshLibrary();

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<DownloadBloc>(create: (_) => downloadBloc),
            BlocProvider<MusicPlayerCubit>(create: (_) => playerCubit),
          ],
          child: MaterialApp(
            theme: VyroTheme.buildDark(),
            home: Scaffold(
              body: DownloadsTab(
                onPlayAudioInPlayer: () {},
                onGoToLibrary: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('En curso'), findsOneWidget);
      expect(find.text('Fallidas'), findsOneWidget);
      expect(find.text('1 descarga lista en Descargas'), findsOneWidget);

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<DownloadBloc>(create: (_) => downloadBloc),
            BlocProvider<MusicPlayerCubit>(create: (_) => playerCubit),
          ],
          child: MaterialApp(
            theme: VyroTheme.buildDark(),
            home: Scaffold(body: LibraryTab(onPlayAudioInPlayer: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Todo'), findsOneWidget);
      expect(find.text('Automáticas'), findsOneWidget);
      expect(find.text('Cancion Favorita'), findsOneWidget);
      expect(find.text('Efecto Cached Stream'), findsNothing);
      expect(find.text('Archivo Vacio 0B'), findsNothing);

      // Cached YT Music streams live exclusively inside LibraryTab -> Caché
      await tester.tap(find.text('Automáticas'));
      await tester.pumpAndSettle();
      expect(find.text('Efecto Cached Stream'), findsOneWidget);
    });

    testWidgets('LibraryTab renders and scrolls 500 tracks smoothly', (
      tester,
    ) async {
      final tracks = List<VyroAudioTrack>.generate(
        500,
        (i) => VyroAudioTrack(
          path: '/storage/Music/track_$i.mp3',
          title: 'Track $i',
          artist: 'Artist ${i % 10}',
          sizeBytes: 3200000,
          durationMs: 180000 + (i * 500),
          modifiedMs: 1000000 - i,
        ),
      );
      fakePlayer.scannedTracks = tracks;

      final queueManager = DownloadQueueManager.isolated(
        manageForegroundService: false,
      );
      final downloadBloc = DownloadBloc(
        queueManager: queueManager,
        useForegroundIsolate: false,
      );
      final playerCubit = MusicPlayerCubit(playerService: fakePlayer);
      await playerCubit.refreshLibrary();

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<DownloadBloc>(create: (_) => downloadBloc),
            BlocProvider<MusicPlayerCubit>(create: (_) => playerCubit),
          ],
          child: MaterialApp(
            theme: VyroTheme.buildDark(),
            home: Scaffold(body: LibraryTab(onPlayAudioInPlayer: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Newest track shows in the "recent" strip and at the top of the list.
      expect(find.text('Track 0'), findsWidgets);

      await tester.fling(
        find.byType(Scrollable).last,
        const Offset(0, -1800),
        3000,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
