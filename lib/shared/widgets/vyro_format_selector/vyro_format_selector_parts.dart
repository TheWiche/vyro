import 'package:flutter/material.dart';
import '../../../core/theme/vyro_colors.dart';
import '../../../core/theme/vyro_dimensions.dart';
import '../../../core/theme/vyro_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../features/downloader/data/models/download_task.dart';
import '../../../features/downloader/presentation/widgets/vyro_tv_focus_ring.dart';

const kVyroFormatTileRadius = BorderRadius.all(Radius.circular(16));
const kVyroFormatChipRadius = BorderRadius.all(Radius.circular(12));

/// Tonal selectable surface: elevated when idle, mint when selected. No border.
class VyroFormatTonalSelectable extends StatelessWidget {
  final bool selected;
  final BorderRadius radius;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final Widget child;

  const VyroFormatTonalSelectable({
    super.key,
    required this.selected,
    required this.radius,
    required this.tokens,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: VyroTvFocusRing(
        radius: radius.topLeft.x,
        child: Material(
          color: selected ? tokens.primary : tokens.elevated,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: vyroTvMinTarget(0)),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class VyroFormatTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isSelected;
  final bool compact;
  final VoidCallback onTap;

  const VyroFormatTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isSelected,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final fg = isSelected ? tokens.onPrimary : tokens.textPrimary;
    final fgSoft = isSelected
        ? tokens.onPrimary.withValues(alpha: 0.72)
        : tokens.textSecondary;

    return VyroFormatTonalSelectable(
      selected: isSelected,
      radius: kVyroFormatTileRadius,
      tokens: tokens,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: VyroDimensions.space3,
          vertical: compact ? VyroDimensions.space3 : 14,
        ),
        child: Row(
          children: [
            Icon(icon, color: fg, size: 22),
            const SizedBox(width: VyroDimensions.space3),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.label.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.metricSmall.copyWith(
                      color: fgSoft,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VyroFormatPillChip extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const VyroFormatPillChip({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tokens.onPrimary : tokens.textPrimary;
    final fgSoft = selected
        ? tokens.onPrimary.withValues(alpha: 0.72)
        : tokens.textSecondary;
    return VyroFormatTonalSelectable(
      selected: selected,
      radius: kVyroFormatChipRadius,
      tokens: tokens,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.metricSmall.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.bodySmall.copyWith(
                  fontSize: 10,
                  color: fgSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class VyroDetailedStreamRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final String badge;
  final int sizeBytes;
  final bool selected;
  final VyroThemeTokens tokens;
  final bool compact;
  final VoidCallback onTap;

  const VyroDetailedStreamRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.sizeBytes,
    required this.selected,
    required this.tokens,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tokens.onPrimary : tokens.textPrimary;
    final fgSoft = selected
        ? tokens.onPrimary.withValues(alpha: 0.72)
        : tokens.textSecondary;
    return VyroFormatTonalSelectable(
      selected: selected,
      radius: kVyroFormatChipRadius,
      tokens: tokens,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: VyroDimensions.space3,
          vertical: compact ? 8 : 10,
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: selected ? tokens.onPrimary : tokens.disabled,
            ),
            const SizedBox(width: VyroDimensions.space3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.label.copyWith(
                            fontSize: compact ? 12.5 : 13,
                            color: fg,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? tokens.onPrimary.withValues(alpha: 0.14)
                              : tokens.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badge,
                          style: VyroTypography.metricSmall.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: selected ? tokens.onPrimary : tokens.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.bodySmall.copyWith(
                      fontSize: 11,
                      color: fgSoft,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: VyroDimensions.space2),
            Text(
              sizeBytes > 0 ? Formatters.formatBytes(sizeBytes) : '...',
              style: VyroTypography.metricSmall.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? tokens.onPrimary : tokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VyroQualityChip extends StatelessWidget {
  final VideoQuality quality;
  final bool selected;
  final bool hasHighFps;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const VyroQualityChip({
    super.key,
    required this.quality,
    required this.selected,
    required this.hasHighFps,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tokens.onPrimary : tokens.textPrimary;
    return VyroFormatTonalSelectable(
      selected: selected,
      radius: kVyroFormatChipRadius,
      tokens: tokens,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: VyroDimensions.space3,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                quality.shortLabel,
                style: VyroTypography.metricSmall.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              if (hasHighFps) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? tokens.onPrimary.withValues(alpha: 0.14)
                        : tokens.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '60',
                    style: VyroTypography.metricSmall.copyWith(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: selected ? tokens.onPrimary : tokens.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class VyroCompactOptionChip extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const VyroCompactOptionChip({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tokens.onPrimary : tokens.textPrimary;
    final fgSoft = selected
        ? tokens.onPrimary.withValues(alpha: 0.72)
        : tokens.textSecondary;
    return VyroFormatTonalSelectable(
      selected: selected,
      radius: kVyroFormatChipRadius,
      tokens: tokens,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: VyroTypography.label.copyWith(fontSize: 11.5, color: fg),
            ),
            const SizedBox(height: 1),
            Text(
              subtitle,
              style: VyroTypography.metricSmall.copyWith(
                fontSize: 10,
                color: fgSoft,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
