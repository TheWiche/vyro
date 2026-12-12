import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/downloader/domain/queue/download_queue_manager.dart';
import 'package:vyro/features/downloader/presentation/bloc/download_bloc.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/domain/unified_search.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/screens/music_tab.dart';

import 'support/vyro_test_fakes.dart';

VyroAudioTrack _t(String title, {String? artist, String? album, String? p}) =>
    VyroAudioTrack(
      path: p ?? '/music/$title.mp3',
      title: title,
      artist: artist,
      album: album,
    );

class _LibraryPlayer extends VyroFakePlayerService {
  final List<VyroAudioTrack> tracks;
  _LibraryPlayer(this.tracks);

  @override
  Future<List<VyroAudioTrack>> scanDirectories(
    List<String> directories,
  ) async => tracks;
}

/// Online search that never touches the network.
class _FakeOnline extends YtMusicService {
  bool fail = false;
  List<VyroAudioTrack> results = const [];

  @override
  Stream<YtMusicSearchPage> searchCatalogProgressive(
    String query, {
    YtMusicSearchFilter filter = YtMusicSearchFilter.all,
    bool Function()? isCancelled,
  }) async* {
    if (fail) throw Exception('offline');
    yield YtMusicSearchPage(tracks: results);
  }

  @override
  Future<List<YtMusicShelf>> fetchDiscoveryFeed({
    bool forceRefresh = false,
  }) async => const [];
}

void main() {
  group('foldSearchText', () {
    test('folds Spanish/Latin accents and case', () {
      expect(foldSearchText('Canción'), 'cancion');
      expect(foldSearchText('ÁÉÍÓÚ Ü Ñandú'), 'aeiou u nandu');
      expect(foldSearchText('Pingüino'), 'pinguino');
      expect(foldSearchText('Françoise'), 'francoise');
    });

    test('collapses and trims whitespace', () {
      expect(foldSearchText('  hola   mundo \t'), 'hola mundo');
      expect(foldSearchText(''), '');
    });
  });

  group('scoreTrackMatch', () {
    test('ranks exact < prefix < word prefix < substring', () {
      final exact = scoreTrackMatch('luna', _t('Luna'))!;
      final prefix = scoreTrackMatch('luna', _t('Luna llena'))!;
      final word = scoreTrackMatch('luna', _t('Mi luna'))!;
      final inner = scoreTrackMatch('una', _t('Luna'))!;
      expect(exact < prefix, isTrue);
      expect(prefix < word, isTrue);
      expect(word < inner, isTrue);
      expect(scoreTrackMatch('luna', _t('Sol')), isNull);
    });

    test('title beats artist beats album for the same kind', () {
      final title = scoreTrackMatch('rock', _t('Rock', artist: 'X'))!;
      final artist = scoreTrackMatch('rock', _t('A', artist: 'Rock'))!;
      final album = scoreTrackMatch(
        'rock',
        _t('A', artist: 'B', album: 'Rock'),
      )!;
      expect(title < artist, isTrue);
      expect(artist < album, isTrue);
    });

    test('multi-word query can span title and artist', () {
      expect(
        scoreTrackMatch(
          'gasolina yankee',
          _t('Gasolina', artist: 'Daddy Yankee'),
        ),
        isNotNull,
      );
      expect(
        scoreTrackMatch(
          'gasolina shakira',
          _t('Gasolina', artist: 'Daddy Yankee'),
        ),
        isNull,
      );
    });
  });

  group('searchLocal', () {
    final lib = [
      _t('Corazón partío', artist: 'Alejandro Sanz'),
      _t('Mi corazón', artist: 'Otro'),
      _t('Cancion del mar', artist: 'Ñu'),
      _t('Zeta', artist: 'Corazon Band'),
    ];

    test('is accent and case insensitive, ranks prefix before substring', () {
      final r = searchLocal(query: 'CORAZON', library: lib, queue: const []);
      expect(r.library.map((t) => t.title), [
        'Corazón partío', // prefix in title
        'Zeta', // artist prefix
        'Mi corazón', // word prefix in title
      ]);
      expect(r.queue, isEmpty);
    });

    test('folds the query too (typed without accents or with them)', () {
      expect(
        searchLocal(query: 'canción', library: lib, queue: const []).library,
        hasLength(1),
      );
      expect(
        searchLocal(
          query: 'nu',
          library: lib,
          queue: const [],
        ).library.map((t) => t.title),
        ['Cancion del mar'],
      );
    });

    test('queue matches exclude tracks already in the library', () {
      final shared = _t('Shared song');
      final queueOnly = _t('Shared remix', p: 'ytm://abc');
      final r = searchLocal(
        query: 'shared',
        library: [shared],
        queue: [shared, queueOnly],
      );
      expect(r.library, [shared]);
      expect(r.queue, [queueOnly]);
      expect(r.total, 2);
    });

    test('blank query returns nothing', () {
      expect(
        searchLocal(query: '   ', library: lib, queue: lib).isEmpty,
        isTrue,
      );
    });

    test('is stable for equal scores (keeps library order)', () {
      final r = searchLocal(
        query: 'a',
        library: [_t('Ab'), _t('Ac'), _t('Ad')],
        queue: const [],
      );
      expect(r.library.map((t) => t.title), ['Ab', 'Ac', 'Ad']);
    });

    test('cache reuses result for identical inputs', () {
      final cache = UnifiedSearchCache();
      final queue = <VyroAudioTrack>[];
      final a = cache.resolve(query: 'zeta', library: lib, queue: queue);
      final b = cache.resolve(query: 'zeta', library: lib, queue: queue);
      final c = cache.resolve(query: 'mar', library: lib, queue: queue);
      expect(identical(a, b), isTrue);
      expect(identical(a, c), isFalse);
    });
  });

  group('MusicTab unified search', () {
    late _FakeOnline online;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SettingsService.instance.initialize();
      await SettingsService.instance.reload();
      online = _FakeOnline();
    });

    tearDown(() => VyroDevice.debugIsTv = false);

    Future<MusicPlayerCubit> pumpTab(
      WidgetTester tester,
      List<VyroAudioTrack> library,
    ) async {
      final bloc = DownloadBloc(
        queueManager: DownloadQueueManager.isolated(
          manageForegroundService: false,
        ),
        useForegroundIsolate: false,
      );
      final cubit = MusicPlayerCubit(
        playerService: _LibraryPlayer(library),
        ytMusicService: online,
      );
      await cubit.refreshLibrary();
      tester.view.physicalSize = const Size(400, 800);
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

    testWidgets('local matches show before online ones and cap at 5', (
      tester,
    ) async {
      final library = [
        for (var i = 0; i < 8; i++) _t('Sombra $i', artist: 'Banda'),
        _t('Otra cosa'),
      ];
      online.results = [
        const VyroAudioTrack(
          path: 'ytm://one',
          title: 'Online Sombra',
          videoId: 'one',
          isOnlineTrack: true,
        ),
      ];
      final cubit = await pumpTab(tester, library);

      await tester.enterText(find.byType(TextField), 'sómbra');
      // 150 ms local debounce, before the 380 ms online debounce fires.
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.text('En tu dispositivo'), findsOneWidget);
      expect(find.text('Sombra 0'), findsOneWidget);
      expect(find.text('Sombra 4'), findsOneWidget);
      expect(find.text('Sombra 5'), findsNothing);
      expect(find.text('Ver todo (8)'), findsOneWidget);
      expect(find.text('Online Sombra'), findsNothing);

      // Online results stream in below.
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('En línea'), findsOneWidget);
      expect(find.text('Online Sombra'), findsOneWidget);

      // Local rows never offer downloads.
      expect(find.byTooltip('Descargar'), findsNWidgets(1)); // online row only

      // Expand inline.
      await tester.tap(find.text('Ver todo (8)'));
      await tester.pump();
      expect(find.text('Ver menos'), findsOneWidget);
      await cubit.close();
    });

    testWidgets('tapping a local result plays it from its local path', (
      tester,
    ) async {
      final library = [_t('Sombra', artist: 'Banda')];
      final cubit = await pumpTab(tester, library);
      await tester.enterText(find.byType(TextField), 'sombra');
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(find.text('Sombra'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(cubit.state.currentTrack?.path, '/music/Sombra.mp3');
      await cubit.close();
    });

    testWidgets('offline: local results stay with an unavailable note', (
      tester,
    ) async {
      online.fail = true;
      final cubit = await pumpTab(tester, [_t('Sombra', artist: 'Banda')]);
      await tester.enterText(find.byType(TextField), 'sombra');
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('En tu dispositivo'), findsOneWidget);
      expect(find.text('Sombra'), findsWidgets);
      expect(
        find.textContaining('Sin conexión: los resultados en línea'),
        findsOneWidget,
      );
      await cubit.close();
    });

    testWidgets('no results anywhere shows a helpful message', (tester) async {
      final cubit = await pumpTab(tester, [_t('Sombra')]);
      await tester.enterText(find.byType(TextField), 'zzzz');
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sin resultados para "zzzz"'), findsOneWidget);
      expect(find.textContaining('ni en línea'), findsOneWidget);
      await cubit.close();
    });
  });
}
