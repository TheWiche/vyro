import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import '../../../../../core/constants/app_constants.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/services/app_update_service.dart';
import '../../../../../core/services/settings_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../shared/widgets/vyro_logo.dart';
import '../../../../music_player/presentation/bloc/music_player_cubit.dart';
import '../../../../onboarding/presentation/onboarding_screen.dart';
import 'settings_autoplay_tile.dart';
import 'settings_common_widgets.dart';
import 'settings_search_index.dart';
import 'settings_skip_silence_tile.dart';

/// Música Offline y Caché: streaming quality, cache limit and clearing.
class SettingsCacheSection extends SettingsSectionWidget {
  /// Master "Usar caché" switch (off by default on TV).
  final bool cacheEnabled;
  final ValueChanged<bool> onCacheEnabledChanged;
  final StreamingAudioQuality streamingQuality;
  final int crossfadeSeconds;
  final VoidCallback onPickCrossfade;
  final int musicCacheLimitMb;
  final MusicPlayerCubit? Function() readPlayerCubit;
  final VoidCallback onPickStreamingQuality;
  final VoidCallback onPickCacheLimit;
  final VoidCallback onClearCache;

  const SettingsCacheSection({
    super.key,
    required this.cacheEnabled,
    required this.onCacheEnabledChanged,
    required this.streamingQuality,
    required this.crossfadeSeconds,
    required this.onPickCrossfade,
    required this.musicCacheLimitMb,
    required this.readPlayerCubit,
    required this.onPickStreamingQuality,
    required this.onPickCacheLimit,
    required this.onClearCache,
  });

  Widget _tile(
    VyroThemeTokens tokens, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
    bool chevron = true,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: VyroDimensions.space4,
        vertical: 4,
      ),
      leading: SettingsIconBadge(icon: icon, color: color),
      title: Text(
        title,
        style: VyroTypography.label.copyWith(color: tokens.textPrimary),
      ),
      subtitle: Text(
        subtitle,
        style: VyroTypography.bodySmall.copyWith(color: tokens.textSecondary),
      ),
      trailing: chevron
          ? Icon(
              Icons.chevron_right_rounded,
              size: VyroDimensions.smallIconSize,
              color: tokens.textSecondary,
            )
          : null,
      onTap: onTap,
    );
  }

  @override
  SettingsSectionData describe(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final playerCubit = readPlayerCubit();
    final cacheBytes = playerCubit?.state.cacheSizeBytes ?? 0;
    final cacheCount = playerCubit?.state.cachedTrackCount ?? 0;
    final limitLabel = musicCacheLimitMb >= 1024
        ? '${musicCacheLimitMb ~/ 1024} GB'
        : '$musicCacheLimitMb MB';

    const qualityTitle = 'Calidad por internet';
    final qualitySubtitle = streamingQuality.label;
    const transitionTitle = 'Transición entre canciones';
    final transitionSubtitle = crossfadeSeconds <= 0
        ? 'Sin fundido (continua sin pausas)'
        : defaultTargetPlatform == TargetPlatform.android
        ? 'Las canciones se cruzan hasta $crossfadeSeconds s'
        : 'Fundido de $crossfadeSeconds s';
    const limitTitle = 'Espacio para canciones guardadas';
    final limitSubtitle = playerCubit != null
        ? '$cacheCount canciones · ${Formatters.formatBytes(cacheBytes)} de $limitLabel'
        : 'Máximo $limitLabel';
    const clearTitle = 'Borrar canciones guardadas';
    final clearSubtitle = VyroDevice.isTv
        ? 'Libera espacio sin tocar la música de este dispositivo'
        : 'No borra tus canciones descargadas permanentemente';

    return SettingsSectionData(
      id: 'cache',
      label: 'Música guardada',
      entries: [
        SettingsEntry.row(
          id: 'cache.enabled',
          keywords:
              'cache usar activar desactivar almacenamiento espacio '
              'canciones offline sin conexion internet guardar escuchar tv ahorrar',
          row: SettingsSwitchTile(
            icon: Icons.memory_rounded,
            iconColor: tokens.primary,
            title: 'Canciones guardadas al escuchar',
            subtitle: VyroDevice.isTv
                ? 'Desactivada por defecto en TV para ahorrar almacenamiento. '
                      'Actívala para tener canciones disponibles sin '
                      'conexión.'
                : 'Guarda canciones mientras las escuchas para oírlas sin '
                      'conexión. Usa almacenamiento.',
            value: cacheEnabled,
            onChanged: onCacheEnabledChanged,
          ),
        ),
        SettingsEntry(
          id: 'cache.streaming_quality',
          title: qualityTitle,
          subtitle: qualitySubtitle,
          keywords:
              'calidad streaming internet datos bitrate audio reproduccion musica '
              'datos wifi kbps alta baja youtube',
          child: _tile(
            tokens,
            icon: Icons.wifi_tethering_rounded,
            color: tokens.primary,
            title: qualityTitle,
            subtitle: qualitySubtitle,
            onTap: onPickStreamingQuality,
          ),
        ),
        SettingsEntry(
          id: 'music.transition',
          title: transitionTitle,
          subtitle: transitionSubtitle,
          keywords:
              'transicion fundido crossfade gapless sin pausas cortes '
              'entre canciones siguiente mezcla fade musica reproduccion',
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: VyroDimensions.space4,
              vertical: 4,
            ),
            minTileHeight: 56,
            leading: SettingsIconBadge(
              icon: Icons.graphic_eq_rounded,
              color: tokens.primary,
            ),
            title: Text(
              transitionTitle,
              style: VyroTypography.label.copyWith(color: tokens.textPrimary),
            ),
            subtitle: Text(
              transitionSubtitle,
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              size: VyroDimensions.smallIconSize,
              color: tokens.textSecondary,
            ),
            onTap: onPickCrossfade,
          ),
        ),
        SettingsEntry.row(
          id: 'music.skip_silence',
          keywords:
              'silencio fundido transicion gapless omitir saltar silencios '
              'entre canciones inicio final pausa musica',
          row: SettingsSkipSilenceTile(cubit: playerCubit),
        ),
        if (defaultTargetPlatform == TargetPlatform.android)
          SettingsEntry.row(
            id: 'music.normalize_volume',
            keywords:
                'volumen nivelar normalizar loudness igualar fuerte bajo '
                'entre canciones transicion musica',
            row: SettingsNormalizeVolumeTile(cubit: playerCubit),
          ),
        SettingsEntry.row(
          id: 'music.autoplay',
          keywords:
              'reproduccion automatica autoplay continuar seguir cola fin '
              'siguiente musica parecida similar radio infinita',
          row: SettingsAutoplayTile(cubit: playerCubit),
        ),
        if (cacheEnabled)
          SettingsEntry(
            id: 'cache.limit',
            title: limitTitle,
            subtitle: limitSubtitle,
            keywords:
                'cache memoria espacio almacenamiento limite maximo mb gb '
                'offline canciones tamano',
            child: _tile(
              tokens,
              icon: Icons.offline_pin_outlined,
              color: tokens.primary,
              title: limitTitle,
              subtitle: limitSubtitle,
              onTap: onPickCacheLimit,
            ),
          ),
        SettingsEntry(
          id: 'cache.clear',
          title: clearTitle,
          subtitle: clearSubtitle,
          keywords:
              'limpiar borrar vaciar eliminar liberar espacio cache offline '
              'canciones temporal',
          child: _tile(
            tokens,
            icon: Icons.delete_sweep_outlined,
            color: tokens.error,
            title: clearTitle,
            subtitle: clearSubtitle,
            chevron: false,
            onTap: onClearCache,
          ),
        ),
      ],
    );
  }
}

/// Acerca de y actualizaciones: version, auto-check and manual update check.
class SettingsAboutSection extends SettingsSectionWidget {
  final String appVersion;
  final String deviceAbi;
  final bool autoCheckUpdates;
  final bool isCheckingUpdates;
  final VyroUpdateCheckResult? updateResult;
  final Widget updateStatusBadge;
  final String updateActionSubtitle;
  final VoidCallback onCheckUpdates;
  final VoidCallback onOpenUpdateDialog;

  const SettingsAboutSection({
    super.key,
    required this.appVersion,
    required this.deviceAbi,
    required this.autoCheckUpdates,
    required this.isCheckingUpdates,
    required this.updateResult,
    required this.updateStatusBadge,
    required this.updateActionSubtitle,
    required this.onCheckUpdates,
    required this.onOpenUpdateDialog,
  });

  @override
  SettingsSectionData describe(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final hasNewer = updateResult?.isNewerReleasePresent == true;
    final versionSubtitle = 'v$appVersion · $deviceAbi';
    final updateTitle = hasNewer
        ? 'Actualización v${updateResult!.release!.version}'
        : 'Buscar actualizaciones';
    return SettingsSectionData(
      id: 'about',
      label: 'Acerca de y actualizaciones',
      entries: [
        SettingsEntry(
          id: 'about.version',
          title: AppConstants.appFullName,
          subtitle: versionSubtitle,
          keywords:
              'version acerca de about build compilacion abi '
              'arquitectura arm64 numero app',
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: VyroDimensions.space4,
              vertical: 6,
            ),
            leading: const VyroLogo(size: 32),
            title: Text(
              AppConstants.appFullName,
              style: VyroTypography.label.copyWith(
                fontSize: 15,
                color: tokens.textPrimary,
              ),
            ),
            subtitle: Text(
              versionSubtitle,
              style: VyroTypography.metricSmall.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            trailing: updateStatusBadge,
          ),
        ),
        SettingsEntry.row(
          id: 'about.auto_check',
          keywords:
              'actualizar actualizacion actualizaciones update buscar '
              'iniciar automatico avisar github release version nueva',
          row: SettingsSwitchTile(
            icon: Icons.autorenew_rounded,
            iconColor: tokens.primary,
            title: 'Buscar al iniciar',
            subtitle: 'Avisar cuando salga una nueva release en GitHub',
            value: autoCheckUpdates,
            onChanged: (val) async {
              await SettingsService.instance.setAutoCheckUpdates(val);
            },
          ),
        ),
        SettingsEntry(
          id: 'about.check_updates',
          title: updateTitle,
          subtitle: updateActionSubtitle,
          keywords:
              'actualizar actualizacion update buscar comprobar '
              'descargar instalar nueva version github release novedades '
              'cambios changelog',
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: VyroDimensions.space4,
              vertical: 4,
            ),
            leading: SettingsIconBadge(
              icon: hasNewer
                  ? Icons.system_update_rounded
                  : Icons.cloud_sync_outlined,
              color: hasNewer ? tokens.primary : tokens.audio,
            ),
            title: Text(
              updateTitle,
              style: VyroTypography.label.copyWith(
                fontSize: 15,
                color: tokens.textPrimary,
              ),
            ),
            subtitle: Text(
              updateActionSubtitle,
              style: VyroTypography.bodySmall.copyWith(
                color: hasNewer ? tokens.primary : tokens.textSecondary,
              ),
            ),
            trailing: isCheckingUpdates
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tokens.primary,
                    ),
                  )
                : (hasNewer
                      ? IconButton(
                          tooltip: 'Volver a comprobar en GitHub',
                          onPressed: onCheckUpdates,
                          icon: Icon(
                            Icons.refresh_rounded,
                            size: VyroDimensions.smallIconSize,
                            color: tokens.textSecondary,
                          ),
                        )
                      : Icon(
                          Icons.chevron_right_rounded,
                          size: VyroDimensions.smallIconSize,
                          color: tokens.textSecondary,
                        )),
            onTap: hasNewer ? onOpenUpdateDialog : onCheckUpdates,
          ),
        ),
        SettingsEntry(
          id: 'about.welcome',
          title: 'Ver bienvenida de nuevo',
          subtitle: 'Repite la introducción a VYRO',
          keywords: 'bienvenida introduccion tutorial onboarding primera vez',
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: VyroDimensions.space4,
              vertical: 4,
            ),
            minTileHeight: 56,
            leading: SettingsIconBadge(
              icon: Icons.waving_hand_outlined,
              color: tokens.primary,
            ),
            title: Text(
              'Ver bienvenida de nuevo',
              style: VyroTypography.label.copyWith(
                fontSize: 15,
                color: tokens.textPrimary,
              ),
            ),
            subtitle: Text(
              'Repite la introducción a VYRO',
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              size: VyroDimensions.smallIconSize,
              color: tokens.textSecondary,
            ),
            onTap: () => VyroOnboardingScreen.replay(context),
          ),
        ),
      ],
    );
  }
}
