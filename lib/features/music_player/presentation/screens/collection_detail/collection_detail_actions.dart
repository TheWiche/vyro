part of '../vyro_collection_detail_screen.dart';

extension _CollectionDetailActions on _VyroCollectionDetailScreenState {
  void _playAll(List<VyroAudioTrack> tracks, {bool shuffled = false}) {
    if (tracks.isEmpty) return;
    final list = List<VyroAudioTrack>.from(tracks);
    if (shuffled && list.length > 1) {
      list.shuffle(Random());
    }
    context.read<MusicPlayerCubit>().playTrack(list.first, queue: list);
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
              ? 'Playlist "${pl.name}" creada (${tracks.length} pistas)'
              : 'Guardada playlist "${pl.name}" (${tracks.length} pistas)',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
