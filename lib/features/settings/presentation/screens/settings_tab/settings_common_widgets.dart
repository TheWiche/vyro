import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_card.dart';
import 'settings_search_index.dart';

/// Gap between two settings sections.
const double kSettingsSectionGap = 28;

/// Standard divider between rows inside a settings card.
class SettingsRowDivider extends StatelessWidget {
  const SettingsRowDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Divider(height: 1, indent: 16, endIndent: 16, color: tokens.divider);
  }
}

/// Section heading + card shell used by every settings section.
///
/// [compact] is the small-header variant used for search results.
class SettingsSection extends StatelessWidget {
  final String label;
  final Widget child;
  final bool compact;

  const SettingsSection({
    super.key,
    required this.label,
    required this.child,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsSectionHeader(label: label, compact: compact),
        const SizedBox(height: VyroDimensions.space2),
        VyroCard(
          backgroundColor: tokens.surface,
          borderColor: Colors.transparent,
          borderRadius: const BorderRadius.all(Radius.circular(22)),
          child: child,
        ),
      ],
    );
  }
}

class SettingsSectionHeader extends StatelessWidget {
  final String label;
  final bool compact;
  const SettingsSectionHeader({
    super.key,
    required this.label,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    if (compact) {
      return Semantics(
        header: true,
        child: Text(
          label,
          style: VyroTypography.label.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
            color: tokens.textSecondary,
          ),
        ),
      );
    }
    return Text(
      label,
      style: VyroTypography.headingMedium.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        color: tokens.textPrimary,
      ),
    );
  }
}

/// Renders a [SettingsSectionData] as the standard card: entries separated by
/// [SettingsRowDivider]. Used by both the normal list and the search results.
class SettingsSectionView extends StatelessWidget {
  final SettingsSectionData data;
  final bool compact;

  const SettingsSectionView({
    super.key,
    required this.data,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      label: data.label,
      compact: compact,
      child: Column(
        children: [
          for (var i = 0; i < data.entries.length; i++) ...[
            if (i > 0) const SettingsRowDivider(),
            KeyedSubtree(
              key: ValueKey(data.entries[i].id),
              child: data.entries[i].child,
            ),
          ],
        ],
      ),
    );
  }
}

/// Base class of every settings section. A section DECLARES its rows once
/// ([describe]); the normal list renders them via [SettingsSectionView] and the
/// search filters the very same [SettingsEntry]s, so they cannot drift.
abstract class SettingsSectionWidget extends StatelessWidget {
  const SettingsSectionWidget({super.key});

  /// Only offered on Android phones (never TV/desktop).
  bool get androidOnly => false;

  /// Not offered on Android TV (music-player only form factor).
  bool get hiddenOnTv => false;

  SettingsSectionData describe(BuildContext context);

  @override
  Widget build(BuildContext context) =>
      SettingsSectionView(data: describe(context));

  /// Applies the platform gating to an ordered list of sections.
  static List<SettingsSectionWidget> gate(
    List<SettingsSectionWidget> all, {
    required bool isTv,
    required bool isAndroid,
  }) => [
    for (final s in all)
      if (!(isTv && s.hiddenOnTv) && !(s.androidOnly && !isAndroid)) s,
  ];
}

/// Fixed 40 dp leading badge shared by every settings row, so the icon and the
/// text start at the same x whatever the row type (switch, dropdown, folder,
/// plain tile).
class SettingsIconBadge extends StatelessWidget {
  static const double size = 40;

  final IconData icon;
  final Color color;

  const SettingsIconBadge({super.key, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: VyroDimensions.smallIconSize),
    );
  }
}

/// Switch row with the standard VYRO settings styling.
class SettingsSwitchTile extends StatelessWidget implements SettingsSearchable {
  final IconData icon;
  final Color iconColor;
  @override
  final String title;
  @override
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const SettingsSwitchTile({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    // One semantic node for the whole row: label + toggled state + tap. The
    // inner switch graphic is excluded so it is not a second, unlabeled target.
    return Semantics(
      container: true,
      excludeSemantics: true,
      enabled: true,
      toggled: value,
      label: '$title. $subtitle',
      onTap: () => onChanged(!value),
      child: SwitchListTile.adaptive(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: VyroDimensions.space4,
          vertical: 4,
        ),
        secondary: SettingsIconBadge(icon: icon, color: iconColor),
        title: Text(
          title,
          style: VyroTypography.label.copyWith(
            fontSize: 15,
            color: tokens.textPrimary,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: VyroTypography.bodySmall.copyWith(color: tokens.textSecondary),
        ),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

class SettingsDropdownRow<T> extends StatelessWidget
    implements SettingsSearchable {
  final IconData icon;
  final Color iconColor;
  @override
  final String title;
  @override
  final String subtitle;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  const SettingsDropdownRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    // With large system text the label column and the dropdown no longer fit
    // side by side: put the dropdown on its own line under the label.
    final stacked = MediaQuery.textScalerOf(context).scale(14) > 16.5;

    final labels = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: VyroTypography.label.copyWith(
            fontSize: 15,
            color: tokens.textPrimary,
          ),
        ),
        Text(
          subtitle,
          style: VyroTypography.bodySmall.copyWith(color: tokens.textSecondary),
        ),
      ],
    );

    Widget dropdown({required bool expanded}) => DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: value,
        isExpanded: expanded,
        dropdownColor: tokens.surface,
        icon: Icon(
          Icons.keyboard_arrow_down_rounded,
          color: tokens.primary,
          size: VyroDimensions.smallIconSize,
        ),
        style: VyroTypography.label.copyWith(
          fontSize: 13,
          color: tokens.primary,
        ),
        items: items,
        onChanged: onChanged,
      ),
    );

    // Same geometry as a two-line ListTile (16 dp sides, 40 dp badge, 16 dp
    // gap, 72 dp minimum height) so it lines up with the switch rows.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: VyroDimensions.space4,
          vertical: 8,
        ),
        child: stacked
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SettingsIconBadge(icon: icon, color: iconColor),
                      const SizedBox(width: VyroDimensions.space4),
                      Expanded(child: labels),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(
                      left: SettingsIconBadge.size + VyroDimensions.space4,
                    ),
                    child: dropdown(expanded: true),
                  ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SettingsIconBadge(icon: icon, color: iconColor),
                  const SizedBox(width: VyroDimensions.space4),
                  Expanded(child: labels),
                  const SizedBox(width: VyroDimensions.space2),
                  Align(
                    alignment: Alignment.centerRight,
                    child: dropdown(expanded: false),
                  ),
                ],
              ),
      ),
    );
  }
}

class SettingsFolderTile extends StatelessWidget implements SettingsSearchable {
  final IconData icon;
  final Color iconColor;
  @override
  final String title;
  final String path;
  final bool hasCustomPath;
  final VoidCallback onPick;
  final VoidCallback? onReset;
  final VoidCallback onOpen;

  const SettingsFolderTile({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.path,
    required this.hasCustomPath,
    required this.onPick,
    required this.onReset,
    required this.onOpen,
  });

  @override
  String get subtitle => path;

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: VyroDimensions.space4,
        vertical: 6,
      ),
      leading: SettingsIconBadge(icon: icon, color: iconColor),
      title: Text(
        title,
        style: VyroTypography.label.copyWith(
          fontSize: 15,
          color: tokens.textPrimary,
        ),
      ),
      subtitle: Text(
        path.isEmpty ? 'Cargando...' : path,
        style: VyroTypography.metricSmall.copyWith(
          fontSize: 11,
          color: tokens.textSecondary,
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onReset != null)
            IconButton(
              icon: Icon(
                Icons.restore_rounded,
                size: 19,
                color: tokens.textSecondary,
              ),
              tooltip: 'Restaurar predeterminada',
              onPressed: onReset,
            ),
          IconButton(
            icon: Icon(
              Icons.launch_rounded,
              size: 18,
              color: tokens.textSecondary,
            ),
            tooltip: 'Abrir carpeta',
            onPressed: onOpen,
          ),
          IconButton(
            icon: Icon(Icons.edit_outlined, size: 19, color: tokens.primary),
            tooltip: 'Cambiar carpeta',
            onPressed: onPick,
          ),
        ],
      ),
      onTap: onPick,
    );
  }
}
