import 'package:flutter/material.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_dimensions.dart';
import '../../core/theme/vyro_typography.dart';

/// Primary 4-section non-redundant navigation bar:
/// Inicio (Downloader + Shazam) · Música (Metrolist Hub) · Descargas (Cola activa) · Biblioteca (Offline)
class VyroBottomNavigation extends StatelessWidget {
  final int currentIndex;
  final int activeDownloadsCount;
  final ValueChanged<int> onDestinationSelected;

  const VyroBottomNavigation({
    super.key,
    required this.currentIndex,
    required this.activeDownloadsCount,
    required this.onDestinationSelected,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(
          top: BorderSide(color: tokens.border, width: 1),
        ),
      ),
      child: NavigationBar(
        height: VyroDimensions.navigationHeight,
        selectedIndex: currentIndex,
        onDestinationSelected: onDestinationSelected,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Inicio',
          ),
          const NavigationDestination(
            icon: Icon(Icons.music_note_outlined),
            selectedIcon: Icon(Icons.music_note_rounded),
            label: 'Música',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: activeDownloadsCount > 0,
              backgroundColor: tokens.primary,
              textColor: tokens.onPrimary,
              label: Text(
                '$activeDownloadsCount',
                style: VyroTypography.metricSmall.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: tokens.onPrimary,
                ),
              ),
              child: const Icon(Icons.download_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: activeDownloadsCount > 0,
              backgroundColor: tokens.primary,
              textColor: tokens.onPrimary,
              label: Text(
                '$activeDownloadsCount',
                style: VyroTypography.metricSmall.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: tokens.onPrimary,
                ),
              ),
              child: const Icon(Icons.download_rounded),
            ),
            label: 'Descargas',
          ),
          const NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder_rounded),
            label: 'Biblioteca',
          ),
        ],
      ),
    );
  }
}
