import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/discover_feed_cache.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_state.dart';

import 'support/vyro_test_fakes.dart';

List<YtMusicShelf> _feed({String suffix = ''}) => [
  YtMusicShelf(
    title: 'Tendencias$suffix',
    tracks: [
      VyroAudioTrack(
        path: 'ytm://abc$suffix',
        title: 'Song$suffix',
        artist: 'Artist',
        videoId: 'abc$suffix',
        isOnlineTrack: true,
        thumbnailUrl: 'https://img.example/abc$suffix.jpg',
        durationMs: 180000,
      ),
    ],
  ),
  YtMusicShelf(
    title: 'Nuevos álbumes',
    collections: [
      YtMusicCollectionItem(
        browseId: 'MPREb_1$suffix',
        title: 'Album',
        subtitle: 'Artist',
        thumbnailUrl: 'https://img.example/album.jpg',
        type: YtMusicCollectionType.album,
      ),
    ],
  ),
];

class _FakeFeedService extends YtMusicService {
  Completer<List<YtMusicShelf>>? gate;
  List<YtMusicShelf> result = const [];
  Object? error;
  int calls = 0;
  bool? lastForce;

  @override
  Future<List<YtMusicShelf>> fetchDiscoveryFeed({
    bool forceRefresh = false,
  }) async {
    calls++;
    lastForce = forceRefresh;
    if (gate != null) return gate!.future;
    if (error != null) throw error!;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late DateTime clock;
  late DiscoverFeedCache cache;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    dir = await Directory.systemTemp.createTemp('vyro_feed_cache_test');
    clock = DateTime(2026, 1, 1, 12);
    cache = DiscoverFeedCache(
      directoryProvider: () async => dir,
      clock: () => clock,
    );
  });

  tearDown(() async {
    // Let any fire-and-forget cache write from the cubit finish first.
    await cache.write(const []);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  File file() =>
      File('${dir.path}${Platform.pathSeparator}${DiscoverFeedCache.fileName}');

  group('DiscoverFeedCache', () {
    test('round trip keeps shelves, covers and savedAt', () async {
      expect(await cache.read(), isNull);
      await cache.write(_feed());
      final snap = await cache.read();
      expect(snap, isNotNull);
      expect(snap!.savedAt, clock);
      expect(DiscoverFeedCache.sameFeed(snap.shelves, _feed()), isTrue);
      expect(
        snap.shelves.first.tracks.first.thumbnailUrl,
        'https://img.example/abc.jpg',
      );
      expect(snap.shelves.last.collections.first.type,
          YtMusicCollectionType.album);

      final raw = jsonDecode(await file().readAsString()) as Map;
      expect(raw['version'], DiscoverFeedCache.schemaVersion);
      expect(raw['savedAt'], clock.millisecondsSinceEpoch);
    });

    test('freshness and stale detection by age', () async {
      await cache.write(_feed());
      final snap = (await cache.read())!;
      expect(snap.isFreshAt(clock.add(const Duration(minutes: 9))), isTrue);
      expect(snap.isFreshAt(clock.add(const Duration(minutes: 11))), isFalse);
      expect(snap.isStaleAt(clock.add(const Duration(hours: 5))), isFalse);
      expect(snap.isStaleAt(clock.add(const Duration(hours: 7))), isTrue);
    });

    test('corrupt JSON is ignored silently', () async {
      await file().writeAsString('{not json at all');
      expect(await cache.read(), isNull);
      await file().writeAsString('[1,2,3]');
      expect(await cache.read(), isNull);
      await file().writeAsString('');
      expect(await cache.read(), isNull);
    });

    test('version mismatch is ignored', () async {
      await file().writeAsString(
        jsonEncode({
          'version': DiscoverFeedCache.schemaVersion + 1,
          'savedAt': clock.millisecondsSinceEpoch,
          'shelves': DiscoverFeedCache.shelvesToJson(_feed()),
        }),
      );
      expect(await cache.read(), isNull);
    });

    test('malformed items are dropped, empty result is no cache', () async {
      await file().writeAsString(
        jsonEncode({
          'version': DiscoverFeedCache.schemaVersion,
          'savedAt': clock.millisecondsSinceEpoch,
          'shelves': [
            {'title': 5},
            {
              'title': 'Bad',
              'collections': [
                {'browseId': 'x', 'title': 't', 'type': 'nonsense'},
              ],
            },
          ],
        }),
      );
      expect(await cache.read(), isNull);
    });

    test('savedAt far in the future is not trusted', () async {
      await cache.write(_feed());
      clock = clock.subtract(const Duration(days: 2));
      expect(await cache.read(), isNull);
    });

    test('empty write is a no-op and clear removes the file', () async {
      await cache.write(const []);
      expect(await file().exists(), isFalse);
      await cache.write(_feed());
      expect(await file().exists(), isTrue);
      await cache.clear();
      expect(await file().exists(), isFalse);
    });

    test('large payload decodes (isolate path)', () async {
      final big = [
        YtMusicShelf(
          title: 'Big',
          tracks: [
            for (var i = 0; i < 1200; i++)
              VyroAudioTrack(
                path: 'ytm://id$i',
                title: 'Track number $i with a reasonably long title',
                artist: 'Artist $i',
                videoId: 'id$i',
                isOnlineTrack: true,
                thumbnailUrl: 'https://img.example/long/path/$i.jpg',
              ),
          ],
        ),
      ];
      await cache.write(big);
      final snap = await cache.read();
      expect(snap?.shelves.first.tracks.length, 1200);
    });
  });

  group('MusicPlayerCubit discover feed policy', () {
    late _FakeFeedService service;
    late MusicPlayerCubit cubit;
    late List<MusicPlayerState> states;

    MusicPlayerCubit build() {
      final c = MusicPlayerCubit(
        playerService: VyroFakePlayerService(),
        ytMusicService: service,
        discoverFeedCache: cache,
      );
      states = [];
      c.stream.listen(states.add);
      return c;
    }

    setUp(() {
      service = _FakeFeedService();
    });

    tearDown(() async => cubit.close());

    test('cached feed is emitted first, fresh feed replaces it', () async {
      await cache.write(_feed());
      clock = clock.add(const Duration(hours: 1));
      service.result = _feed(suffix: '2');
      cubit = build();

      await cubit.loadDiscoveryFeed();

      final withShelves = states
          .where((s) => s.discoveryShelves.isNotEmpty)
          .toList();
      expect(withShelves.first.discoveryShelves.first.title, 'Tendencias');
      // Cached content never shows a spinner.
      expect(withShelves.first.isLoadingDiscoveryFeed, isFalse);
      expect(cubit.state.discoveryShelves.first.title, 'Tendencias2');
      expect(cubit.state.discoveryFeedOffline, isFalse);
      expect(service.calls, 1);
      // And the new feed was persisted.
      await cache.write(const []);
      final snap = await cache.read();
      expect(snap!.shelves.first.title, 'Tendencias2');
    });

    test('fresh cache (<10 min) skips the network unless forced', () async {
      await cache.write(_feed());
      clock = clock.add(const Duration(minutes: 3));
      service.result = _feed(suffix: '2');
      cubit = build();

      await cubit.loadDiscoveryFeed();
      expect(service.calls, 0);
      expect(cubit.state.discoveryShelves.first.title, 'Tendencias');

      await cubit.loadDiscoveryFeed(forceRefresh: true);
      expect(service.calls, 1);
      expect(service.lastForce, isTrue);
      expect(cubit.state.discoveryShelves.first.title, 'Tendencias2');
    });

    test('stale cache (>6h) is shown and refreshed immediately', () async {
      await cache.write(_feed());
      clock = clock.add(const Duration(hours: 8));
      service.gate = Completer<List<YtMusicShelf>>();
      cubit = build();

      final pending = cubit.loadDiscoveryFeed();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      // Cache is already on screen while the network call is in flight.
      expect(cubit.state.discoveryShelves.first.title, 'Tendencias');
      expect(service.calls, 1);

      service.gate!.complete(_feed(suffix: '3'));
      await pending;
      expect(cubit.state.discoveryShelves.first.title, 'Tendencias3');
    });

    test('identical fresh data does not re-emit the shelves', () async {
      await cache.write(_feed());
      clock = clock.add(const Duration(hours: 1));
      service.result = _feed();
      cubit = build();
      await cubit.loadDiscoveryFeed();
      final loaded = cubit.state.discoveryShelves;
      expect(loaded, isNotEmpty);
      final shelfEmissions = states
          .map((s) => s.discoveryShelves)
          .toSet()
          .where((l) => l.isNotEmpty);
      // Only one distinct shelves list was ever emitted (no jump).
      expect(shelfEmissions.length, 1);
    });

    test('network failure keeps the cache and raises the hint', () async {
      await cache.write(_feed());
      clock = clock.add(const Duration(hours: 1));
      service.error = Exception('offline');
      cubit = build();

      await cubit.loadDiscoveryFeed();
      expect(cubit.state.discoveryShelves.first.title, 'Tendencias');
      expect(cubit.state.discoveryFeedOffline, isTrue);
      expect(cubit.state.isLoadingDiscoveryFeed, isFalse);

      // Recovery clears the hint.
      service.error = null;
      service.result = _feed(suffix: '2');
      await cubit.loadDiscoveryFeed(forceRefresh: true);
      expect(cubit.state.discoveryFeedOffline, isFalse);
      expect(cubit.state.discoveryShelves.first.title, 'Tendencias2');
    });

    test('empty response also keeps the cache', () async {
      await cache.write(_feed());
      clock = clock.add(const Duration(hours: 1));
      service.result = const [];
      cubit = build();
      await cubit.loadDiscoveryFeed();
      expect(cubit.state.discoveryShelves, isNotEmpty);
      expect(cubit.state.discoveryFeedOffline, isTrue);
    });

    test('no cache and no network keeps the empty state (no hint)', () async {
      service.error = Exception('offline');
      cubit = build();
      await cubit.loadDiscoveryFeed();
      expect(cubit.state.discoveryShelves, isEmpty);
      expect(cubit.state.isLoadingDiscoveryFeed, isFalse);
      expect(cubit.state.discoveryFeedOffline, isFalse);
    });

    test('no cache: spinner while loading, then feed and persistence', () async {
      service.gate = Completer<List<YtMusicShelf>>();
      cubit = build();
      final pending = cubit.loadDiscoveryFeed();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(cubit.state.isLoadingDiscoveryFeed, isTrue);
      service.gate!.complete(_feed());
      await pending;
      expect(cubit.state.isLoadingDiscoveryFeed, isFalse);
      expect(cubit.state.discoveryShelves, isNotEmpty);
      await cache.write(const []);
      expect(await cache.read(), isNotNull);
    });

    test('corrupt cache falls back to the network path', () async {
      await file().writeAsString('garbage');
      service.result = _feed();
      cubit = build();
      await cubit.loadDiscoveryFeed();
      expect(service.calls, 1);
      expect(cubit.state.discoveryShelves, isNotEmpty);
    });
  });
}
