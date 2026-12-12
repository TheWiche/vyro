import 'package:flutter/material.dart';

import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../widgets/vyro_tv_focus_ring.dart';
import 'library_models.dart';

const libraryNoBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(18)),
  borderSide: BorderSide.none,
);

List<PopupMenuEntry<String>> libraryMenuItems(
  VyroThemeTokens tokens, {
  required bool playlist,
  required bool share,
  required bool delete,
}) {
  PopupMenuItem<String> item(
    String value,
    IconData icon,
    String label, {
    Color? color,
  }) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color ?? tokens.textSecondary),
          const SizedBox(width: 12),
          Text(
            label,
            style: VyroTypography.label.copyWith(
              color: color ?? tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  return [
    if (playlist)
      item('playlist', Icons.playlist_add_rounded, 'Añadir a playlist'),
    if (share) item('share', Icons.ios_share_rounded, 'Compartir'),
    if (delete)
      item(
        'delete',
        Icons.delete_outline_rounded,
        'Eliminar',
        color: tokens.error,
      ),
  ];
}

/// Right-click menu: same actions as the "Más acciones" button.
Future<void> showLibraryEntryContextMenu(
  BuildContext context,
  Offset globalPosition,
  VyroThemeTokens tokens, {
  VoidCallback? onAddToPlaylist,
  VoidCallback? onShare,
  VoidCallback? onDelete,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final choice = await showMenu<String>(
    context: context,
    color: tokens.elevated,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    position: RelativeRect.fromRect(
      globalPosition & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: libraryMenuItems(
      tokens,
      playlist: onAddToPlaylist != null,
      share: onShare != null,
      delete: onDelete != null,
    ),
  );
  switch (choice) {
    case 'playlist':
      onAddToPlaylist?.call();
    case 'share':
      onShare?.call();
    case 'delete':
      onDelete?.call();
  }
}

/// Global center of the widget behind [context], used to anchor menus opened
/// from the keyboard / remote instead of a pointer position.
Offset libraryCenterOf(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return Offset.zero;
  return box.localToGlobal(box.size.center(Offset.zero));
}

class LibraryEntryMenu extends StatelessWidget {
  final VyroThemeTokens tokens;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback onShare;
  final VoidCallback? onDelete;

  const LibraryEntryMenu({
    super.key,
    required this.tokens,
    required this.onAddToPlaylist,
    required this.onShare,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final showShare = !VyroDevice.isTv;
    if (VyroDevice.isTv && onAddToPlaylist == null && onDelete == null) {
      return const SizedBox.shrink();
    }
    return VyroTvFocusRing(
      radius: 28,
      child: PopupMenuButton<String>(
        tooltip: 'Más acciones',
        padding: EdgeInsets.all(VyroDevice.isTv ? 17 : 10),
        color: tokens.elevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        icon: Icon(
          Icons.more_vert_rounded,
          size: 22,
          color: tokens.textSecondary,
        ),
        onSelected: (v) {
          switch (v) {
            case 'playlist':
              onAddToPlaylist?.call();
            case 'share':
              onShare();
            case 'delete':
              onDelete?.call();
          }
        },
        itemBuilder: (_) => libraryMenuItems(
          tokens,
          playlist: onAddToPlaylist != null,
          share: showShare,
          delete: onDelete != null,
        ),
      ),
    );
  }
}

class LibraryEmptyState extends StatelessWidget {
  final VyroThemeTokens tokens;
  final double hPad;
  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback? onAction;

  const LibraryEmptyState({
    super.key,
    required this.tokens,
    this.hPad = 24,
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(hPad == 20 ? 24 : hPad, 48, 24, 160),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: VyroTypography.headingMedium.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                body,
                style: VyroTypography.bodyMedium.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            VyroTvFocusRing(
              radius: 28,
              child: TextButton(
                autofocus: VyroDevice.isTv,
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: tokens.primary,
                  minimumSize: Size(44, vyroTvMinTarget(44)),
                  padding: VyroDevice.isTv
                      ? const EdgeInsets.symmetric(horizontal: 16)
                      : EdgeInsets.zero,
                ),
                child: Text(
                  actionLabel,
                  style: VyroTypography.label.copyWith(color: tokens.primary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LibrarySortButton extends StatelessWidget {
  final VyroThemeTokens tokens;
  final LibrarySort value;
  final ValueChanged<LibrarySort> onChanged;

  const LibrarySortButton({
    super.key,
    required this.tokens,
    required this.value,
    required this.onChanged,
  });

  static String _label(LibrarySort s) => switch (s) {
    LibrarySort.recent => 'Recientes',
    LibrarySort.name => 'Nombre',
    LibrarySort.size => 'Tamaño',
  };

  @override
  Widget build(BuildContext context) {
    final size = vyroTvMinTarget(48);
    return VyroTvFocusRing(
      radius: 18,
      child: PopupMenuButton<LibrarySort>(
        tooltip: 'Ordenar: ${_label(value)}',
        initialValue: value,
        onSelected: onChanged,
        color: tokens.elevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        itemBuilder: (_) => [
          for (final s in LibrarySort.values)
            PopupMenuItem(
              value: s,
              child: Text(
                _label(s),
                style: VyroTypography.label.copyWith(
                  color: s == value ? tokens.primary : tokens.textPrimary,
                ),
              ),
            ),
        ],
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              Icons.swap_vert_rounded,
              size: 22,
              color: tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
