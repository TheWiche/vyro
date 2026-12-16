import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/features/music_player/data/datasources/yt_music_service.dart';
import 'package:vyro/features/music_player/data/models/vyro_audio_track.dart';
import 'package:vyro/features/music_player/presentation/bloc/music_player_cubit.dart';

import 'support/vyro_test_fakes.dart';

VyroAudioTrack _local(int i) => VyroAudioTrack(
  path: '/music/local$i.mp3',
  title: 'Local $i',
  artist: 'Artist $i',
);

const _online = VyroAudioTrack(
  path: 'ytm://zzz',
  videoId: 'zzz',
  title: 'Online only',
  artist: 'Someone',
  isOnlineTrack: true,
);

class _Cubit extends MusicPlayerCubit {
  _Cubit({required bool online})
    : super(
        playerService: VyroFakePlayerService(),
        ytMusicService: YtMusicService(
          client: MockClient(
            (_) async => throw http.ClientException('offline'),
          ),
        ),
        streamResolver: (_, _) async => throw http.ClientException('offline'),
        onlineCheck: () async => online,
      );

  void seed(List<VyroAudioTrack> library) =>
      emit(state.copyWith(libraryTracks: library));
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    await SettingsService.instance.reload();
    await SettingsService.instance.setAutoplayEnabled(true);
  });

  final library = [for (var i = 0; i < 6; i++) _local(i)];

  test('offline, a finished queue continues with saved songs', () async {
    final cubit = _Cubit(online: false)..seed(library);
    await cubit.playTrack(library.first, queue: [library.first]);
    await _settle();

    final queued = cubit.state.queue.map((t) => t.path).toList();
    expect(queued.first, library.first.path);
    expect(queued.toSet(), library.map((t) => t.path).toSet());
    expect(queued.length, library.length, reason: 'no repeats');
    await cubit.close();
  });

  test('online, a local queue is left as the listener built it', () async {
    final cubit = _Cubit(online: true)..seed(library);
    await cubit.playTrack(library.first, queue: [library.first]);
    await _settle();

    expect(cubit.state.queue.length, 1);
    await cubit.close();
  });

  test('autoplay off stays off without internet', () async {
    await SettingsService.instance.setAutoplayEnabled(false);
    final cubit = _Cubit(online: false)..seed(library);
    await cubit.playTrack(library.first, queue: [library.first]);
    await _settle();

    expect(cubit.state.queue.length, 1);
    await cubit.close();
  });

  test(
    'offline, a song that needs internet is skipped for a saved one',
    () async {
      final cubit = _Cubit(online: false)..seed(library);
      await cubit.playTrack(_online, queue: const [_online]);
      await _settle();

      final current = cubit.state.currentTrack!;
      expect(current.isStreamTrack, isFalse);
      expect(cubit.state.isPlaying, isTrue);
      expect(cubit.state.errorMessage, contains('Sin internet'));
      await cubit.close();
    },
  );
}
