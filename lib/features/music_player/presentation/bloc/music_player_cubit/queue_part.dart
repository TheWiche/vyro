part of '../music_player_cubit.dart';

/// Queue editing and local custom playlists.
mixin _QueueMixin on _MusicPlayerCubitBase {
  /// Queues [track] after the songs already queued by hand, ahead of the rest
  /// of the list and of the similar songs.
  void addToQueue(VyroAudioTrack track) {
    if (state.queuedPaths.contains(track.path)) return;
    _queueByHand(track, first: false);
  }

  /// Queues [track] to be the very next song.
  void playNextInQueue(VyroAudioTrack track) =>
      _queueByHand(track, first: true);

  void _queueByHand(VyroAudioTrack track, {required bool first}) {
    if (state.queue.isEmpty) {
      unawaited(playTrack(track, queue: [track]));
      return;
    }
    if (state.currentTrack?.path == track.path) return;

    var current = state.currentIndex;
    final next = List<VyroAudioTrack>.from(state.queue);
    final existing = next.indexWhere((t) => t.path == track.path);
    if (existing >= 0) {
      next.removeAt(existing);
      if (existing < current) current--;
    }

    var at = current >= 0 ? current + 1 : next.length;
    if (!first) {
      while (at < next.length && state.queuedPaths.contains(next[at].path)) {
        at++;
      }
    }
    next.insert(at, track);
    emit(
      state.copyWith(
        queue: next,
        currentIndex: current,
        queuedPaths: {...state.queuedPaths, track.path},
        suggestedPaths: {...state.suggestedPaths}..remove(track.path),
      ),
    );
    if (current >= 0) _scheduleNextTrackPrefetch(current);
  }

  /// Empties the hand-made queue; the list and the current song stay.
  void clearUserQueue() {
    if (state.queuedPaths.isEmpty) return;
    final currentPath = state.currentTrack?.path;
    final next = state.queue
        .where(
          (t) => t.path == currentPath || !state.queuedPaths.contains(t.path),
        )
        .toList();
    emit(
      state.copyWith(
        queue: next,
        currentIndex: next.indexWhere((t) => t.path == currentPath),
        queuedPaths: const {},
      ),
    );
    _refreshPreload();
  }

  @override
  Future<void> playQueueIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await _startTrackAt(index);
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    final path = state.queue[index].path;
    final queued = {...state.queuedPaths}..remove(path);
    final suggested = {...state.suggestedPaths}..remove(path);
    if (index == state.currentIndex) {
      final nextQueue = List<VyroAudioTrack>.from(state.queue)..removeAt(index);
      if (nextQueue.isEmpty) {
        await stop();
        if (!isClosed) {
          emit(
            state.copyWith(
              queue: const [],
              currentIndex: -1,
              queuedPaths: const {},
              suggestedPaths: const {},
              clearContext: true,
            ),
          );
        }
        return;
      }
      final nextIdx = index.clamp(0, nextQueue.length - 1);
      emit(
        state.copyWith(
          queue: nextQueue,
          currentIndex: nextIdx,
          queuedPaths: queued,
          suggestedPaths: suggested,
        ),
      );
      await _startTrackAt(nextIdx);
      return;
    }

    final nextQueue = List<VyroAudioTrack>.from(state.queue)..removeAt(index);
    final newCurrent = index < state.currentIndex
        ? state.currentIndex - 1
        : state.currentIndex;
    emit(
      state.copyWith(
        queue: nextQueue,
        currentIndex: newCurrent,
        queuedPaths: queued,
        suggestedPaths: suggested,
      ),
    );
    _refreshPreload();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    final len = state.queue.length;
    if (oldIndex < 0 || oldIndex >= len || newIndex < 0 || newIndex >= len) {
      return;
    }
    if (oldIndex == newIndex) return;

    final nextQueue = List<VyroAudioTrack>.from(state.queue);
    final moved = nextQueue.removeAt(oldIndex);
    nextQueue.insert(newIndex, moved);

    var nextCurrent = state.currentIndex;
    if (nextCurrent == oldIndex) {
      nextCurrent = newIndex;
    } else if (oldIndex < nextCurrent && newIndex >= nextCurrent) {
      nextCurrent -= 1;
    } else if (oldIndex > nextCurrent && newIndex <= nextCurrent) {
      nextCurrent += 1;
    }

    // A moved song takes the section it is dropped in.
    final queued = {...state.queuedPaths};
    final suggested = {...state.suggestedPaths};
    if (newIndex != nextCurrent) {
      queued.remove(moved.path);
      suggested.remove(moved.path);
      if (newIndex > nextCurrent) {
        final before = nextQueue[newIndex - 1].path;
        if (newIndex == nextCurrent + 1 || state.queuedPaths.contains(before)) {
          queued.add(moved.path);
        } else if (state.suggestedPaths.contains(before)) {
          suggested.add(moved.path);
        }
      }
    }

    emit(
      state.copyWith(
        queue: nextQueue,
        currentIndex: nextCurrent,
        queuedPaths: queued,
        suggestedPaths: suggested,
      ),
    );
    if (nextCurrent >= 0) {
      _scheduleNextTrackPrefetch(nextCurrent);
    }
  }

  /// A song saved to the list being played also joins it, before the similar
  /// songs.
  void _extendPlayingList(String playlistId, VyroAudioTrack track) {
    if (playlistId != state.contextId || state.currentTrack == null) return;
    if (state.queue.any((t) => t.path == track.path)) return;
    var at = state.queue.indexWhere(
      (t) => state.suggestedPaths.contains(t.path),
      state.currentIndex + 1,
    );
    if (at < 0) at = state.queue.length;
    emit(state.copyWith(queue: [...state.queue]..insert(at, track)));
    _refreshPreload();
  }

  // ─── Local Custom Playlists ────────────────────────────────────────────────

  Future<VyroLocalPlaylist> createLocalPlaylist(
    String name, {
    List<VyroAudioTrack> initialTracks = const [],
    String? sourceUrl,
  }) async {
    final trimmed = name.trim().isEmpty ? 'Mi lista' : name.trim();
    final playlist = VyroLocalPlaylist(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      tracks: List<VyroAudioTrack>.unmodifiable(initialTracks),
      sourceUrl: sourceUrl,
    );
    final updated = [playlist, ...state.localPlaylists];
    emit(state.copyWith(localPlaylists: updated));
    await _persistPlaylists(updated);
    return playlist;
  }

  Future<void> renameLocalPlaylist(String playlistId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final updated = state.localPlaylists
        .map((p) => p.id == playlistId ? p.copyWith(name: trimmed) : p)
        .toList();
    emit(state.copyWith(localPlaylists: updated));
    await _persistPlaylists(updated);
  }

  Future<void> deleteLocalPlaylist(String playlistId) async {
    final updated = state.localPlaylists
        .where((p) => p.id != playlistId)
        .toList();
    emit(state.copyWith(localPlaylists: updated));
    await _persistPlaylists(updated);
  }

  Future<void> addTrackToLocalPlaylist(
    String playlistId,
    VyroAudioTrack track,
  ) async {
    final updated = state.localPlaylists.map((p) {
      if (p.id != playlistId) return p;
      if (p.tracks.any((t) => t.path == track.path)) return p;
      return p.copyWith(tracks: [...p.tracks, track]);
    }).toList();
    emit(state.copyWith(localPlaylists: updated));
    _extendPlayingList(playlistId, track);
    await _persistPlaylists(updated);
  }

  Future<void> removeTrackFromLocalPlaylist(
    String playlistId,
    int trackIndex,
  ) async {
    final updated = state.localPlaylists.map((p) {
      if (p.id != playlistId) return p;
      if (trackIndex < 0 || trackIndex >= p.tracks.length) return p;
      final copy = List<VyroAudioTrack>.from(p.tracks)..removeAt(trackIndex);
      return p.copyWith(tracks: copy);
    }).toList();
    emit(state.copyWith(localPlaylists: updated));
    await _persistPlaylists(updated);
  }

  /// Turns a shared list into one of the app's. It appears at once and fills
  /// in order as each song is found; [songs] that fail are counted as
  /// missing. Importing the same link again only adds what is new.
  ///
  /// [onCreated] runs as soon as the list exists.
  Future<PlaylistImportResult> importPlaylist({
    required String name,
    required String sourceUrl,
    required List<Future<VyroAudioTrack?> Function()> songs,
    void Function(VyroLocalPlaylist playlist)? onCreated,
    int concurrency = 4,
  }) async {
    VyroLocalPlaylist? playlist = state.localPlaylists
        .where((p) => p.sourceUrl == sourceUrl)
        .firstOrNull;
    final isNew = playlist == null;
    playlist ??= await createLocalPlaylist(name, sourceUrl: sourceUrl);
    final id = playlist.id;
    onCreated?.call(playlist);

    final found = List<VyroAudioTrack?>.filled(songs.length, null);
    final done = List<bool>.filled(songs.length, false);
    var nextToTake = 0;
    var nextToSave = 0;
    var missing = 0;
    var deleted = false;

    // Saves every song whose turn has come, keeping the original order.
    Future<void> flush() async {
      final ready = <VyroAudioTrack>[];
      while (nextToSave < songs.length && done[nextToSave]) {
        final track = found[nextToSave++];
        if (track == null) {
          missing++;
        } else {
          ready.add(track);
        }
      }
      for (final track in ready) {
        await addTrackToLocalPlaylist(id, track);
      }
    }

    var saving = Future<void>.value();
    Future<void> worker() async {
      while (nextToTake < songs.length && !deleted && !isClosed) {
        final i = nextToTake++;
        try {
          found[i] = await songs[i]();
        } catch (_) {}
        done[i] = true;
        if (isClosed) return;
        deleted = !state.localPlaylists.any((p) => p.id == id);
        if (!deleted) await (saving = saving.then((_) => flush()));
      }
    }

    await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
    // Nothing found (no connection, say): don't leave an empty list behind.
    if (isNew && !deleted && !isClosed && found.every((t) => t == null)) {
      await deleteLocalPlaylist(id);
    }
    return PlaylistImportResult(
      playlistId: id,
      found: found.whereType<VyroAudioTrack>().length,
      missing: missing,
      cancelled: deleted,
    );
  }

  Future<void> _persistPlaylists(List<VyroLocalPlaylist> lists) async {
    try {
      await SettingsService.instance.saveLocalPlaylists(
        lists.map((p) => p.toJsonMap()).toList(),
      );
    } catch (_) {}
  }
}
