import 'package:flutter/material.dart';
import '../../../../../core/services/settings_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../music_player/presentation/bloc/music_player_cubit.dart';
import 'settings_common_widgets.dart';
import 'settings_search_index.dart';

/// "Omitir silencios entre canciones" switch row (music settings section).
///
/// Applies live through the player cubit when one exists, otherwise it just
/// persists (the engine picks the value up at startup).
class SettingsSkipSilenceTile extends StatelessWidget
    implements SettingsSearchable {
  const SettingsSkipSilenceTile({super.key, this.cubit});

  final MusicPlayerCubit? cubit;

  static const String titleText = 'Omitir silencios entre canciones';
  static const String subtitleText =
      'Acorta los silencios largos al inicio o final de las canciones '
      'para que el cambio sea fluido';

  @override
  String get title => titleText;

  @override
  String get subtitle => subtitleText;

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: SettingsService.instance.changesNotifier,
      builder: (context, _, _) => SettingsSwitchTile(
        icon: Icons.volume_off_rounded,
        iconColor: tokens.primary,
        title: titleText,
        subtitle: subtitleText,
        value: SettingsService.instance.getSkipSilenceBetweenTracks(),
        onChanged: (v) {
          final c = cubit;
          if (c != null && !c.isClosed) {
            c.setSkipSilenceBetweenTracks(v);
          } else {
            SettingsService.instance.setSkipSilenceBetweenTracks(v);
          }
        },
      ),
    );
  }
}

/// "Nivelar volumen entre canciones" switch row (Android engine only).
class SettingsNormalizeVolumeTile extends StatelessWidget
    implements SettingsSearchable {
  const SettingsNormalizeVolumeTile({super.key, this.cubit});

  final MusicPlayerCubit? cubit;

  static const String titleText = 'Nivelar volumen entre canciones';
  static const String subtitleText =
      'Baja las canciones que suenan más fuerte que las demás, para que el '
      'cambio no dé un salto';

  @override
  String get title => titleText;

  @override
  String get subtitle => subtitleText;

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: SettingsService.instance.changesNotifier,
      builder: (context, _, _) => SettingsSwitchTile(
        icon: Icons.equalizer_rounded,
        iconColor: tokens.primary,
        title: titleText,
        subtitle: subtitleText,
        value: SettingsService.instance.getNormalizeVolume(),
        onChanged: (v) {
          final c = cubit;
          if (c != null && !c.isClosed) {
            c.setNormalizeVolume(v);
          } else {
            SettingsService.instance.setNormalizeVolume(v);
          }
        },
      ),
    );
  }
}
