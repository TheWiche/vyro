import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';

/// Vertical padding above/below the search field inside its pinned header.
const double kSettingsSearchVPad = 8;

/// Height of the text field itself: never below the 48 dp touch target, and it
/// grows with the user's text scale so 160% text is not clipped.
double settingsSearchFieldHeight(BuildContext context) {
  final textHeight = MediaQuery.textScalerOf(context).scale(15) * 1.35;
  return math.max(48, textHeight + 20);
}

/// Pinned (sticky) header that hosts the settings search field.
class SettingsSearchHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double extent;
  final Color background;
  final Widget child;

  SettingsSearchHeaderDelegate({
    required this.extent,
    required this.background,
    required this.child,
  });

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(color: background, child: child);

  @override
  bool shouldRebuild(covariant SettingsSearchHeaderDelegate oldDelegate) =>
      true;
}

/// "Buscar en ajustes" field: 48 dp+ tall, labeled, with a clear button.
class SettingsSearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const SettingsSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
  });

  static const String label = 'Buscar en ajustes';

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final height = settingsSearchFieldHeight(context);
    final radius = BorderRadius.circular(height / 2);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: color, width: width),
        );

    return SizedBox(
      height: height,
      child: Semantics(
        textField: true,
        label: label,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => TextField(
            controller: controller,
            focusNode: focusNode,
            onChanged: onChanged,
            expands: true,
            maxLines: null,
            minLines: null,
            textAlignVertical: TextAlignVertical.center,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => focusNode.unfocus(),
            style: VyroTypography.bodyMedium.copyWith(
              fontSize: 15,
              color: tokens.textPrimary,
            ),
            cursorColor: tokens.primary,
            decoration: InputDecoration(
              hintText: label,
              hintStyle: VyroTypography.bodyMedium.copyWith(
                fontSize: 15,
                color: tokens.textSecondary,
              ),
              filled: true,
              fillColor: tokens.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: VyroDimensions.space4,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: VyroDimensions.smallIconSize,
                color: tokens.textSecondary,
              ),
              suffixIcon: value.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Borrar búsqueda',
                      onPressed: onClear,
                      icon: Icon(
                        Icons.close_rounded,
                        size: VyroDimensions.smallIconSize,
                        color: tokens.textSecondary,
                      ),
                    ),
              border: border(tokens.border),
              enabledBorder: border(tokens.border),
              focusedBorder: border(tokens.primary, 1.5),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown when no setting matches the query.
class SettingsSearchEmpty extends StatelessWidget {
  final String query;
  final VoidCallback onClear;

  const SettingsSearchEmpty({
    super.key,
    required this.query,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: VyroDimensions.space6),
      child: Column(
        children: [
          Icon(Icons.search_off_rounded, size: 40, color: tokens.textSecondary),
          const SizedBox(height: VyroDimensions.space3),
          Text(
            'No hay ajustes que coincidan con “${query.trim()}”',
            textAlign: TextAlign.center,
            style: VyroTypography.bodyMedium.copyWith(
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(height: VyroDimensions.space3),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: tokens.primary,
            ),
            onPressed: onClear,
            child: const Text('Borrar búsqueda'),
          ),
        ],
      ),
    );
  }
}
