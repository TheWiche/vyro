part of '../vyro_collection_detail_screen.dart';

extension _CollectionDetailActions on _VyroCollectionDetailScreenState {
  void _playAll(List<VyroAudioTrack> tracks, {bool shuffled = false}) {
    if (tracks.isEmpty) return;
    final list = List<VyroAudioTrack>.from(tracks);
    if (shuffled && list.length > 1) {
      list.shuffle(Random());
    }
    _play(list.first, list);
  }

  /// Plays [tracks] as this list, starting at [track].
  void _play(VyroAudioTrack track, List<VyroAudioTrack> tracks) {
    final cubit = context.read<MusicPlayerCubit>();
    final local = cubit.state.localPlaylists
        .where((p) => p.id == widget.localPlaylistId)
        .firstOrNull;
    cubit.playTrack(
      track,
      queue: tracks,
      contextId: local?.id,
      contextName: local?.name ?? _detail?.title ?? widget.collection?.title,
    );
  }

  void _queue(VyroAudioTrack track, {required bool next}) {
    final cubit = context.read<MusicPlayerCubit>();
    if (next) {
      cubit.playNextInQueue(track);
    } else {
      cubit.addToQueue(track);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(next ? 'Sonará a continuación' : 'Añadida a la cola'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _showQueueSheet(VyroAudioTrack track) async {
    final tokens = VyroThemeTokens.of(context);
    final next = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: tokens.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.playlist_play_rounded),
              title: const Text('Reproducir siguiente'),
              onTap: () => Navigator.of(ctx).pop(true),
            ),
            ListTile(
              leading: const Icon(Icons.queue_music_rounded),
              title: const Text('Añadir a la cola'),
              onTap: () => Navigator.of(ctx).pop(false),
            ),
          ],
        ),
      ),
    );
    if (next != null && mounted) _queue(track, next: next);
  }

  void _downloadAllTracks(List<VyroAudioTrack> tracks) {
    final streamable = tracks.where((t) => t.shareableUrl != null).toList();
    if (streamable.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Todas estas canciones ya están guardadas localmente.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      final downloadBloc = context.read<DownloadBloc>();
      final format = SettingsService.instance.getAudioFormat();
      for (final track in streamable) {
        final url = track.shareableUrl!;
        downloadBloc.add(
          EnqueueDownloadEvent(
            url: url,
            mediaType: MediaType.audio,
            quality: VideoQuality.best,
            fileExtension: format.extensionName,
            metadata: MediaMetadata(
              url: url,
              title: track.title,
              author: track.displayArtist,
              thumbnailUrl: track.thumbnailUrl ?? '',
              duration: track.duration,
              platform: 'YouTube',
            ),
          ),
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${streamable.length} canciones enviadas a Descargas (${format.shortLabel})',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo conectar con la cola de descargas.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _downloadSingleTrack(VyroAudioTrack track) {
    final url = track.shareableUrl;
    if (url == null) return;
    try {
      final downloadBloc = context.read<DownloadBloc>();
      final format = SettingsService.instance.getAudioFormat();
      downloadBloc.add(
        EnqueueDownloadEvent(
          url: url,
          mediaType: MediaType.audio,
          quality: VideoQuality.best,
          fileExtension: format.extensionName,
          metadata: MediaMetadata(
            url: url,
            title: track.title,
            author: track.displayArtist,
            thumbnailUrl: track.thumbnailUrl ?? '',
            duration: track.duration,
            platform: 'YouTube',
          ),
        ),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Descargando "${track.title}" (${format.shortLabel})'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {}
  }

  Future<void> _saveRemoteAsLocalPlaylist(
    String name,
    List<VyroAudioTrack> tracks,
  ) async {
    if (tracks.isEmpty) return;
    final pl = await context.read<MusicPlayerCubit>().createLocalPlaylist(
      name,
      initialTracks: tracks,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          VyroDevice.isTv
              ? 'Lista "${pl.name}" creada (${tracks.length} pistas)'
              : 'Guardada la lista "${pl.name}" (${tracks.length} pistas)',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
