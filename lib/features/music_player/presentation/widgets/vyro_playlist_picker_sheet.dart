import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../data/models/vyro_audio_track.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';

/// Shared bottom sheet for adding a track to an existing local playlist
/// or creating a new custom playlist inline in one tap.
/// Name for a playlist created on TV, where nobody types with a remote:
/// "Playlist 1", "Playlist 2"... first number not already taken.
String vyroAutoPlaylistName(Iterable<String> existingNames) {
  final taken = existingNames.map((n) => n.trim().toLowerCase()).toSet();
  var n = taken.length + 1;
  while (taken.contains('playlist $n')) {
    n++;
  }
  return 'Playlist $n';
}

class VyroPlaylistPickerSheet extends StatelessWidget {
  final VyroAudioTrack track;

  const VyroPlaylistPickerSheet({super.key, required this.track});

  static Future<void> show(BuildContext context, VyroAudioTrack track) {
    final cubit = context.read<MusicPlayerCubit>();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider<MusicPlayerCubit>.value(
        value: cubit,
        child: VyroPlaylistPickerSheet(track: track),
      ),
    );
  }

  Future<void> _promptNewPlaylist(
    BuildContext context,
    VyroThemeTokens tokens,
  ) async {
    final controller = TextEditingController();
    final createdName = VyroDevice.isTv
        ? vyroAutoPlaylistName(
            context.read<MusicPlayerCubit>().state.localPlaylists.map(
              (p) => p.name,
            ),
          )
        : await showDialog<String>(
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
                style: VyroTypography.bodyMedium.copyWith(
                  color: tokens.textPrimary,
                ),
                decoration: const InputDecoration(
                  hintText: 'Ej. Favoritas gym, Roadtrip...',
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
                  child: const Text('Crear y añadir'),
                ),
              ],
            ),
          );
    controller.dispose();
    if (createdName == null || !context.mounted) return;

    final cubit = context.read<MusicPlayerCubit>();
    final playlist = await cubit.createLocalPlaylist(
      createdName,
      initialTracks: [track],
    );
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Añadida a "${playlist.name}"'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewPadding.bottom + 14,
      ),
      child: BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
        builder: (context, state) {
          final playlists = state.localPlaylists;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 16, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            VyroDevice.isTv
                                ? 'Añadir a playlist'
                                : 'Guardar en playlist',
                            style: VyroTypography.headingLarge.copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VyroTypography.bodyMedium.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      autofocus: VyroDevice.isTv && playlists.isEmpty,
                      onPressed: () => _promptNewPlaylist(context, tokens),
                      style: TextButton.styleFrom(
                        foregroundColor: tokens.primary,
                        minimumSize: const Size(44, 44),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 20),
                      label: Text(
                        'Nueva',
                        style: VyroTypography.label.copyWith(
                          color: tokens.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (playlists.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: tokens.elevated,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          Icons.playlist_add_rounded,
                          size: 32,
                          color: tokens.primary,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Aún no tienes playlists',
                          style: VyroTypography.headingSmall.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Crea una con "Nueva" y añade "${track.title}".',
                          textAlign: TextAlign.center,
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: playlists.length,
                    itemBuilder: (_, index) {
                      final pl = playlists[index];
                      final alreadyIn = pl.tracks.any(
                        (t) => t.path == track.path,
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Material(
                          color: alreadyIn
                              ? tokens.primary.withValues(alpha: 0.12)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            autofocus: VyroDevice.isTv && index == 0,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 2,
                            ),
                            leading: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: tokens.elevated,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                alreadyIn
                                    ? Icons.playlist_add_check_rounded
                                    : Icons.queue_music_rounded,
                                color: alreadyIn
                                    ? tokens.primary
                                    : tokens.textSecondary,
                              ),
                            ),
                            title: Text(
                              pl.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: VyroTypography.headingSmall.copyWith(
                                fontSize: 16,
                                color: tokens.textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              '${pl.tracks.length} canciones',
                              style: VyroTypography.bodySmall.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                            trailing: alreadyIn
                                ? Text(
                                    'Añadida',
                                    style: VyroTypography.label.copyWith(
                                      color: tokens.primary,
                                    ),
                                  )
                                : Icon(
                                    Icons.add_rounded,
                                    color: tokens.primary,
                                  ),
                            onTap: () async {
                              final cubit = context.read<MusicPlayerCubit>();
                              await cubit.addTrackToLocalPlaylist(pl.id, track);
                              if (!context.mounted) return;
                              Navigator.of(context).pop();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    alreadyIn
                                        ? 'Ya estaba en "${pl.name}"'
                                        : 'Añadida a "${pl.name}"',
                                  ),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
