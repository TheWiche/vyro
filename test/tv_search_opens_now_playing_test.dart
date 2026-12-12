import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/music_tab.dart';
import 'package:vyro/features/music_player/presentation/screens/vyro_now_playing_screen.dart';
import 'package:vyro/shared/widgets/vyro_focusable.dart';
import 'package:vyro/shared/widgets/vyro_tv_search_field.dart';

import 'support/vyro_test_fakes.dart';

const _local = VyroAudioTrack(
  path: '/music/Sombra.mp3',
  title: 'Sombra',
  artist: 'Banda',
);

class _LibraryPlayer extends VyroFakePlayerService {
  @override
  Future<List<VyroAudioTrack>> scanDirectories(
    List<String> directories,
  ) async => const [_local];
}

class _FakeOnline extends YtMusicService {
  @override
  Stream<YtMusicSearchPage> searchCatalogProgressive(
    String query, {
    YtMusicSearchFilter filter = YtMusicSearchFilter.all,
    bool Function()? isCancelled,
  }) async* {
    yield const YtMusicSearchPage(
      tracks: [
        VyroAudioTrack(
          path: 'ytm://one',
          title: 'Online Sombra',
          videoId: 'one',
          isOnlineTrack: true,
        ),
      ],
    );
  }

  @override
  Future<List<YtMusicShelf>> fetchDiscoveryFeed({
    bool forceRefresh = false,
  }) async => const [];
}

/// System Back, then let the route transition finish.
Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

class _PushCounter extends NavigatorObserver {
  int fullScreenPushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRouteBuilder) fullScreenPushes++;
  }
}

final _pushes = _PushCounter();

void main() {
  setUp(() => _pushes.fullScreenPushes = 0);
  tearDown(() => VyroDevice.debugIsTv = false);

  Future<MusicPlayerCubit> pumpTab(WidgetTester tester, {Size? size}) async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    final bloc = DownloadBloc(
      queueManager: DownloadQueueManager.isolated(
        manageForegroundService: false,
      ),
      useForegroundIsolate: false,
    );
    final cubit = MusicPlayerCubit(
      playerService: _LibraryPlayer(),
      ytMusicService: _FakeOnline(),
      streamResolver: (vid, _) async => PlaybackStreamInfo(
        videoId: vid,
        streamUrl: 'https://cdn.example.com/$vid.m4a',
        userAgent: 'TestUA',
      ),
    );
    await cubit.refreshLibrary();
    tester.view.physicalSize = size ?? const Size(960, 540);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<DownloadBloc>.value(value: bloc),
          BlocProvider<MusicPlayerCubit>.value(value: cubit),
        ],
        child: MaterialApp(
          navigatorObservers: [_pushes],
          theme: VyroTheme.buildDark(),
          home: Scaffold(
            body: MusicTab(onGoToDownloads: () {}, onListenMusic: () {}),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    return cubit;
  }

  Future<void> search(WidgetTester tester) async {
    if (VyroDevice.isTv) {
      // Like a remote: Select on the search pill starts editing.
      tester
          .state<VyroTvSearchFieldState>(find.byType(VyroTvSearchField))
          .edit();
      await tester.pump();
      await tester.pump();
    }
    await tester.enterText(find.byType(TextField), 'sombra');
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('TV: playing a local result opens Now Playing; Back returns', (
    tester,
  ) async {
    VyroDevice.debugIsTv = true;
    final cubit = await pumpTab(tester);
    await search(tester);
    expect(find.byType(VyroNowPlayingScreen), findsNothing);

    await tester.tap(find.text('Sombra').first);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(cubit.state.currentTrack?.path, _local.path);
    expect(find.byType(VyroNowPlayingScreen), findsOneWidget);

    // A second Select while the screen is already open never stacks another.
    await _back(tester);
    expect(find.byType(VyroNowPlayingScreen), findsNothing);
    expect(find.text('Sombra'), findsWidgets);
    await cubit.close();
  });

  testWidgets('TV: playing an online result opens Now Playing once', (
    tester,
  ) async {
    VyroDevice.debugIsTv = true;
    final cubit = await pumpTab(tester);
    await search(tester);

    await tester.ensureVisible(find.text('Online Sombra'));
    await tester.pump();
    await tester.tap(find.text('Online Sombra'));
    await tester.tap(find.text('Online Sombra'), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(VyroNowPlayingScreen), findsOneWidget);
    expect(_pushes.fullScreenPushes, 1);

    await _back(tester);
    expect(find.byType(VyroNowPlayingScreen), findsNothing);
    await cubit.close();
  });

  testWidgets('TV: focus returns to the played result after Back', (
    tester,
  ) async {
    VyroDevice.debugIsTv = true;
    final cubit = await pumpTab(tester);
    await search(tester);
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );

    final row = find.ancestor(
      of: find.text('Sombra').first,
      matching: find.byType(VyroFocusable),
    );
    final detector = find.descendant(
      of: row.first,
      matching: find.byType(GestureDetector),
    );
    Focus.of(tester.element(detector.first)).requestFocus();
    await tester.pump();
    final focused = FocusManager.instance.primaryFocus;
    expect(focused, isNotNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(VyroNowPlayingScreen), findsOneWidget);

    await _back(tester);
    expect(find.byType(VyroNowPlayingScreen), findsNothing);
    expect(FocusManager.instance.primaryFocus, same(focused));
    await cubit.close();
  });

  testWidgets('phone: playing a local result does NOT open Now Playing', (
    tester,
  ) async {
    VyroDevice.debugIsTv = false;
    final cubit = await pumpTab(tester, size: const Size(400, 800));
    await search(tester);
    await tester.tap(find.text('Sombra').first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(cubit.state.currentTrack?.path, _local.path);
    expect(find.byType(VyroNowPlayingScreen), findsNothing);
    await cubit.close();
  });
}
