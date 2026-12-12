import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../widgets/vyro_tv_focus_ring.dart';

class HomeMixedVideoPlaylistToggle extends StatelessWidget {
  final bool viewingPlaylist;
  final VyroThemeTokens tokens;
  final ValueChanged<bool> onSelectPlaylist;

  const HomeMixedVideoPlaylistToggle({
    super.key,
    required this.viewingPlaylist,
    required this.tokens,
    required this.onSelectPlaylist,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.elevated,
        borderRadius: VyroDimensions.radiusFull,
      ),
      child: Row(
        children: [
          _buildTab(
            label: 'Solo este video',
            icon: Icons.play_circle_outline_rounded,
            active: !viewingPlaylist,
            onTap: () => onSelectPlaylist(false),
          ),
          const SizedBox(width: 4),
          _buildTab(
            label: 'Toda la playlist',
            icon: Icons.playlist_play_rounded,
            active: viewingPlaylist,
            onTap: () => onSelectPlaylist(true),
          ),
        ],
      ),
    );
  }

  Widget _buildTab({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: VyroTvFocusRing(
        radius: 28,
        child: Material(
          color: active ? tokens.primary : Colors.transparent,
          borderRadius: VyroDimensions.radiusFull,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: BoxConstraints(minHeight: vyroTvMinTarget(44)),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 18,
                      color: active ? tokens.onPrimary : tokens.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: VyroTypography.label.copyWith(
                        fontSize: 12.5,
                        color: active ? tokens.onPrimary : tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
