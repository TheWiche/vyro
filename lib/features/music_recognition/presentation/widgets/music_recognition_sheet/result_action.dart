import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';

class ResultAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? caption;
  final bool highlight;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const ResultAction({
    super.key,
    required this.icon,
    required this.label,
    required this.tokens,
    required this.onTap,
    this.caption,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: caption == null ? label : '$label $caption',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: highlight ? tokens.primary : tokens.surface,
                ),
                child: Icon(
                  icon,
                  size: 24,
                  color: highlight ? tokens.onPrimary : tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: highlight ? tokens.primary : tokens.textPrimary,
                ),
              ),
              if (caption != null)
                Text(
                  caption!,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: VyroTypography.bodySmall.copyWith(
                    fontSize: 11,
                    color: tokens.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
