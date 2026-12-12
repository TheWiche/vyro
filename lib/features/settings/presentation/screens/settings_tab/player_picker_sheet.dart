import 'package:flutter/material.dart';
import '../../../../../core/services/native_platform_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../downloader/data/models/download_task.dart';

/// Bottom sheet listing installed media players to open downloads with.
class PlayerPickerSheet extends StatefulWidget {
  final MediaType mediaType;
  final String? selectedPackage;
  final Future<void> Function(String? packageName, String? appName) onSelect;

  const PlayerPickerSheet({
    super.key,
    required this.mediaType,
    required this.selectedPackage,
    required this.onSelect,
  });

  @override
  State<PlayerPickerSheet> createState() => _PlayerPickerSheetState();
}

class _PlayerPickerSheetState extends State<PlayerPickerSheet> {
  late final Future<List<InstalledMediaPlayer>> _playersFuture;

  @override
  void initState() {
    super.initState();
    _playersFuture = NativePlatformService.instance.getInstalledMediaPlayers(
      widget.mediaType,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final isAudio = widget.mediaType == MediaType.audio;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.65,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: tokens.divider,
                    borderRadius: VyroDimensions.radiusFull,
                  ),
                ),
              ),
              Text(
                isAudio ? 'Reproductor de Audio' : 'Reproductor de Video',
                style: VyroTypography.headingSmall.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Elige la app instalada con la que deseas abrir tus descargas.',
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: VyroDimensions.space4),
              Flexible(
                child: FutureBuilder<List<InstalledMediaPlayer>>(
                  future: _playersFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: tokens.primary,
                          ),
                        ),
                      );
                    }

                    final players = snapshot.data ?? const [];

                    return ListView(
                      shrinkWrap: true,
                      children: [
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: tokens.primary.withValues(alpha: 0.14),
                              borderRadius: VyroDimensions.radiusSmall,
                            ),
                            child: Icon(
                              Icons.phone_android_rounded,
                              color: tokens.primary,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            'Predeterminado del sistema',
                            style: VyroTypography.label.copyWith(
                              color: tokens.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            'Usar selector o app por defecto de Android',
                            style: VyroTypography.bodySmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                          trailing: widget.selectedPackage == null
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: tokens.primary,
                                )
                              : null,
                          onTap: () => widget.onSelect(null, null),
                        ),
                        if (players.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'No se detectaron otros reproductores instalados.',
                              style: VyroTypography.bodySmall.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                          ),
                        for (final player in players)
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            leading: ClipRRect(
                              borderRadius: VyroDimensions.radiusSmall,
                              child: player.iconBytes != null
                                  ? Image.memory(
                                      player.iconBytes!,
                                      width: 38,
                                      height: 38,
                                      fit: BoxFit.cover,
                                    )
                                  : Container(
                                      width: 38,
                                      height: 38,
                                      color: tokens.card,
                                      child: Icon(
                                        isAudio
                                            ? Icons.music_note_rounded
                                            : Icons.videocam_rounded,
                                        color: tokens.primary,
                                      ),
                                    ),
                            ),
                            title: Text(
                              player.appName,
                              style: VyroTypography.label.copyWith(
                                color: tokens.textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              player.packageName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: VyroTypography.metricSmall.copyWith(
                                fontSize: 11,
                                color: tokens.textSecondary,
                              ),
                            ),
                            trailing:
                                widget.selectedPackage == player.packageName
                                ? Icon(
                                    Icons.check_circle_rounded,
                                    color: tokens.primary,
                                  )
                                : null,
                            onTap: () => widget.onSelect(
                              player.packageName,
                              player.appName,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
