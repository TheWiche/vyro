import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';

class FloatingBubblePill extends StatelessWidget {
  final bool active;
  final bool awaitingOverlay;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const FloatingBubblePill({
    super.key,
    required this.active,
    required this.awaitingOverlay,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final label = active
        ? 'Desactivar burbuja flotante'
        : (awaitingOverlay
              ? 'Permiso concedido, activar burbuja'
              : 'Burbuja flotante para otras apps');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active
                    ? Icons.bubble_chart_rounded
                    : Icons.picture_in_picture_alt_rounded,
                size: 18,
                color: active ? tokens.primary : tokens.textSecondary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.bodySmall.copyWith(
                    fontWeight: FontWeight.w600,
                    color: active ? tokens.primary : tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
