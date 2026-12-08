import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_dimensions.dart';
import '../../core/theme/vyro_typography.dart';
import '../../features/music_player/data/models/vyro_audio_track.dart';
import '../../features/music_player/presentation/bloc/music_player_cubit.dart';
import '../../features/music_player/presentation/bloc/music_player_state.dart';
import '../../features/music_player/presentation/widgets/vyro_timeline_bar.dart';
import '../widgets/vyro_logo.dart';

/// Shared responsive breakpoint where VYRO transitions from mobile bottom-nav
/// layout to desktop sidebar + docked transport bar layout.
const double kVyroDesktopBreakpoint = 840.0;

class VyroDesktopSidebar extends StatelessWidget {
  final int currentIndex;
  final int activeDownloadsCount;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onOpenSettings;

  const VyroDesktopSidebar({
    super.key,
    required this.currentIndex,
    required this.activeDownloadsCount,
    required this.onDestinationSelected,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return Container(
      width: 224,
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(
          right: BorderSide(color: tokens.border, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 22, 16, 18),
            child: VyroLogo(size: 28, showWordmark: true),
          ),
          Divider(height: 1, color: tokens.border),
          const SizedBox(height: 12),
          _SidebarNavTile(
            icon: Icons.home_outlined,
            selectedIcon: Icons.home_rounded,
            label: 'Inicio',
            selected: currentIndex == 0,
            tokens: tokens,
            onTap: () => onDestinationSelected(0),
          ),
          _SidebarNavTile(
            icon: Icons.music_note_outlined,
            selectedIcon: Icons.music_note_rounded,
            label: 'Música',
            selected: currentIndex == 1,
            tokens: tokens,
            onTap: () => onDestinationSelected(1),
          ),
          _SidebarNavTile(
            icon: Icons.download_outlined,
            selectedIcon: Icons.download_rounded,
            label: 'Descargas',
            selected: currentIndex == 2,
            badgeCount: activeDownloadsCount,
            tokens: tokens,
            onTap: () => onDestinationSelected(2),
          ),
          _SidebarNavTile(
            icon: Icons.folder_outlined,
            selectedIcon: Icons.folder_rounded,
            label: 'Biblioteca',
            selected: currentIndex == 3,
            tokens: tokens,
            onTap: () => onDestinationSelected(3),
          ),
          const Spacer(),
          Divider(height: 1, color: tokens.border),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: _SidebarNavTile(
              icon: Icons.settings_outlined,
              selectedIcon: Icons.settings_rounded,
              label: 'Ajustes',
              selected: false,
              tokens: tokens,
              onTap: onOpenSettings,
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarNavTile extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final int badgeCount;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _SidebarNavTile({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    this.badgeCount = 0,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tokens.primary : tokens.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        color: selected
            ? tokens.primary.withValues(alpha: 0.13)
            : Colors.transparent,
        borderRadius: VyroDimensions.radiusMedium,
        child: InkWell(
          borderRadius: VyroDimensions.radiusMedium,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Icon(
                  selected ? selectedIcon : icon,
                  color: fg,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: VyroTypography.label.copyWith(
                      fontSize: 14,
                      color: selected ? tokens.textPrimary : tokens.textSecondary,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: tokens.primary,
                      borderRadius: VyroDimensions.radiusFull,
                    ),
                    child: Text(
                      '$badgeCount',
                      style: VyroTypography.metricSmall.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: tokens.onPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Wide desktop transport bar docked at the bottom with track info, interactive
/// timeline scrubbing, transport toggles, queue & equalizer access.
class VyroDesktopPlayerBar extends StatelessWidget {
  final VoidCallback onOpenFullPlayer;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenEqualizer;

  const VyroDesktopPlayerBar({
    super.key,
    required this.onOpenFullPlayer,
    required this.onOpenQueue,
    required this.onOpenEqualizer,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
      buildWhen: (prev, curr) =>
          prev.currentTrack?.path != curr.currentTrack?.path ||
          prev.isPlaying != curr.isPlaying ||
          prev.isBuffering != curr.isBuffering ||
          prev.shuffleEnabled != curr.shuffleEnabled ||
          prev.repeatMode != curr.repeatMode ||
          prev.favoritePaths != curr.favoritePaths ||
          prev.equalizerEnabled != curr.equalizerEnabled ||
          prev.queue.length != curr.queue.length,
      builder: (context, state) {
        final track = state.currentTrack;
        if (track == null) return const SizedBox.shrink();

        final cubit = context.read<MusicPlayerCubit>();
        final isFav = state.favoritePaths.contains(track.path);

        return Container(
          height: 86,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          decoration: BoxDecoration(
            color: tokens.surface,
            border: Border(
              top: BorderSide(color: tokens.border, width: 1),
            ),
          ),
          child: Row(
            children: [
              // Track artwork + title + artist + favorite
              Expanded(
                flex: 3,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: onOpenFullPlayer,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: _DesktopTrackThumb(track: track, tokens: tokens),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: onOpenFullPlayer,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: VyroTypography.label.copyWith(
                                        fontSize: 14,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (track.isCachedOffline) ...[
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.offline_pin_rounded,
                                      size: 13,
                                      color: tokens.primary,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                state.isBuffering
                                    ? '${track.displayArtist} · Cargando...'
                                    : track.displayArtist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: VyroTypography.bodySmall.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => cubit.toggleFavorite(track.path),
                      tooltip:
                          isFav ? 'Quitar de favoritos' : 'Añadir a favoritos',
                      icon: Icon(
                        isFav
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: isFav ? tokens.primary : tokens.textSecondary,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),

              // Center transport buttons + live interactive scrubber
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            onPressed: cubit.toggleShuffle,
                            tooltip: 'Aleatorio',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.shuffle_rounded,
                              size: 18,
                              color: state.shuffleEnabled
                                  ? tokens.primary
                                  : tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: cubit.previousTrack,
                            tooltip: 'Anterior',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.skip_previous_rounded,
                              size: 24,
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            borderRadius: VyroDimensions.radiusFull,
                            onTap: cubit.togglePlayPause,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: tokens.primary,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                state.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 22,
                                color: tokens.onPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: cubit.nextTrack,
                            tooltip: 'Siguiente',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.skip_next_rounded,
                              size: 24,
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: cubit.cycleRepeatMode,
                            tooltip: 'Repetir',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              state.repeatMode == VyroRepeatMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              size: 18,
                              color: state.repeatMode != VyroRepeatMode.off
                                  ? tokens.primary
                                  : tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      VyroTimelineBar(tokens: tokens, compact: true),
                    ],
                  ),
                ),
              ),

              // Right utilities: EQ, Queue, Expand
              Expanded(
                flex: 3,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      onPressed: onOpenEqualizer,
                      tooltip: 'Ecualizador DSP',
                      icon: Icon(
                        Icons.equalizer_rounded,
                        size: 20,
                        color: state.equalizerEnabled
                            ? tokens.primary
                            : tokens.textSecondary,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onOpenQueue,
                      icon: Icon(
                        Icons.queue_music_rounded,
                        size: 19,
                        color: tokens.textSecondary,
                      ),
                      label: Text(
                        '${state.queue.length}',
                        style: VyroTypography.metricSmall.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: onOpenFullPlayer,
                      tooltip: 'Expandir reproductor',
                      icon: Icon(
                        Icons.open_in_full_rounded,
                        size: 19,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DesktopTrackThumb extends StatelessWidget {
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;

  const _DesktopTrackThumb({required this.track, required this.tokens});

  @override
  Widget build(BuildContext context) {
    Widget img;
    if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
      img = Image.file(
        File(track.artworkPath!),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(),
      );
    } else if (track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty) {
      img = Image.network(
        track.thumbnailUrl!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(),
      );
    } else {
      img = _fallback();
    }

    return Container(
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        color: tokens.elevated,
        borderRadius: VyroDimensions.radiusSmall,
        border: Border.all(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: img,
    );
  }

  Widget _fallback() {
    return Container(
      color: tokens.elevated,
      child: Icon(
        Icons.music_note_rounded,
        color: tokens.primary,
        size: 22,
      ),
    );
  }
}
