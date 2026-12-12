import 'package:flutter/material.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../data/models/vyro_audio_track.dart';
import 'music_tab_shared_widgets.dart';
import 'vyro_desktop_carousel.dart';

class VyroNewPlaylistTile extends StatelessWidget {
  final VyroThemeTokens tokens;
  final double size;
  final bool hasPlaylists;
  final VoidCallback onTap;
  final bool autofocus;

  const VyroNewPlaylistTile({
    super.key,
    required this.tokens,
    required this.size,
    required this.hasPlaylists,
    required this.onTap,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.base;
    return VyroHoverable(
      builder: (context, hovered) => musicTvWrap(
        onTap: onTap,
        autofocus: autofocus,
        radius: 24,
        child: Semantics(
          button: true,
          label: 'Nueva playlist',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: dur,
                  curve: VyroMotion.snap,
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: tokens.primary.withValues(
                      alpha: hovered ? 0.22 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(hovered ? 28 : 22),
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    size: 44,
                    color: tokens.primary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Nueva playlist',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: musicRowTitle(tokens.primary),
                ),
                const SizedBox(height: 2),
                Text(
                  hasPlaylists ? 'Crea otra lista' : 'Empieza tu primera lista',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: musicRowMeta(tokens),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class VyroPlaylistCard extends StatelessWidget {
  final VyroThemeTokens tokens;
  final VyroLocalPlaylist playlist;
  final double size;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;
  final void Function(Offset globalPosition) onMenu;

  const VyroPlaylistCard({
    super.key,
    required this.tokens,
    required this.playlist,
    required this.size,
    required this.onOpen,
    required this.onPlay,
    required this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    final dur = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    final count = playlist.tracks.length;
    return VyroHoverable(
      builder: (context, hoveredByMouse) {
        // TV has no hover: keep the play / options buttons visible.
        final hovered = hoveredByMouse || VyroDevice.isTv;
        return musicTvWrap(
          onTap: onOpen,
          radius: 24,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpen,
            onSecondaryTapDown: (d) => onMenu(d.globalPosition),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: size,
                  height: size,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: AnimatedScale(
                          scale: hovered ? 1.03 : 1,
                          duration: dur,
                          curve: VyroMotion.settle,
                          child: VyroArt(
                            artworkPath: playlist.coverFilePath,
                            thumbnailUrl: playlist.coverUrl,
                            size: size,
                            radius: 22,
                            fallbackIcon: Icons.queue_music_rounded,
                          ),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: AnimatedOpacity(
                          opacity: hovered ? 1 : 0,
                          duration: dur,
                          child: Builder(
                            builder: (ctx) => Material(
                              color: Colors.black.withValues(alpha: 0.5),
                              shape: const CircleBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () {
                                  final box =
                                      ctx.findRenderObject()! as RenderBox;
                                  onMenu(
                                    box.localToGlobal(
                                      Offset(0, box.size.height),
                                    ),
                                  );
                                },
                                child: Tooltip(
                                  message: 'Más opciones',
                                  child: SizedBox(
                                    width: 36,
                                    height: 36,
                                    child: Icon(
                                      Icons.more_horiz_rounded,
                                      size: 20,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (onPlay != null)
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: AnimatedOpacity(
                            opacity: hovered ? 1 : 0,
                            duration: dur,
                            child: Tooltip(
                              message: 'Reproducir playlist',
                              child: Material(
                                color: tokens.primary,
                                shape: const CircleBorder(),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: onPlay,
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Icon(
                                      Icons.play_arrow_rounded,
                                      size: 26,
                                      color: tokens.onPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  playlist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: musicRowTitle(tokens.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  count == 1 ? '1 canción' : '$count canciones',
                  style: musicRowMeta(tokens),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
