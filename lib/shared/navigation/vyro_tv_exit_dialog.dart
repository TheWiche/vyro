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

/// Result of the desktop "close window" prompt.
class VyroCloseChoice {
  const VyroCloseChoice({required this.close, required this.dontAskAgain});
  final bool close;
  final bool dontAskAgain;
}

/// Desktop "¿Cerrar VYRO?" prompt shown when the window's X / Alt+F4 is used.
/// Mentions what will stop. Default focus is "Seguir aquí".
Future<VyroCloseChoice> showVyroCloseDialog(
  BuildContext context, {
  required bool playing,
  required int activeDownloads,
}) async {
  final result = await showDialog<VyroCloseChoice>(
    context: context,
    builder: (_) =>
        VyroCloseDialog(playing: playing, activeDownloads: activeDownloads),
  );
  return result ?? const VyroCloseChoice(close: false, dontAskAgain: false);
}

class VyroCloseDialog extends StatefulWidget {
  const VyroCloseDialog({
    super.key,
    required this.playing,
    required this.activeDownloads,
  });

  final bool playing;
  final int activeDownloads;

  @override
  State<VyroCloseDialog> createState() => _VyroCloseDialogState();
}

class _VyroCloseDialogState extends State<VyroCloseDialog> {
  bool _dontAsk = false;

  String get _message {
    final parts = <String>[
      if (widget.playing) 'La música dejará de sonar',
      if (widget.activeDownloads > 0)
        widget.activeDownloads == 1
            ? 'se detendrá 1 descarga en curso'
            : 'se detendrán ${widget.activeDownloads} descargas en curso',
    ];
    if (parts.isEmpty) return 'Se cerrará la aplicación.';
    final text = parts.join(' y ');
    return '${text[0].toUpperCase()}${text.substring(1)} si cierras VYRO.';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Dialog(
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '¿Cerrar VYRO?',
                style: VyroTypography.headingMedium.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _message,
                style: VyroTypography.bodyMedium.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _dontAsk = !_dontAsk),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Checkbox(
                        value: _dontAsk,
                        onChanged: (v) => setState(() => _dontAsk = v ?? false),
                      ),
                      Expanded(
                        child: Text(
                          'No volver a preguntar',
                          style: VyroTypography.bodyMedium.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: VyroButton(
                      label: 'Cerrar',
                      variant: VyroButtonVariant.secondary,
                      onPressed: () => Navigator.of(context).pop(
                        VyroCloseChoice(close: true, dontAskAgain: _dontAsk),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: VyroButton(
                      label: 'Seguir aquí',
                      autofocus: true,
                      onPressed: () => Navigator.of(context).pop(
                        const VyroCloseChoice(
                          close: false,
                          dontAskAgain: false,
                        ),
                      ),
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
