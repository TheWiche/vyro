import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';

/// Compact secondary row that opens microphone song recognition.
class HomeRecognitionRow extends StatelessWidget {
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const HomeRecognitionRow({
    super.key,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Reconocer una canción',
      child: Material(
        color: tokens.surface,
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.mic_none_rounded, color: tokens.primary, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reconocer una canción',
                          style: VyroTypography.label.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        Text(
                          'Deja que escuche lo que suena y te digo cuál es.',
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: tokens.textSecondary,
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
