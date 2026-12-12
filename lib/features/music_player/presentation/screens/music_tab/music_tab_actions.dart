part of '../music_tab.dart';

// ignore_for_file: invalid_use_of_protected_member

/// TV: the big Now Playing screen is already being opened / is open.
bool _tvNowPlayingPushed = false;

/// Search, playlist dialogs, downloads and the track context menu.
extension _MusicTabActions on _MusicTabState {
  Duration _dur(VyroThemeTokens tokens, Duration d) =>
      tokens.reduceAnimations ? Duration.zero : d;

  /// TV only: right after a search result starts playing, open the full Now
  /// Playing screen (what the NowBar opens). Does nothing on phone/desktop, and
  /// never pushes it twice (double Select, or already on top). Back pops to the
  /// results and focus returns to the tapped result.
  void _openNowPlayingOnTv(BuildContext context) {
    if (!VyroDevice.isTv || _tvNowPlayingPushed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    _tvNowPlayingPushed = true;
    final tapped = FocusManager.instance.primaryFocus;
    VyroNowPlayingScreen.open(context).whenComplete(() {
      _tvNowPlayingPushed = false;
      // The route normally restores focus itself; make sure of it when the
      // result row survived but focus fell back to nothing.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final now = FocusManager.instance.primaryFocus;
        final lost = now == null || now is FocusScopeNode;
        if (lost &&
            tapped != null &&
            tapped.context != null &&
            tapped.canRequestFocus) {
          tapped.requestFocus();
        }
      });
    });
  }

  /// Plays an online search result, then opens Now Playing on TV.
  void _playSearchResult(
    BuildContext context,
    VyroAudioTrack track,
    List<VyroAudioTrack> results,
  ) {
    unawaited(
      context.read<MusicPlayerCubit>().playFromSearch(
        track,
        searchResults: results,
      ),
    );
    _openNowPlayingOnTv(context);
  }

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
            platform: 'YouTube',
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
    if (VyroDevice.isTv) {
      // No typing with a remote: the playlist gets a numbered name.
      final cubit = context.read<MusicPlayerCubit>();
      await cubit.createLocalPlaylist(
        vyroAutoPlaylistName(cubit.state.localPlaylists.map((p) => p.name)),
      );
      return;
    }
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
      // TV screens are only 540 dp tall: let the sheet use all of it.
      isScrollControlled: VyroDevice.isTv,
      backgroundColor: tokens.surface,
      constraints: _isDesktop ? const BoxConstraints(maxWidth: 520) : null,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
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
                  'Seguir con música parecida',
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
                  VyroDevice.isTv ? 'Añadir a playlist' : 'Guardar en playlist',
                  style: VyroTypography.label.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  VyroPlaylistPickerSheet.show(context, track);
                },
              ),
              if (VyroDevice.isTv)
                ListTile(
                  leading: Icon(
                    cubit.state.favoritePaths.contains(track.path)
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: tokens.primary,
                  ),
                  title: Text(
                    cubit.state.favoritePaths.contains(track.path)
                        ? 'Quitar de favoritos'
                        : 'Añadir a favoritos',
                    style: VyroTypography.label.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    cubit.toggleFavorite(track.path);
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
