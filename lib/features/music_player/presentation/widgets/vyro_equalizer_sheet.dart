import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_focusable.dart';
import '../bloc/music_player_cubit.dart';
import '../bloc/music_player_state.dart';

class VyroEqualizerSheet extends StatelessWidget {
  const VyroEqualizerSheet({super.key});

  String _formatHz(int hz) {
    if (hz >= 1000) {
      final khz = hz / 1000;
      return khz == khz.roundToDouble()
          ? '${khz.toInt()}k'
          : '${khz.toStringAsFixed(1)}k';
    }
    return '$hz';
  }

  String _formatDb(int millibels) {
    final db = millibels / 100.0;
    final prefix = db > 0 ? '+' : '';
    return '$prefix${db.toStringAsFixed(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    const tabular = [FontFeature.tabularFigures()];

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.84,
        minChildSize: 0.55,
        maxChildSize: 0.94,
        builder: (ctx, scrollController) {
          return BlocBuilder<MusicPlayerCubit, MusicPlayerState>(
            builder: (context, state) {
              final cubit = context.read<MusicPlayerCubit>();
              final minMb = state.eqMinLevelMb.toDouble();
              final maxMb = math.max(minMb + 100, state.eqMaxLevelMb.toDouble());
              final bands = state.eqBandLevelsMb;
              final freqs = state.eqCenterFreqsHz;

              return ListView(
                controller: scrollController,
                padding: EdgeInsets.fromLTRB(20, 12, 20, 24 + bottomPadding),
                children: [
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
                  const SizedBox(height: 18),

                  // Title + master toggle + reset
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ecualizador',
                              style: VyroTypography.headingLarge.copyWith(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: tokens.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              state.equalizerEnabled
                                  ? 'Perfil ${state.equalizerPresetName}'
                                  : 'Desactivado',
                              style: VyroTypography.bodyMedium.copyWith(
                                color: state.equalizerEnabled
                                    ? tokens.primary
                                    : tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => cubit.resetEqualizer(),
                        tooltip: 'Restablecer plano',
                        icon: Icon(
                          Icons.restart_alt_rounded,
                          color: tokens.textSecondary,
                          size: 22,
                        ),
                      ),
                      Switch.adaptive(
                        value: state.equalizerEnabled,
                        activeTrackColor: tokens.primary,
                        autofocus: VyroDevice.isTv,
                        onChanged: (v) => cubit.setEqualizerEnabled(v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Presets strip: tonal chips, mint when selected
                  SizedBox(
                    height: VyroDevice.isTv ? 56 : 44,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: kVyroEqualizerPresets.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final preset = kVyroEqualizerPresets[index];
                        final active = state.equalizerEnabled &&
                            state.equalizerPresetName == preset.name;
                        final chip = AnimatedContainer(
                            duration: tokens.reduceAnimations
                                ? Duration.zero
                                : VyroMotion.base,
                            curve: VyroMotion.snap,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: active ? tokens.primary : tokens.elevated,
                              borderRadius:
                                  BorderRadius.circular(active ? 22 : 14),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              preset.name,
                              style: VyroTypography.label.copyWith(
                                fontSize: 13,
                                color: active
                                    ? tokens.onPrimary
                                    : tokens.textSecondary,
                              ),
                            ),
                          );
                        if (VyroDevice.isTv) {
                          return VyroFocusable(
                            onTap: () => cubit.applyEqualizerPreset(preset),
                            borderRadius: 14,
                            focusScale: 1.0,
                            ringWidth: 2,
                            semanticLabel: preset.name,
                            child: chip,
                          );
                        }
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => cubit.applyEqualizerPreset(preset),
                          child: chip,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Bands
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 18, 10, 14),
                    decoration: BoxDecoration(
                      color: tokens.elevated,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Bandas',
                                style: VyroTypography.headingSmall.copyWith(
                                  color: tokens.textPrimary,
                                ),
                              ),
                              Text(
                                'dB',
                                style: VyroTypography.label.copyWith(
                                  fontSize: 12,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 210,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: List.generate(freqs.length, (i) {
                              final levelMb = i < bands.length ? bands[i] : 0;
                              final freqHz = freqs[i];

                              return Expanded(
                                child: Column(
                                  children: [
                                    Text(
                                      _formatDb(levelMb),
                                      style: VyroTypography.label.copyWith(
                                        fontSize: 10,
                                        fontFeatures: tabular,
                                        color:
                                            state.equalizerEnabled && levelMb != 0
                                                ? tokens.primary
                                                : tokens.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Expanded(
                                      child: RotatedBox(
                                        quarterTurns: 3,
                                        child: SliderTheme(
                                          data: SliderTheme.of(context).copyWith(
                                            trackHeight: 4,
                                            thumbShape:
                                                const RoundSliderThumbShape(
                                              enabledThumbRadius: 7,
                                            ),
                                            overlayShape:
                                                const RoundSliderOverlayShape(
                                              overlayRadius: 14,
                                            ),
                                            activeTrackColor:
                                                state.equalizerEnabled
                                                    ? tokens.primary
                                                    : tokens.disabled,
                                            inactiveTrackColor: tokens
                                                .textSecondary
                                                .withValues(alpha: 0.22),
                                            thumbColor: state.equalizerEnabled
                                                ? tokens.primary
                                                : tokens.textSecondary,
                                          ),
                                          child: Slider(
                                            value: levelMb
                                                .toDouble()
                                                .clamp(minMb, maxMb),
                                            min: minMb,
                                            max: maxMb,
                                            onChanged: (v) =>
                                                cubit.setEqualizerBand(
                                              i,
                                              v.round(),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _formatHz(freqHz),
                                      style: VyroTypography.label.copyWith(
                                        fontSize: 11,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Effects
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                    decoration: BoxDecoration(
                      color: tokens.elevated,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Efectos',
                          style: VyroTypography.headingSmall.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _EffectSliderRow(
                          icon: Icons.speaker_outlined,
                          label: 'Refuerzo de graves',
                          valueLabel:
                              '${(state.bassBoostStrength / 10).round()}%',
                          value: state.bassBoostStrength.toDouble(),
                          max: 1000,
                          enabled: state.equalizerEnabled,
                          tokens: tokens,
                          onChanged: (v) => cubit.setBassBoost(v.round()),
                        ),
                        const SizedBox(height: 8),
                        _EffectSliderRow(
                          icon: Icons.surround_sound_outlined,
                          label: 'Audio espacial',
                          valueLabel:
                              '${(state.virtualizerStrength / 10).round()}%',
                          value: state.virtualizerStrength.toDouble(),
                          max: 1000,
                          enabled: state.equalizerEnabled,
                          tokens: tokens,
                          onChanged: (v) => cubit.setVirtualizer(v.round()),
                        ),
                        const SizedBox(height: 8),
                        _EffectSliderRow(
                          icon: Icons.volume_up_outlined,
                          label: 'Ganancia',
                          valueLabel:
                              '+${(state.loudnessGainMb / 100).toStringAsFixed(1)} dB',
                          value: state.loudnessGainMb.toDouble(),
                          max: 1500,
                          enabled: state.equalizerEnabled,
                          tokens: tokens,
                          onChanged: (v) => cubit.setLoudnessGain(v.round()),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _EffectSliderRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String valueLabel;
  final double value;
  final double max;
  final bool enabled;
  final VyroThemeTokens tokens;
  final ValueChanged<double> onChanged;

  const _EffectSliderRow({
    required this.icon,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.max,
    required this.enabled,
    required this.tokens,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final lit = enabled && value > 0;
    return Column(
      children: [
        Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: lit ? tokens.primary : tokens.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: VyroTypography.label.copyWith(
                  fontSize: 14,
                  color: tokens.textPrimary,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: VyroTypography.label.copyWith(
                fontSize: 13,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: lit ? tokens.primary : tokens.textSecondary,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            activeTrackColor: enabled ? tokens.primary : tokens.disabled,
            inactiveTrackColor: tokens.textSecondary.withValues(alpha: 0.22),
            thumbColor: enabled ? tokens.primary : tokens.textSecondary,
          ),
          child: Slider(
            value: value.clamp(0.0, max),
            min: 0,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
