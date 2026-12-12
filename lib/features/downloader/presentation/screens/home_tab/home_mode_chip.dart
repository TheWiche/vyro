import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../widgets/vyro_tv_focus_ring.dart';

class HomeModeChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const HomeModeChip({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tokens.onPrimary : tokens.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: VyroTvFocusRing(
        radius: 28,
        child: Material(
          color: selected ? tokens.primary : tokens.elevated,
          borderRadius: VyroDimensions.radiusFull,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: vyroTvMinTarget(44),
                minWidth: 88,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 18, color: fg),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: VyroTypography.label.copyWith(
                        color: fg,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
