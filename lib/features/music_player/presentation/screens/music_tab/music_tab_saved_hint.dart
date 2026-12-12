import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';

/// Quiet, non-interactive note shown above the Descubrir shelves when the
/// latest refresh failed and saved content is on screen. Never an error wall.
class VyroSavedContentHint extends StatelessWidget {
  final VyroThemeTokens tokens;
  final double horizontal;

  const VyroSavedContentHint({
    super.key,
    required this.tokens,
    this.horizontal = 20,
  });

  static const String message = 'Mostrando contenido guardado';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontal, 14, horizontal, 0),
      child: Semantics(
        liveRegion: true,
        label: message,
        child: ExcludeSemantics(
          child: Row(
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 16,
                color: tokens.textSecondary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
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
