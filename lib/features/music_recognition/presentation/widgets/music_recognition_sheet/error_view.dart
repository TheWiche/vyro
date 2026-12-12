import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../../core/services/permission_service.dart';
import '../../../../../core/services/settings_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_button.dart';
import '../../../data/models/recognized_track.dart';
import '../../bloc/music_recognition_cubit.dart';
import '../../bloc/music_recognition_state.dart';
import 'floating_bubble_pill.dart';
import 'result_reveal.dart';

/// Error / no-match view of the recognition sheet.
class RecognitionErrorView extends StatefulWidget {
  final VyroThemeTokens tokens;
  final MusicRecognitionState state;
  final VoidCallback? onOpenSettings;

  const RecognitionErrorView({
    super.key,
    required this.tokens,
    required this.state,
    this.onOpenSettings,
  });

  @override
  State<RecognitionErrorView> createState() => _RecognitionErrorViewState();
}

class _RecognitionErrorViewState extends State<RecognitionErrorView> {
  final TextEditingController _quickKeyController = TextEditingController();
  bool _obscureQuickKey = true;

  @override
  void dispose() {
    _quickKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveQuickApiKey() async {
    final key = _quickKeyController.text.trim();
    if (key.isEmpty) return;
    await SettingsService.instance.setShazamProvider(
      ShazamApiProvider.rapidApiShazam,
    );
    await SettingsService.instance.setShazamApiKey(key);
    if (!mounted) return;
    context.read<MusicRecognitionCubit>().startListening();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final state = widget.state;
    final onOpenSettings = widget.onOpenSettings;
    final errType = state.errorType ?? RecognitionErrorType.unknown;
    final isMissingKey =
        errType == RecognitionErrorType.missingApiKey ||
        errType == RecognitionErrorType.invalidApiKey;
    final isPermanentPerm =
        errType == RecognitionErrorType.permissionPermanentlyDenied;
    final cubit = context.read<MusicRecognitionCubit>();

    final IconData icon = switch (errType) {
      RecognitionErrorType.permissionDenied ||
      RecognitionErrorType.permissionPermanentlyDenied => Icons.mic_off_rounded,
      RecognitionErrorType.networkError => Icons.wifi_off_rounded,
      RecognitionErrorType.missingApiKey ||
      RecognitionErrorType.invalidApiKey => Icons.vpn_key_off_rounded,
      RecognitionErrorType.quotaExceeded => Icons.hourglass_disabled_rounded,
      RecognitionErrorType.silentAudio ||
      RecognitionErrorType.tooShort => Icons.volume_off_rounded,
      _ => Icons.music_off_rounded,
    };

    final (String title, String hint) = switch (errType) {
      RecognitionErrorType.noMatch => (
        'No la encontramos',
        'Acerca el teléfono a la fuente e inténtalo de nuevo.',
      ),
      RecognitionErrorType.permissionDenied ||
      RecognitionErrorType.permissionPermanentlyDenied => (
        'Necesitamos el micrófono',
        'Permite el acceso para poder escuchar la música.',
      ),
      RecognitionErrorType.networkError => (
        'Sin conexión',
        'Revisa tu internet y vuelve a intentarlo.',
      ),
      RecognitionErrorType.missingApiKey ||
      RecognitionErrorType.invalidApiKey => (
        'Falta una clave de acceso',
        'Pega tu clave para activar el reconocimiento.',
      ),
      RecognitionErrorType.quotaExceeded => (
        'Llegaste al límite',
        'Prueba más tarde o cambia la clave en Ajustes.',
      ),
      RecognitionErrorType.silentAudio => (
        'Casi no se escucha',
        'Sube el volumen o acércate más al sonido.',
      ),
      RecognitionErrorType.tooShort => (
        'Fue muy corto',
        'Déjalo sonar unos segundos más.',
      ),
      _ => ('No pudimos identificarla', 'Inténtalo de nuevo en un momento.'),
    };
    final message = state.errorMessage;
    final body = (message != null && message.trim().isNotEmpty)
        ? message
        : hint;

    return ResultReveal(
      key: ValueKey('err|${errType.name}|${state.errorMessage}'),
      reduce: tokens.reduceAnimations,
      builder: (context, stage) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          stage(
            0.0,
            0.6,
            scaleFrom: 0.9,
            child: Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: tokens.surface,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 30, color: tokens.textSecondary),
              ),
            ),
          ),
          const SizedBox(height: 20),
          stage(
            0.2,
            0.8,
            rise: 8,
            child: Column(
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: VyroTypography.headingLarge.copyWith(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: VyroTypography.bodyMedium.copyWith(
                    color: tokens.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          if (isMissingKey &&
              SettingsService.instance.getShazamProvider() !=
                  ShazamApiProvider.customProxy) ...[
            const SizedBox(height: 20),
            TextField(
              controller: _quickKeyController,
              obscureText: _obscureQuickKey,
              style: VyroTypography.bodyMedium.copyWith(
                color: tokens.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: 'X-RapidAPI-Key',
                filled: true,
                fillColor: tokens.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                suffixIcon: IconButton(
                  tooltip: _obscureQuickKey ? 'Mostrar clave' : 'Ocultar clave',
                  icon: Icon(
                    _obscureQuickKey
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                    color: tokens.textSecondary,
                  ),
                  onPressed: () =>
                      setState(() => _obscureQuickKey = !_obscureQuickKey),
                ),
              ),
            ),
            const SizedBox(height: 12),
            VyroButton(
              label: 'Guardar y escuchar',
              icon: Icons.vpn_key_rounded,
              onPressed: _saveQuickApiKey,
            ),
          ],
          const SizedBox(height: 24),
          if (isPermanentPerm)
            VyroButton(
              label: 'Abrir ajustes del sistema',
              icon: Icons.settings_outlined,
              onPressed: () =>
                  PermissionService.instance.openSystemAppSettings(),
            )
          else ...[
            VyroButton(
              label: 'Intentar de nuevo',
              icon: Icons.refresh_rounded,
              variant: isMissingKey
                  ? VyroButtonVariant.secondary
                  : VyroButtonVariant.primary,
              onPressed: cubit.startListening,
            ),
            if (onOpenSettings != null &&
                (isMissingKey || errType == RecognitionErrorType.quotaExceeded))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onOpenSettings();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.primary,
                    minimumSize: const Size(44, 44),
                  ),
                  child: Text(
                    'Configurar en Ajustes',
                    style: VyroTypography.button.copyWith(
                      color: tokens.primary,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Center(
              child: FloatingBubblePill(
                active: state.floatingBubbleActive,
                awaitingOverlay: state.awaitingOverlayPermission,
                tokens: tokens,
                onTap: cubit.toggleFloatingBubble,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
