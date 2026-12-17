import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/services/settings_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';

/// Radio-style option tile shared by the single-choice settings dialogs.
Widget _optionTile({
  required VyroThemeTokens tokens,
  required bool isSelected,
  required String label,
  required VoidCallback onTap,
}) {
  return ListTile(
    autofocus: VyroDevice.isTv && isSelected,
    minTileHeight: VyroDevice.isTv ? 56 : null,
    leading: Icon(
      isSelected
          ? Icons.radio_button_checked_rounded
          : Icons.radio_button_off_rounded,
      color: isSelected ? tokens.primary : tokens.textSecondary,
    ),
    title: Text(
      label,
      style: VyroTypography.bodyMedium.copyWith(
        color: isSelected ? tokens.primary : tokens.textPrimary,
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
      ),
    ),
    onTap: onTap,
  );
}

Future<StreamingAudioQuality?> showStreamingQualityDialog(
  BuildContext context,
  StreamingAudioQuality current,
) {
  final tokens = VyroThemeTokens.of(context);
  return showDialog<StreamingAudioQuality>(
    context: context,
    builder: (ctx) => SimpleDialog(
      backgroundColor: tokens.surface,
      title: Text(
        'Calidad por internet',
        style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
      ),
      children: StreamingAudioQuality.values.map((q) {
        return _optionTile(
          tokens: tokens,
          isSelected: q == current,
          label: q.label,
          onTap: () => Navigator.of(ctx).pop(q),
        );
      }).toList(),
    ),
  );
}

/// "Transición entre canciones": gapless (0) or a 3/6/9/12 s fade.
Future<int?> showCrossfadeDialog(BuildContext context, int currentSeconds) {
  final tokens = VyroThemeTokens.of(context);
  return showDialog<int>(
    context: context,
    builder: (ctx) => SimpleDialog(
      backgroundColor: tokens.surface,
      title: Text(
        'Transición entre canciones',
        style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
      ),
      children: kCrossfadeOptionsSeconds.map((s) {
        return _optionTile(
          tokens: tokens,
          isSelected: s == currentSeconds,
          label: s == 0
              ? 'Sin fundido'
              : defaultTargetPlatform == TargetPlatform.android
              ? 'Hasta $s s'
              : '$s s',
          onTap: () => Navigator.of(ctx).pop(s),
        );
      }).toList(),
    ),
  );
}

Future<int?> showMusicCacheLimitDialog(BuildContext context, int currentMb) {
  final tokens = VyroThemeTokens.of(context);
  const options = [250, 500, 1024, 2048];
  return showDialog<int>(
    context: context,
    builder: (ctx) => SimpleDialog(
      backgroundColor: tokens.surface,
      title: Text(
        'Espacio para canciones guardadas',
        style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
      ),
      children: options.map((mb) {
        return _optionTile(
          tokens: tokens,
          isSelected: mb == currentMb,
          label: mb >= 1024 ? '${mb ~/ 1024} GB' : '$mb MB',
          onTap: () => Navigator.of(ctx).pop(mb),
        );
      }).toList(),
    ),
  );
}

Future<bool?> showClearMusicCacheDialog(BuildContext context) {
  final tokens = VyroThemeTokens.of(context);
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: tokens.surface,
      title: Text(
        'Borrar canciones guardadas',
        style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
      ),
      content: Text(
        'Se borrará la música que se guardó sola al escucharla por internet. Tus descargas no se tocan.',
        style: VyroTypography.bodyMedium.copyWith(color: tokens.textSecondary),
      ),
      actions: [
        TextButton(
          autofocus: VyroDevice.isTv,
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text('Vaciar', style: TextStyle(color: tokens.error)),
        ),
      ],
    ),
  );
}

/// Returns the entered key, `''` to delete it, or null when cancelled.
Future<String?> showShazamApiKeyDialog(BuildContext context) async {
  final tokens = VyroThemeTokens.of(context);
  final controller = TextEditingController(
    text: SettingsService.instance.getStoredShazamApiKey() ?? '',
  );
  bool obscure = true;

  final saved = await showDialog<String>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: tokens.surface,
            title: Text(
              'API Key de RapidAPI',
              style: VyroTypography.headingSmall.copyWith(
                color: tokens.textPrimary,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ingresa tu X-RapidAPI-Key gratuita de ShazamAPI en RapidAPI. Nunca se expone en el código fuente.',
                  style: VyroTypography.bodySmall.copyWith(
                    color: tokens.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: VyroDimensions.space3),
                TextField(
                  controller: controller,
                  obscureText: obscure,
                  style: VyroTypography.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'X-RapidAPI-Key',
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                      onPressed: () => setDialogState(() => obscure = !obscure),
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              if (SettingsService.instance.getStoredShazamApiKey() != null)
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(''),
                  child: Text(
                    'Eliminar',
                    style: TextStyle(color: tokens.error),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(
                  'Cancelar',
                  style: TextStyle(color: tokens.textSecondary),
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
                child: const Text('Guardar'),
              ),
            ],
          );
        },
      );
    },
  );

  controller.dispose();
  return saved;
}

/// Returns the entered URL or null when cancelled.
Future<String?> showShazamProxyUrlDialog(BuildContext context) async {
  final tokens = VyroThemeTokens.of(context);
  final controller = TextEditingController(
    text: SettingsService.instance.getShazamProxyUrl() ?? '',
  );

  final saved = await showDialog<String>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        backgroundColor: tokens.surface,
        title: Text(
          'URL de Proxy / Backend',
          style: VyroTypography.headingSmall.copyWith(
            color: tokens.textPrimary,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Si alojaste tu propio servidor para ocultar la RapidAPI Key, ingresa la URL del endpoint POST (multipart field "audio").',
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: VyroDimensions.space3),
            TextField(
              controller: controller,
              keyboardType: TextInputType.url,
              style: VyroTypography.bodyMedium.copyWith(
                color: tokens.textPrimary,
              ),
              decoration: const InputDecoration(
                hintText: 'https://tu-servidor.com/recognize',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancelar',
              style: TextStyle(color: tokens.textSecondary),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      );
    },
  );

  controller.dispose();
  return saved;
}

Future<bool?> showStoragePermissionDialog(BuildContext context) {
  final tokens = VyroThemeTokens.of(context);
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        'Permiso de almacenamiento',
        style: VyroTypography.headingSmall.copyWith(color: tokens.textPrimary),
      ),
      content: Text(
        'Para guardar archivos MP3 y MP4 en carpetas personalizadas (como Music o Movies) en Android 11+, conviene activar "Acceso a todos los archivos".',
        style: VyroTypography.bodyMedium.copyWith(
          color: tokens.textSecondary,
          height: 1.4,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Omitir'),
        ),
        ElevatedButton(
          autofocus: VyroDevice.isTv,
          style: ElevatedButton.styleFrom(minimumSize: const Size(140, 44)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Conceder acceso'),
        ),
      ],
    ),
  );
}
