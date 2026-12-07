import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../data/models/vyro_audio_track.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';

/// Shared bottom sheet for adding a track to an existing local playlist
/// or creating a new custom playlist inline in one tap.
class VyroPlaylistPickerSheet extends StatelessWidget {
  final VyroAudioTrack track;

  const VyroPlaylistPickerSheet({
    super.key,
    required this.track,
  });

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
    final createdName = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'Nueva playlist',
          style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: VyroTypography.bodyMedium.copyWith(color: tokens.textPrimary),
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
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewPadding.bottom + 14,
      ),
      child: BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
        builder: (context, state) {
          final playlists = state.localPlaylists;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Guardar en playlist',
                            style: VyroTypography.headingSmall.copyWith(
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VyroTypography.bodySmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _promptNewPlaylist(context, tokens),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Nueva'),
                    ),
                  ],
                ),
              ),
              if (playlists.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: tokens.elevated,
                      borderRadius: VyroDimensions.radiusMedium,
                      border: Border.all(color: tokens.border),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          Icons.playlist_add_rounded,
                          size: 30,
                          color: tokens.primary,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Aún no tienes playlists creadas',
                          style: VyroTypography.label.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Toca "Nueva" para crear una lista y añadir "${track.title}".',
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
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: playlists.length,
                    itemBuilder: (_, index) {
                      final pl = playlists[index];
                      final alreadyIn = pl.tracks.any(
                        (t) => t.path == track.path,
                      );
                      return ListTile(
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: tokens.elevated,
                            borderRadius: VyroDimensions.radiusSmall,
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
                          style: VyroTypography.label.copyWith(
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
                                style: VyroTypography.metricSmall.copyWith(
                                  color: tokens.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              )
                            : Icon(
                                Icons.add_circle_outline_rounded,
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
