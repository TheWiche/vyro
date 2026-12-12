import 'package:flutter/material.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../widgets/vyro_tv_focus_ring.dart';

/// Pill-shaped URL field with paste / clear action.
class HomeLinkField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final VyroThemeTokens tokens;
  final VoidCallback onSubmit;
  final VoidCallback onChanged;
  final VoidCallback onClear;
  final VoidCallback onPaste;

  const HomeLinkField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.tokens,
    required this.onSubmit,
    required this.onChanged,
    required this.onClear,
    required this.onPaste,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56,
      padding: const EdgeInsets.only(left: 18, right: 4),
      decoration: BoxDecoration(
        color: tokens.elevated,
        borderRadius: VyroDimensions.radiusFull,
        border: VyroDevice.isTv && focusNode.hasFocus
            ? Border.all(color: tokens.primary, width: 3)
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              style: VyroTypography.bodyMedium.copyWith(
                color: tokens.textPrimary,
              ),
              cursorColor: tokens.primary,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => onSubmit(),
              onChanged: (_) => onChanged(),
              decoration: InputDecoration(
                filled: false,
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: 'Pega un enlace',
                hintStyle: VyroTypography.bodyMedium.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            VyroTvFocusRing(
              radius: 28,
              child: IconButton(
                onPressed: onClear,
                tooltip: 'Borrar',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: tokens.textSecondary,
                ),
              ),
            )
          else
            VyroTvFocusRing(
              radius: 28,
              child: IconButton(
                autofocus: VyroDevice.isTv,
                onPressed: onPaste,
                tooltip: 'Pegar',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(
                  Icons.content_paste_rounded,
                  size: 20,
                  color: tokens.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
