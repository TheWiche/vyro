part of '../music_tab.dart';

// ignore_for_file: invalid_use_of_protected_member

/// Hero blocks (phone and desktop) and the recents grid.
extension _MusicTabHero on _MusicTabState {
  /// Two columns: the hero (big art + controls) and a "Volver a escuchar" grid.
  Widget _buildHeroDesktop(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
    VyroAudioTrack track,
    List<VyroAudioTrack> recents,
    List<VyroAudioTrack> discs,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final isCurrent = state.currentTrack?.path == track.path;
    final playing = isCurrent && state.isPlaying;

    void onPlay() {
      if (isCurrent) {
        cubit.togglePlayPause();
      } else {
        cubit.playTrack(track, queue: recents);
      }
    }

    final caption = playing
        ? 'Sonando ahora'
        : (isCurrent ? 'En pausa' : 'Retoma donde lo dejaste');
    final action = playing ? 'Pausar' : (isCurrent ? 'Reanudar' : 'Escuchar');

    return VyroTint(
      artworkPath: track.artworkPath,
      thumbnailUrl: track.thumbnailUrl,
      builder: (context, tint) {
        final wash = tint == null
            ? tokens.surface
            : Color.lerp(tokens.surface, tint, 0.16)!;

        Widget info() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (isCurrent) ...[
                  VyroPulseGlyph(
                    active: playing,
                    size: 14,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.bodySmall.copyWith(
                      color: isCurrent ? tokens.primary : tokens.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              track.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.headingMedium.copyWith(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                height: 1.12,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              track.displayArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.bodySmall.copyWith(
                fontSize: 14,
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: 22),
            BlocSelector<MusicPlayerCubit, MusicPlayerState, double>(
              selector: (s) =>
                  s.currentTrack?.path == track.path ? s.progress : 0.0,
              builder: (context, progress) => VyroTrackWaveform(
                track: isCurrent ? track : null,
                seed: track.path,
                progress: progress,
                height: 40,
                barWidth: 3,
                gap: 3,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                _tvFocusable(
                  semanticLabel: action,
                  autofocus: true,
                  radius: playing ? 18 : 28,
                  scale: 1.08,
                  onTap: onPlay,
                  child: Semantics(
                    button: true,
                    label: action,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: onPlay,
                        child: AnimatedContainer(
                          duration: _dur(tokens, VyroMotion.base),
                          curve: VyroMotion.snap,
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: tokens.primary,
                            borderRadius: BorderRadius.circular(
                              playing ? 18 : 28,
                            ),
                          ),
                          child: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 30,
                            color: tokens.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    action,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () =>
                      _showTrackContextMenu(context, tokens, track),
                  tooltip: 'Más opciones',
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        );

        final left = AnimatedContainer(
          duration: _dur(tokens, VyroMotion.slow),
          curve: VyroMotion.settle,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: wash,
            borderRadius: BorderRadius.circular(28),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              final inner = c.maxWidth;
              final sideBySide = inner >= 560;
              final artSize = sideBySide || inner >= 280 ? 280.0 : inner;
              final art = _tvFocusable(
                semanticLabel: '$action: ${track.title}',
                radius: 24,
                scale: 1.03,
                onTap: onPlay,
                onLongPress: () =>
                    _showTrackContextMenu(context, tokens, track),
                child: Semantics(
                  button: true,
                  label: '$action: ${track.title}',
                  excludeSemantics: true,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: onPlay,
                      onSecondaryTapDown: (_) =>
                          _showTrackContextMenu(context, tokens, track),
                      child: VyroArt(
                        artworkPath: track.artworkPath,
                        thumbnailUrl: track.thumbnailUrl,
                        size: artSize,
                        radius: 24,
                        fallbackIcon: Icons.music_note_rounded,
                      ),
                    ),
                  ),
                ),
              );
              if (sideBySide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    art,
                    const SizedBox(width: 28),
                    Expanded(child: info()),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [art, const SizedBox(height: 22), info()],
              );
            },
          ),
        );

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMusicDesktopPad),
          child: discs.isEmpty
              ? left
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 32),
                    Expanded(
                      child: _buildRecentsGrid(
                        context,
                        tokens,
                        state,
                        discs,
                        recents,
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildRecentsGrid(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
    List<VyroAudioTrack> discs,
    List<VyroAudioTrack> recents,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Volver a escuchar',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: VyroTypography.headingMedium.copyWith(
            fontSize: 21,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: tokens.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 520 ? 3 : 2;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 8,
                mainAxisSpacing: 4,
                mainAxisExtent: kMusicRowExtent,
              ),
              itemCount: discs.length,
              itemBuilder: (_, i) {
                final t = discs[i];
                final active = state.currentTrack?.path == t.path;
                return VyroTrackRow(
                  key: ValueKey('recent_${t.path}'),
                  track: t,
                  compact: true,
                  artSize: 56,
                  isActive: active,
                  isPlaying: active && state.isPlaying,
                  isFavorite: state.favoritePaths.contains(t.path),
                  tokens: tokens,
                  onTap: () => cubit.playTrack(t, queue: recents),
                  onFavoriteToggle: () => cubit.toggleFavorite(t.path),
                  onLongPress: () => _showTrackContextMenu(context, tokens, t),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildHero(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicPlayerState state,
    VyroAudioTrack track,
    List<VyroAudioTrack> recents,
  ) {
    final cubit = context.read<MusicPlayerCubit>();
    final isCurrent = state.currentTrack?.path == track.path;
    final playing = isCurrent && state.isPlaying;

    void onPlay() {
      if (isCurrent) {
        cubit.togglePlayPause();
      } else {
        cubit.playTrack(track, queue: recents);
      }
    }

    final caption = playing
        ? 'Sonando ahora'
        : (isCurrent ? 'En pausa' : 'Retoma donde lo dejaste');
    final action = playing ? 'Pausar' : (isCurrent ? 'Reanudar' : 'Escuchar');

    return VyroTint(
      artworkPath: track.artworkPath,
      thumbnailUrl: track.thumbnailUrl,
      builder: (context, tint) {
        final wash = tint == null
            ? tokens.surface
            : Color.lerp(tokens.surface, tint, 0.16)!;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: AnimatedContainer(
            duration: _dur(tokens, VyroMotion.slow),
            curve: VyroMotion.settle,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: wash,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      button: true,
                      label: '$action: ${track.title}',
                      excludeSemantics: true,
                      child: GestureDetector(
                        onTap: onPlay,
                        child: VyroArt(
                          artworkPath: track.artworkPath,
                          thumbnailUrl: track.thumbnailUrl,
                          size: 116,
                          radius: 22,
                          fallbackIcon: Icons.music_note_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (isCurrent) ...[
                                  VyroPulseGlyph(
                                    active: playing,
                                    size: 14,
                                    color: tokens.primary,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child: Text(
                                    caption,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: VyroTypography.bodySmall.copyWith(
                                      color: isCurrent
                                          ? tokens.primary
                                          : tokens.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              track.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: VyroTypography.headingMedium.copyWith(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                                height: 1.15,
                                color: tokens.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              track.displayArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: VyroTypography.bodySmall.copyWith(
                                fontSize: 13,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                BlocSelector<MusicPlayerCubit, MusicPlayerState, double>(
                  selector: (s) =>
                      s.currentTrack?.path == track.path ? s.progress : 0.0,
                  builder: (context, progress) => VyroTrackWaveform(
                    track: isCurrent ? track : null,
                    seed: track.path,
                    progress: progress,
                    height: 36,
                    barWidth: 3,
                    gap: 3,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Semantics(
                      button: true,
                      label: action,
                      child: GestureDetector(
                        onTap: onPlay,
                        child: AnimatedContainer(
                          duration: _dur(tokens, VyroMotion.base),
                          curve: VyroMotion.snap,
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: tokens.primary,
                            borderRadius: BorderRadius.circular(
                              playing ? 18 : 28,
                            ),
                          ),
                          child: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 30,
                            color: tokens.onPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        action,
                        style: VyroTypography.label.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          _showTrackContextMenu(context, tokens, track),
                      tooltip: 'Más opciones',
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
