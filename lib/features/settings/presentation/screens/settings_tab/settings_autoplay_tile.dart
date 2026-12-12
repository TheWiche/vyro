import 'package:flutter/material.dart';
import '../../../../../core/services/settings_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../music_player/presentation/bloc/music_player_cubit.dart';
import 'settings_common_widgets.dart';
import 'settings_search_index.dart';

/// "Reproducción automática" switch row for the music settings section.
///
/// Reads the persisted value and stays in sync with the Now Playing quick
/// toggle through [SettingsService.changesNotifier]. Applies live through the
/// player cubit when one exists, otherwise just persists.
class SettingsAutoplayTile extends StatelessWidget
    implements SettingsSearchable {
  const SettingsAutoplayTile({super.key, this.cubit});

  final MusicPlayerCubit? cubit;

  static const String titleText = 'Reproducción automática';
  static const String subtitleText =
      'Cuando se acaba la cola, VYRO sigue con música parecida';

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
        icon: Icons.all_inclusive_rounded,
        iconColor: tokens.primary,
        title: titleText,
        subtitle: subtitleText,
        value: SettingsService.instance.getAutoplayEnabled(),
        onChanged: (v) {
          final c = cubit;
          if (c != null && !c.isClosed) {
            c.setAutoplayEnabled(v);
          } else {
            SettingsService.instance.setAutoplayEnabled(v);
          }
        },
      ),
    );
  }
}
