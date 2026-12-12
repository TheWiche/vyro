part of '../music_player_cubit.dart';

/// Queue editing and local custom playlists.
mixin _QueueMixin on _MusicPlayerCubitBase {
  void addToQueue(VyroAudioTrack track) {
    final existingIdx = state.queue.indexWhere((t) => t.path == track.path);
    if (existingIdx >= 0) return;
    emit(state.copyWith(queue: [...state.queue, track]));
    if (state.currentIndex >= 0 &&
        state.queue.length - state.currentIndex <= 3) {
      _scheduleNextTrackPrefetch(state.currentIndex);
    }
  }

  void playNextInQueue(VyroAudioTrack track) {
    final nextQueue = List<VyroAudioTrack>.from(state.queue);
    final existingIdx = nextQueue.indexWhere((t) => t.path == track.path);
    if (existingIdx == state.currentIndex && existingIdx >= 0) return;

    var adjustedCurrent = state.currentIndex;
    if (existingIdx >= 0) {
      nextQueue.removeAt(existingIdx);
      if (existingIdx < adjustedCurrent) {
        adjustedCurrent--;
      }
    }

    final insertAt =
        (adjustedCurrent >= 0 && adjustedCurrent < nextQueue.length)
        ? adjustedCurrent + 1
        : nextQueue.length;
    nextQueue.insert(insertAt, track);
    emit(state.copyWith(queue: nextQueue, currentIndex: adjustedCurrent));
    if (adjustedCurrent >= 0) {
      _scheduleNextTrackPrefetch(adjustedCurrent);
    }
  }

  Future<void> playQueueIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await _startTrackAt(index);
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    if (index == state.currentIndex) {
      final nextQueue = List<VyroAudioTrack>.from(state.queue)..removeAt(index);
      if (nextQueue.isEmpty) {
        await stop();
        if (!isClosed) emit(state.copyWith(queue: const [], currentIndex: -1));
        return;
      }
      final nextIdx = index.clamp(0, nextQueue.length - 1);
      emit(state.copyWith(queue: nextQueue, currentIndex: nextIdx));
      await _startTrackAt(nextIdx);
      return;
    }

    final nextQueue = List<VyroAudioTrack>.from(state.queue)..removeAt(index);
    final newCurrent = index < state.currentIndex
        ? state.currentIndex - 1
        : state.currentIndex;
    emit(state.copyWith(queue: nextQueue, currentIndex: newCurrent));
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
    emit(state.copyWith(queue: nextQueue, currentIndex: nextCurrent));
    if (nextCurrent >= 0) {
      _scheduleNextTrackPrefetch(nextCurrent);
    }
  }

  // ─── Local Custom Playlists ────────────────────────────────────────────────

  Future<VyroLocalPlaylist> createLocalPlaylist(
    String name, {
    List<VyroAudioTrack> initialTracks = const [],
  }) async {
    final trimmed = name.trim().isEmpty ? 'Mi playlist' : name.trim();
    final playlist = VyroLocalPlaylist(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      tracks: List<VyroAudioTrack>.unmodifiable(initialTracks),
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

  Future<void> _persistPlaylists(List<VyroLocalPlaylist> lists) async {
    try {
      await SettingsService.instance.saveLocalPlaylists(
        lists.map((p) => p.toJsonMap()).toList(),
      );
    } catch (_) {}
  }
}
