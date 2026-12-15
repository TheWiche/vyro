import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/platform/vyro_device.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_dimensions.dart';
import '../../core/theme/vyro_typography.dart';
import '../../features/music_player/presentation/bloc/music_player_cubit.dart';
import '../../features/music_player/presentation/bloc/music_player_state.dart';
import 'vyro_focusable.dart';

/// Visible label of the autoplay feature ("Reproducción automática").
const String kAutoplayLabel = 'Reproducción automática';

/// Short visible label for tight headers (the full label stays the semantics
/// label, so screen readers always hear "Reproducción automática").
const String kAutoplayShortLabel = 'Auto';

/// Small labeled switch that turns autoplay on/off from the Now Playing queue
/// area. Bound to the [MusicPlayerCubit] found in the widget tree; use
/// [VyroAutoplaySwitch] for a cubit-free version.
///
/// D-pad focusable (VyroFocusable), >= 48 dp, one Semantics node
/// announcing the label and toggled state.
class VyroAutoplayToggle extends StatelessWidget {
  const VyroAutoplayToggle({
    super.key,
    this.autofocus = false,
    this.compact = false,
  });

  final bool autofocus;

  /// Shows the short "Auto" label (phone queue header, TV tools).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicPlayerCubit>();
    return BlocSelector<MusicPlayerCubit, MusicPlayerState, bool>(
      selector: (s) => s.autoplayEnabled,
      builder: (context, enabled) => VyroAutoplaySwitch(
        value: enabled,
        autofocus: autofocus,
        compact: compact,
        onChanged: cubit.setAutoplayEnabled,
      ),
    );
  }
}

/// Presentational autoplay switch (label + switch graphic).
class VyroAutoplaySwitch extends StatelessWidget {
  const VyroAutoplaySwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.autofocus = false,
    this.compact = false,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final bool autofocus;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final tv = VyroDevice.isTv;
    void toggle() => onChanged(!value);

    final body = Container(
      constraints: BoxConstraints(minHeight: 48),
      padding: EdgeInsets.only(left: compact ? 14 : 16, right: 8),
      decoration: BoxDecoration(
        color: tokens.elevated,
        borderRadius: VyroDimensions.radiusLarge,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              compact ? kAutoplayShortLabel : kAutoplayLabel,
              maxLines: compact ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: VyroTypography.label.copyWith(
                fontSize: tv ? 15 : 14,
                color: value ? tokens.textPrimary : tokens.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          // The row is the single interactive node; the graphic is passive.
          ExcludeFocus(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Switch(value: value, onChanged: (_) {}),
              ),
            ),
          ),
        ],
      ),
    );

    return Semantics(
      container: true,
      excludeSemantics: true,
      toggled: value,
      label: kAutoplayLabel,
      onTap: toggle,
      child: VyroFocusable(
        autofocus: autofocus,
        onTap: toggle,
        borderRadius: 18,
        focusScale: 1.0,
        child: body,
      ),
    );
  }
}
