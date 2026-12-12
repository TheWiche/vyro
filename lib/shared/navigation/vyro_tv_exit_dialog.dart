import 'package:flutter/material.dart';

import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_typography.dart';
import '../widgets/vyro_button.dart';

/// "Exit VYRO?" confirmation shown on TV when Back is pressed on the first
/// destination. Resolves to true only when the user picks "Salir". Back (or
/// Escape) inside the dialog means "Quedarme". Default focus is on "Quedarme"
/// and both buttons are 56 dp D-pad targets.
Future<bool> showVyroExitDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => const VyroExitDialog(),
  );
  return result == true;
}

class VyroExitDialog extends StatelessWidget {
  const VyroExitDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Dialog(
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '¿Salir de VYRO?',
                style: VyroTypography.headingMedium.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'La música dejará de sonar si sales de la aplicación.',
                style: VyroTypography.bodyMedium.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: VyroButton(
                      label: 'Salir',
                      variant: VyroButtonVariant.secondary,
                      height: 56,
                      onPressed: () => Navigator.of(context).pop(true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: VyroButton(
                      label: 'Quedarme',
                      height: 56,
                      autofocus: true,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
