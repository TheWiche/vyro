import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/downloader/data/datasources/youtube_extractor.dart';
import 'package:vyro/features/music_player/data/datasources/gapless_player_support.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';

import 'support/vyro_test_fakes.dart';

VyroAudioTrack _t(String id) => VyroAudioTrack(
  path: 'ytm://$id',
  title: 'Song $id',
  artist: 'Artist',
  videoId: id,
  isOnlineTrack: true,
  durationMs: 180000,
);

VyroAudioTrack _file(String name) =>
    VyroAudioTrack(path: '/music/$name.mp3', title: name, durationMs: 180000);

class _RadioStub extends YtMusicService {
  final List<VyroAudioTrack> tracks;
  _RadioStub(List<VyroAudioTrack> initial) : tracks = List.of(initial);

  @override
  Future<YtMusicUpNextPage> getUpNextRadioPage({
    String? videoId,
    String? continuationToken,
    int limit = 25,
  }) async => YtMusicUpNextPage(tracks: tracks);
}

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

String _preloadedVideo(VyroFakePlayerService fake) =>
    fake.preloadCalls.last['videoId'] as String;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late VyroFakePlayerService fake;
  late MusicPlayerCubit cubit;

  MusicPlayerCubit build({YtMusicService? yt}) => MusicPlayerCubit(
    playerService: fake,
    ytMusicService: yt,
    preloadDelay: Duration.zero,
    streamResolver: (id, quality) async => PlaybackStreamInfo(
      videoId: id,
      streamUrl: 'https://stream.test/$id',
      userAgent: 'ua',
    ),
  );

  Future<void> start(List<VyroAudioTrack> queue, {int at = 0}) async {
    await cubit.playTrack(queue[at], queue: queue);
    await _settle();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    fake = VyroFakePlayerService();
    cubit = build();
  });

  tearDown(() async {
    await cubit.close();
  });

  group('preloading the next track', () {
    test('preloads the next track once the current one is playing', () async {
      await start([_t('a'), _t('b'), _t('c')]);
      expect(fake.preloadCalls, hasLength(1));
      expect(_preloadedVideo(fake), 'b');
      expect(fake.preloadCalls.single['streamUrl'], 'https://stream.test/b');
      expect(fake.preloadCalls.single['userAgent'], 'ua');
    });

    test('works with the song cache switched off', () async {
      await SettingsService.instance.setCacheEnabled(false);
      await start([_t('a'), _t('b')]);
      expect(_preloadedVideo(fake), 'b');
    });

    test('local files are preloaded by path', () async {
      await start([_file('one'), _file('two')]);
      expect(fake.preloadCalls.single['filePath'], '/music/two.mp3');
      expect(fake.preloadCalls.single['videoId'], isNull);
    });

    test('nothing is preloaded at the end of the queue (repeat off)', () async {
      await start([_t('a'), _t('b')], at: 1);
      expect(fake.preloadCalls, isEmpty);
    });

    test('repeat all preloads the first track from the last one', () async {
      cubit.cycleRepeatMode(); // off -> all
      await start([_t('a'), _t('b')], at: 1);
      expect(_preloadedVideo(fake), 'a');
    });

    test('repeat one drops the preloaded item and replays the track', () async {
      await start([_t('a'), _t('b')]);
      expect(fake.enginePreloadedPath, 'ytm://b');
      cubit.cycleRepeatMode(); // all
      await _settle();
      cubit.cycleRepeatMode(); // one
      await _settle();
      expect(fake.enginePreloadedPath, isNull);
      expect(fake.clearPreloadCalls, greaterThan(0));
      fake.emitCompleted('ytm://a');
      await _settle();
      expect(fake.playedPaths, ['ytm://a', 'ytm://a']);
      expect(cubit.state.currentIndex, 0);
    });

    test(
      '"stop after this track" never rolls into the preloaded item',
      () async {
        await start([_t('a'), _t('b')]);
        cubit.setSleepAfterCurrentTrack(true);
        await _settle();
        expect(fake.enginePreloadedPath, isNull);
        cubit.setSleepAfterCurrentTrack(false);
        await _settle();
        expect(fake.enginePreloadedPath, 'ytm://b');
      },
    );
  });

  group('invalidation', () {
    test('reorder re-preloads the new next track', () async {
      await start([_t('a'), _t('b'), _t('c')]);
      await cubit.reorderQueue(2, 1); // a, c, b
      await _settle();
      expect(fake.enginePreloadedPath, 'ytm://c');
    });

    test('play-next insert re-preloads the inserted track', () async {
      await start([_t('a'), _t('b'), _t('c')]);
      cubit.playNextInQueue(_t('d'));
      await _settle();
      expect(fake.enginePreloadedPath, 'ytm://d');
    });

    test('removing the preloaded track preloads its successor', () async {
      await start([_t('a'), _t('b'), _t('c')]);
      await cubit.removeFromQueue(1);
      await _settle();
      expect(fake.enginePreloadedPath, 'ytm://c');
    });

    test('adding a track when the current is last preloads it', () async {
      await start([_t('a'), _t('b')], at: 1);
      expect(fake.preloadCalls, isEmpty);
      cubit.addToQueue(_t('z'));
      await _settle();
      expect(fake.enginePreloadedPath, 'ytm://z');
    });

    test(
      'shuffle on/off retargets, and next plays what was preloaded',
      () async {
        await start([_t('a'), _t('b'), _t('c'), _t('d')]);
        cubit.toggleShuffle();
        await _settle();
        final shuffled = fake.enginePreloadedPath!;
        expect(shuffled, isNot('ytm://a'));
        await cubit.nextTrack();
        expect(fake.skipToPreloadedCalls, 1);
        expect(cubit.state.currentTrack!.path, shuffled);
        cubit.toggleShuffle();
        await _settle();
        final idx = cubit.state.currentIndex;
        if (idx + 1 < cubit.state.queue.length) {
          expect(fake.enginePreloadedPath, cubit.state.queue[idx + 1].path);
        }
      },
    );

    test(
      'radio extension of a single-track queue preloads the new track',
      () async {
        await cubit.close();
        fake = VyroFakePlayerService();
        final radio = _RadioStub([_t('r1'), _t('r2')]);
        cubit = build(yt: radio);
        await start([
          _t('a'),
        ]); // auto radio fills Up Next after playback starts
        expect(cubit.state.queue.map((t) => t.path), contains('ytm://r1'));
        expect(fake.enginePreloadedPath, 'ytm://r1');
        // Reaching the end of the queue extends it again (auto radio).
        radio.tracks
          ..clear()
          ..add(_t('r3'));
        fake.emitAutoAdvance(); // r1
        await _settle();
        fake.emitAutoAdvance(); // r2 (last)
        await _settle();
        await _settle();
        // Auto radio appended r3 while r2 plays; it is preloaded as the next.
        expect(cubit.state.queue.last.path, 'ytm://r3');
        expect(fake.enginePreloadedPath, 'ytm://r3');
      },
    );
  });

  group('hand-over', () {
    test('auto-advance updates state without calling play again', () async {
      await start([_t('a'), _t('b'), _t('c')]);
      fake.emitAutoAdvance();
      await _settle();
      expect(cubit.state.currentIndex, 1);
      expect(cubit.state.isPlaying, isTrue);
      expect(fake.playedPaths, ['ytm://a']); // no extra playStream
      expect(_preloadedVideo(fake), 'c'); // next one is queued right away
    });

    test('a chain of auto-advances never restarts a track', () async {
      await start([_t('a'), _t('b'), _t('c'), _t('d')]);
      fake.emitAutoAdvance();
      await _settle();
      fake.emitAutoAdvance();
      await _settle();
      expect(cubit.state.currentIndex, 2);
      expect(fake.playedPaths, ['ytm://a']);
    });

    test('manual next uses the preloaded item', () async {
      await start([_t('a'), _t('b'), _t('c')]);
      await cubit.nextTrack();
      await _settle();
      expect(fake.skipToPreloadedCalls, 1);
      expect(fake.playedPaths, ['ytm://a']);
      expect(cubit.state.currentIndex, 1);
      expect(fake.enginePreloadedPath, 'ytm://c');
    });

    test(
      'manual next falls back to play-from-scratch when skip fails',
      () async {
        await start([_t('a'), _t('b')]);
        fake.enginePreloadedPath = null; // engine lost it
        await cubit.nextTrack();
        await _settle();
        expect(fake.playedPaths, ['ytm://a', 'ytm://b']);
        expect(cubit.state.currentIndex, 1);
      },
    );

    test('rejected preload falls back to the normal completion path', () async {
      fake.acceptPreload = false;
      await start([_t('a'), _t('b')]);
      expect(fake.preloadCalls, hasLength(1));
      await cubit.nextTrack();
      await _settle();
      expect(fake.skipToPreloadedCalls, 0);
      expect(fake.playedPaths, ['ytm://a', 'ytm://b']);

      await cubit.close();
      fake = VyroFakePlayerService()..acceptPreload = false;
      cubit = build();
      await start([_t('a'), _t('b')]);
      fake.emitCompleted('ytm://a');
      await _settle();
      expect(fake.playedPaths, ['ytm://a', 'ytm://b']);
      expect(cubit.state.currentIndex, 1);
    });

    test('an auto-advance to an unknown track falls back safely', () async {
      await start([_t('a'), _t('b')]);
      fake.emitAutoAdvance(path: 'ytm://ghost');
      await _settle();
      // Treated like a completion: next track starts from scratch.
      expect(fake.playedPaths.last, 'ytm://b');
    });

    test('an engine error right after a hand-over retries once', () async {
      await start([_t('a'), _t('b')]);
      fake.emitAutoAdvance();
      await _settle();
      fake.emitError('403');
      await _settle();
      expect(fake.playedPaths, ['ytm://a', 'ytm://b']);
      expect(cubit.state.errorMessage, isNull);
    });
  });

  group('crossfade setting', () {
    test('applied live and persisted', () async {
      await cubit.setCrossfadeSeconds(6);
      expect(fake.crossfadeCalls.last, 6);
      expect(SettingsService.instance.getCrossfadeSeconds(), 6);
      await cubit.setCrossfadeSeconds(5); // snaps to the nearest option
      expect(SettingsService.instance.getCrossfadeSeconds(), 6);
      await cubit.setCrossfadeSeconds(0);
      expect(fake.crossfadeCalls.last, 0);
    });

    test('a listener who chose "Sin fundido" keeps it', () async {
      await SettingsService.instance.setCrossfadeSeconds(0);
      expect(SettingsService.instance.getCrossfadeSeconds(), 0);
    });

    test('persisted value is applied at startup', () async {
      await cubit.close();
      await SettingsService.instance.setCrossfadeSeconds(9);
      fake = VyroFakePlayerService();
      cubit = build();
      await _settle();
      expect(fake.crossfadeCalls, contains(9));
    });

    test('default is a 12 s mix and options are 0/3/6/9/12', () {
      expect(SettingsService.instance.getCrossfadeSeconds(), 12);
      expect(kCrossfadeOptionsSeconds, [0, 3, 6, 9, 12]);
      expect(normalizeCrossfadeSeconds(99), 12);
      expect(normalizeCrossfadeSeconds(-4), 0);
    });
  });

  group('crossfadeGain curve', () {
    double gain(
      int posMs, {
      int durMs = 200000,
      int fade = 6,
      bool next = true,
      bool fadeIn = false,
    }) => crossfadeGain(
      position: Duration(milliseconds: posMs),
      duration: Duration(milliseconds: durMs),
      crossfadeSeconds: fade,
      nextPreloaded: next,
      fadeInFromStart: fadeIn,
    );

    test('off or mid-track is full volume', () {
      expect(gain(100000, fade: 0), 1.0);
      expect(gain(199000, fade: 0), 1.0);
      expect(gain(100000), 1.0);
    });

    test('fades out over the last half of the window, only if preloaded', () {
      expect(gain(200000 - 3000), closeTo(1.0, 1e-9));
      expect(gain(200000 - 1500), closeTo(0.7071, 1e-3));
      expect(gain(200000), closeTo(0.0, 1e-9));
      expect(gain(199000, next: false), 1.0);
    });

    test('fades in after an automatic advance only', () {
      expect(gain(0, fadeIn: true), closeTo(0.0, 1e-9));
      expect(gain(1500, fadeIn: true), closeTo(0.7071, 1e-3));
      expect(gain(3000, fadeIn: true), closeTo(1.0, 1e-9));
      expect(gain(0, fadeIn: false), 1.0);
    });

    test('is monotonic while fading out', () {
      var last = 1.0;
      for (var ms = 197000; ms <= 200000; ms += 250) {
        final g = gain(ms);
        expect(g, lessThanOrEqualTo(last + 1e-9));
        last = g;
      }
    });
  });

  group('stream URL expiry', () {
    final now = DateTime.utc(2026, 1, 1, 12);
    String url(DateTime expiry) =>
        'https://x/videoplayback?expire=${expiry.millisecondsSinceEpoch ~/ 1000}&itag=140';

    test('far-away expiry is fine', () {
      expect(
        streamUrlExpiresSoon(url(now.add(const Duration(hours: 5))), now: now),
        isFalse,
      );
    });

    test('expiring or expired URLs are stale', () {
      expect(
        streamUrlExpiresSoon(
          url(now.add(const Duration(minutes: 5))),
          now: now,
        ),
        isTrue,
      );
      expect(
        streamUrlExpiresSoon(
          url(now.subtract(const Duration(hours: 1))),
          now: now,
        ),
        isTrue,
      );
    });

    test('URLs without expire are never stale', () {
      expect(streamUrlExpiresSoon('https://x/a.mp3', now: now), isFalse);
    });
  });
}
