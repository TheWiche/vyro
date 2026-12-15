import 'dart:io';

import 'package:flutter/material.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/services/settings_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../downloader/data/models/download_task.dart';
import 'settings_common_widgets.dart';
import 'settings_search_index.dart';

/// Apariencia: theme mode and AMOLED black.
class SettingsAppearanceSection extends SettingsSectionWidget {
  final ThemeMode currentThemeMode;
  final bool amoledDark;
  final ValueChanged<ThemeMode?> onThemeModeChanged;

  const SettingsAppearanceSection({
    super.key,
    required this.currentThemeMode,
    required this.amoledDark,
    required this.onThemeModeChanged,
  });

  @override
  SettingsSectionData describe(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return SettingsSectionData(
      id: 'appearance',
      label: 'Apariencia',
      entries: [
        SettingsEntry.row(
          id: 'appearance.theme',
          keywords:
              'tema modo oscuro claro dark light sistema automatico '
              'apariencia aspecto colores noche dia',
          row: SettingsDropdownRow<ThemeMode>(
            icon: tokens.isDark
                ? Icons.dark_mode_rounded
                : Icons.light_mode_rounded,
            iconColor: tokens.primary,
            title: 'Tema de la app',
            subtitle: 'Claro, oscuro o automático del sistema',
            value: currentThemeMode,
            items: const [
              DropdownMenuItem(value: ThemeMode.system, child: Text('Sistema')),
              DropdownMenuItem(value: ThemeMode.dark, child: Text('Oscuro')),
              DropdownMenuItem(value: ThemeMode.light, child: Text('Claro')),
            ],
            onChanged: onThemeModeChanged,
          ),
        ),
        SettingsEntry.row(
          id: 'appearance.amoled',
          keywords:
              'amoled negro black oscuro pantalla oled bateria ahorro '
              'fondo tema',
          row: SettingsSwitchTile(
            icon: Icons.contrast_rounded,
            iconColor: tokens.primary,
            title: 'Negro puro (AMOLED)',
            subtitle: VyroDevice.isTv
                ? 'Fondo #000000 en modo oscuro'
                : 'Fondo #000000 en modo oscuro para ahorrar batería',
            value: amoledDark,
            onChanged: (val) async {
              await SettingsService.instance.setAmoledDark(val);
            },
          ),
        ),
        if (VyroDevice.isTv)
          SettingsEntry.row(
            id: 'appearance.tv_margin',
            keywords:
                'margen margenes bordes pantalla completa overscan tv '
                'televisor recorte',
            row: SettingsDropdownRow<VyroTvMargin>(
              icon: Icons.fit_screen_rounded,
              iconColor: tokens.primary,
              title: 'Márgenes de pantalla',
              subtitle: 'Espacio libre en los bordes de tu TV',
              value: VyroDevice.tvMargin,
              items: [
                for (final m in VyroTvMargin.values)
                  DropdownMenuItem(value: m, child: Text(m.label)),
              ],
              onChanged: (val) async {
                if (val == null) return;
                await SettingsService.instance.setTvMargin(val);
              },
            ),
          ),
        if (Platform.isWindows)
          SettingsEntry.row(
            id: 'appearance.confirm_close',
            keywords:
                'cerrar confirmar ventana salir preguntar pregunta x alt f4 '
                'escritorio pc windows',
            row: SettingsSwitchTile(
              icon: Icons.close_fullscreen_rounded,
              iconColor: tokens.primary,
              title: 'Confirmar al cerrar',
              subtitle: 'Preguntar antes de cerrar la ventana de VYRO',
              value: SettingsService.instance.getConfirmClose(),
              onChanged: (val) async {
                await SettingsService.instance.setConfirmClose(val);
              },
            ),
          ),
      ],
    );
  }
}

/// Reproductor predeterminado: external audio/video apps (phone/desktop only).
class SettingsPlayersSection extends SettingsSectionWidget {
  final String? audioPlayerName;
  final String? videoPlayerName;
  final ValueChanged<MediaType> onPick;

  const SettingsPlayersSection({
    super.key,
    required this.audioPlayerName,
    required this.videoPlayerName,
    required this.onPick,
  });

  Widget _playerTile(
    VyroThemeTokens tokens, {
    required IconData icon,
    required Color color,
    required String title,
    required String? name,
    required MediaType type,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: VyroDimensions.space4,
        vertical: 4,
      ),
      leading: SettingsIconBadge(icon: icon, color: color),
      title: Text(
        title,
        style: VyroTypography.label.copyWith(
          fontSize: 15,
          color: tokens.textPrimary,
        ),
      ),
      subtitle: Text(
        name ?? 'Predeterminado del sistema',
        style: VyroTypography.bodySmall.copyWith(
          color: name != null ? tokens.primary : tokens.textSecondary,
          fontWeight: name != null ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: VyroDimensions.smallIconSize,
        color: tokens.textSecondary,
      ),
      onTap: () => onPick(type),
    );
  }

  @override
  bool get androidOnly => true;

  @override
  bool get hiddenOnTv => true;

  @override
  SettingsSectionData describe(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return SettingsSectionData(
      id: 'players',
      label: 'Reproductor predeterminado',
      entries: [
        SettingsEntry(
          id: 'players.audio',
          title: 'Reproductor de Audio',
          subtitle: audioPlayerName ?? 'Predeterminado del sistema',
          keywords:
              'reproductor audio musica app externa player abrir con '
              'predeterminado',
          child: _playerTile(
            tokens,
            icon: Icons.headphones_rounded,
            color: tokens.audio,
            title: 'Reproductor de Audio',
            name: audioPlayerName,
            type: MediaType.audio,
          ),
        ),
        SettingsEntry(
          id: 'players.video',
          title: 'Reproductor de Video',
          subtitle: videoPlayerName ?? 'Predeterminado del sistema',
          keywords:
              'reproductor video pelicula app externa player abrir con '
              'predeterminado vlc mx',
          child: _playerTile(
            tokens,
            icon: Icons.smart_display_rounded,
            color: tokens.video,
            title: 'Reproductor de Video',
            name: videoPlayerName,
            type: MediaType.video,
          ),
        ),
      ],
    );
  }
}

/// Al compartir enlace: share-intent behavior (phone only).
class SettingsShareSection extends SettingsSectionWidget {
  final ShareBehavior shareBehavior;
  final MediaType defaultMediaType;
  final bool autoCloseShareModal;

  const SettingsShareSection({
    super.key,
    required this.shareBehavior,
    required this.defaultMediaType,
    required this.autoCloseShareModal,
  });

  @override
  bool get androidOnly => true;

  @override
  bool get hiddenOnTv => true;

  @override
  SettingsSectionData describe(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return SettingsSectionData(
      id: 'share',
      label: 'Al compartir enlace',
      entries: [
        SettingsEntry.row(
          id: 'share.action',
          keywords:
              'compartir share modal auto descarga abrir app youtube '
              'enlace link intent comportamiento',
          row: SettingsDropdownRow<ShareBehavior>(
            icon: Icons.bolt_rounded,
            iconColor: tokens.primary,
            title: 'Acción al compartir',
            subtitle: 'Cómo responde VYRO desde YouTube u otra app',
            value: shareBehavior,
            items: const [
              DropdownMenuItem(
                value: ShareBehavior.modal,
                child: Text('Modal rápido'),
              ),
              DropdownMenuItem(
                value: ShareBehavior.autoDownload,
                child: Text('Auto-descarga'),
              ),
              DropdownMenuItem(
                value: ShareBehavior.openApp,
                child: Text('Abrir app'),
              ),
            ],
            onChanged: (val) async {
              if (val == null) return;
              await SettingsService.instance.setShareBehavior(val);
            },
          ),
        ),
        SettingsEntry.row(
          id: 'share.default_media',
          keywords:
              'formato audio video tipo mp3 mp4 preseleccionado '
              'compartir por defecto',
          row: SettingsDropdownRow<MediaType>(
            icon: Icons.audiotrack_rounded,
            iconColor: tokens.audio,
            title: 'Formato predeterminado',
            subtitle: 'Preseleccionado al abrir o compartir',
            value: defaultMediaType,
            items: const [
              DropdownMenuItem(
                value: MediaType.audio,
                child: Text('Solo Audio'),
              ),
              DropdownMenuItem(value: MediaType.video, child: Text('Video')),
            ],
            onChanged: (val) async {
              if (val == null) return;
              await SettingsService.instance.setDefaultMediaType(val);
            },
          ),
        ),
        SettingsEntry.row(
          id: 'share.auto_close',
          keywords:
              'cerrar modal volver youtube automatico descargar '
              'compartir ventana',
          row: SettingsSwitchTile(
            icon: Icons.exit_to_app_rounded,
            iconColor: tokens.audio,
            title: 'Cerrar modal al descargar',
            subtitle: 'Volver automáticamente a YouTube al iniciar',
            value: autoCloseShareModal,
            onChanged: (val) async {
              await SettingsService.instance.setAutoCloseShareModal(val);
            },
          ),
        ),
      ],
    );
  }
}
