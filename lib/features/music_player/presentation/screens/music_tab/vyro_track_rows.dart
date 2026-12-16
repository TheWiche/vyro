import 'package:flutter/material.dart';
import '../../../data/datasources/yt_music_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../../../shared/widgets/vyro_pulse.dart';
import '../../../data/models/vyro_audio_track.dart';
import 'music_tab_shared_widgets.dart';

String formatTrackDuration(Duration d) {
  if (d.inMilliseconds <= 0) return '';
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

class VyroTrackTableHeader extends StatelessWidget {
  final VyroThemeTokens tokens;

  const VyroTrackTableHeader({super.key, required this.tokens});

  @override
  Widget build(BuildContext context) {
    final style = VyroTypography.bodySmall.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: tokens.textSecondary,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          const SizedBox(width: 58),
          Expanded(flex: 5, child: Text('Título', style: style)),
          Expanded(flex: 3, child: Text('Artista', style: style)),
          Expanded(flex: 3, child: Text('Álbum', style: style)),
          SizedBox(
            width: 72,
            child: Text(
              'Duración',
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.end,
              style: style,
            ),
          ),
          const SizedBox(width: 88),
        ],
      ),
    );
  }
}

/// One row of the desktop track table.
class VyroTrackTableRow extends StatelessWidget {
  final VyroAudioTrack track;
  final bool isActive;
  final bool isPlaying;
  final bool isFavorite;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback onFavoriteToggle;
  final VoidCallback? onDownloadTap;
  final VoidCallback? onLongPress;
  final bool autofocus;

  const VyroTrackTableRow({
    super.key,
    this.autofocus = false,
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.isFavorite,
    required this.tokens,
    required this.onTap,
    required this.onFavoriteToggle,
    this.onDownloadTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return VyroRowShell(
      tokens: tokens,
      onTap: onTap,
      onLongPress: onLongPress,
      autofocus: autofocus,
      child: Row(
        children: [
          VyroArt(
            artworkPath: track.artworkPath,
            thumbnailUrl: track.thumbnailUrl,
            size: 44,
            radius: 12,
            fallbackIcon: Icons.music_note_rounded,
          ),
          const SizedBox(width: 14),
          Expanded(
            flex: 5,
            child: Row(
              children: [
                if (isActive) ...[
                  VyroPulseGlyph(
                    active: isPlaying,
                    size: 14,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: musicRowTitle(
                      isActive ? tokens.primary : tokens.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              track.displayArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: musicRowMeta(tokens),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              track.album ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: musicRowMeta(tokens),
            ),
          ),
          SizedBox(
            width: 72,
            child: Text(
              formatTrackDuration(track.duration),
              textAlign: TextAlign.end,
              style: musicRowMeta(tokens),
            ),
          ),
          SizedBox(
            width: 44,
            child: onDownloadTap == null
                ? null
                : IconButton(
                    onPressed: onDownloadTap,
                    tooltip: 'Descargar',
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.download_rounded,
                      size: 20,
                      color: tokens.textSecondary,
                    ),
                  ),
          ),
          IconButton(
            onPressed: onFavoriteToggle,
            tooltip: isFavorite ? 'Quitar de favoritos' : 'Añadir a favoritos',
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            padding: EdgeInsets.zero,
            icon: Icon(
              isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              size: 20,
              color: isFavorite ? tokens.primary : tokens.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class VyroCollectionRowTile extends StatelessWidget {
  final YtMusicCollectionItem item;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const VyroCollectionRowTile({
    super.key,
    required this.item,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isArtist = item.type == YtMusicCollectionType.artist;
    final badge = switch (item.type) {
      YtMusicCollectionType.album => 'Álbum',
      YtMusicCollectionType.artist => 'Artista',
      YtMusicCollectionType.playlist => 'Playlist',
    };

    return VyroRowShell(
      tokens: tokens,
      onTap: onTap,
      child: Row(
        children: [
          VyroArt(
            thumbnailUrl: item.thumbnailUrl,
            size: 54,
            radius: 14,
            circle: isArtist,
            fallbackIcon: isArtist ? Icons.person_rounded : Icons.album_rounded,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: musicRowTitle(tokens.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  item.subtitle.isNotEmpty ? item.subtitle : badge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: musicRowMeta(tokens),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: tokens.textSecondary.withValues(alpha: 0.7),
          ),
        ],
      ),
    );
  }
}

class VyroTrackRow extends StatelessWidget {
  final VyroAudioTrack track;
  final bool isActive;
  final bool isPlaying;
  final bool isFavorite;
  final bool compact;
  final double artSize;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final VoidCallback onFavoriteToggle;
  final VoidCallback? onDownloadTap;
  final VoidCallback? onLongPress;
  final bool autofocus;

  const VyroTrackRow({
    super.key,
    this.autofocus = false,
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.isFavorite,
    required this.tokens,
    required this.onTap,
    required this.onFavoriteToggle,
    this.artSize = 54,
    this.compact = false,
    this.onDownloadTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return VyroRowShell(
      tokens: tokens,
      onTap: onTap,
      onLongPress: onLongPress,
      autofocus: autofocus,
      child: Row(
        children: [
          VyroArt(
            artworkPath: track.artworkPath,
            thumbnailUrl: track.thumbnailUrl,
            size: artSize,
            radius: 14,
            fallbackIcon: Icons.music_note_rounded,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    if (isActive) ...[
                      VyroPulseGlyph(
                        active: isPlaying,
                        size: 14,
                        color: tokens.primary,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: musicRowTitle(
                          isActive ? tokens.primary : tokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (track.isCachedOffline) ...[
                      Icon(
                        Icons.offline_pin_rounded,
                        size: 12,
                        color: tokens.primary,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        track.displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: musicRowMeta(tokens),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (!compact) ...[
            if (onDownloadTap != null)
              IconButton(
                onPressed: onDownloadTap,
                tooltip: 'Descargar',
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.download_rounded,
                  size: 20,
                  color: tokens.textSecondary,
                ),
              ),
            IconButton(
              onPressed: onFavoriteToggle,
              tooltip: isFavorite
                  ? 'Quitar de favoritos'
                  : 'Añadir a favoritos',
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              padding: EdgeInsets.zero,
              icon: Icon(
                isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 20,
                color: isFavorite ? tokens.primary : tokens.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
