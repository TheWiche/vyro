part of '../music_tab.dart';

// ignore_for_file: invalid_use_of_protected_member

/// Search, playlist dialogs, downloads and the track context menu.
extension _MusicTabActions on _MusicTabState {
  Duration _dur(VyroThemeTokens tokens, Duration d) =>
      tokens.reduceAnimations ? Duration.zero : d;

  void _openEqualizer(BuildContext context) {
    final cubit = context.read<MusicPlayerCubit>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider<MusicPlayerCubit>.value(
        value: cubit,
        child: const VyroEqualizerSheet(),
      ),
    );
  }

  void _submitOnlineSearch([String? overrideQuery]) {
    _searchDebounce?.cancel();
    final q = (overrideQuery ?? _onlineSearchController.text).trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    _setLocalQuery(q, immediate: true);
    context.read<MusicPlayerCubit>().searchOnlineMusic(q);
  }

  /// Updates the local-match query now (`immediate`) or after 150 ms.
  void _setLocalQuery(String raw, {bool immediate = false}) {
    _localDebounce?.cancel();
    final q = raw.trim();
    void apply() {
      if (!mounted || q == _localQuery) return;
      setState(() {
        _localQuery = q;
        _localExpanded = false;
      });
    }

    if (immediate || q.isEmpty) {
      apply();
    } else {
      _localDebounce = Timer(const Duration(milliseconds: 150), apply);
    }
  }

  void _onOnlineSearchChanged(String rawText) {
    setState(() {});
    _searchDebounce?.cancel();
    final q = rawText.trim();
    final cubit = context.read<MusicPlayerCubit>();
    _setLocalQuery(q);
    if (q.isEmpty) {
      cubit.searchOnlineMusic('');
      return;
    }
    if (q.length < 2) return;
    _searchDebounce = Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      final latest = _onlineSearchController.text.trim();
      if (latest.length >= 2 && latest != cubit.state.exploreQuery) {
        cubit.searchOnlineMusic(latest);
      }
    });
  }

  /// Permanent downloads are not offered on TV (music player only).
  bool get _canDownloadTracks => !VyroDevice.isTv;

  void _downloadTrackPermanently(BuildContext context, VyroAudioTrack track) {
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
            platform: 'YouTube Music',
          ),
        ),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Descargando "${track.title}" (${format.shortLabel}) en Descargas',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Servicio de descargas no disponible'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _promptCreatePlaylist(
    BuildContext context,
    VyroThemeTokens tokens,
  ) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'Nueva playlist',
          style: VyroTypography.headingSmall.copyWith(
            color: tokens.textPrimary,
          ),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: VyroTypography.bodyMedium.copyWith(color: tokens.textPrimary),
          decoration: const InputDecoration(
            hintText: 'Ej. Favoritas, Viaje, Cardio...',
          ),
          onSubmitted: (v) => Navigator.of(dialogCtx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(controller.text),
            child: const Text('Crear'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !context.mounted) return;
    await context.read<MusicPlayerCubit>().createLocalPlaylist(name);
  }

  Future<void> _promptRenamePlaylist(
    BuildContext context,
    VyroThemeTokens tokens,
    VyroLocalPlaylist pl,
  ) async {
    final controller = TextEditingController(text: pl.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'Renombrar playlist',
          style: VyroTypography.headingSmall.copyWith(
            color: tokens.textPrimary,
          ),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: VyroTypography.bodyMedium.copyWith(color: tokens.textPrimary),
          onSubmitted: (v) => Navigator.of(dialogCtx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(controller.text),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !context.mounted) return;
    await context.read<MusicPlayerCubit>().renameLocalPlaylist(pl.id, name);
  }

  void _showTrackContextMenu(
    BuildContext context,
    VyroThemeTokens tokens,
    VyroAudioTrack track,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surface,
      constraints: _isDesktop ? const BoxConstraints(maxWidth: 520) : null,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.headingSmall.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                track.displayArtist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                autofocus: VyroDevice.isTv,
                leading: Icon(Icons.radio_rounded, color: tokens.primary),
                title: Text(
                  'Iniciar radio similar',
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                subtitle: Text(
                  'Reproducir esta canción y seguir con temas parecidos',
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  cubit.startSimilarRadio(track);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.playlist_play_rounded,
                  color: tokens.primary,
                ),
                title: Text(
                  'Reproducir siguiente',
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  cubit.playNextInQueue(track);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.queue_music_rounded,
                  color: tokens.textPrimary,
                ),
                title: Text(
                  'Añadir a la cola',
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  cubit.addToQueue(track);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.playlist_add_rounded,
                  color: tokens.primary,
                ),
                title: Text(
                  'Guardar en playlist',
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  VyroPlaylistPickerSheet.show(context, track);
                },
              ),
              if (_canDownloadTracks &&
                  track.isStreamTrack &&
                  track.shareableUrl != null)
                ListTile(
                  leading: Icon(Icons.download_rounded, color: tokens.primary),
                  title: Text(
                    'Descargar permanentemente',
                    style: VyroTypography.label.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Guardar archivo permanente en Biblioteca',
                    style: VyroTypography.bodySmall.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _downloadTrackPermanently(context, track);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
