import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_art.dart';
import '../../../../shared/widgets/vyro_button.dart';
import '../../../../shared/widgets/vyro_pulse.dart';
import '../../data/models/recognized_track.dart';
import '../bloc/music_recognition_cubit.dart';
import '../bloc/music_recognition_state.dart';

/// VYRO music recognition: a full-height listening moment (mint pulse +
/// waveform), then a calm result with the cover as protagonist.
class MusicRecognitionSheet extends StatefulWidget {
  final ValueChanged<RecognizedTrack> onUseTrackUrl;
  final Future<void> Function(RecognizedTrack track)? onQuickDownloadTrack;
  final VoidCallback? onOpenSettings;
  final bool autoStart;

  const MusicRecognitionSheet({
    super.key,
    required this.onUseTrackUrl,
    this.onQuickDownloadTrack,
    this.onOpenSettings,
    this.autoStart = true,
  });

  @override
  State<MusicRecognitionSheet> createState() => _MusicRecognitionSheetState();
}

class _MusicRecognitionSheetState extends State<MusicRecognitionSheet>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulseController;
  final TextEditingController _quickKeyController = TextEditingController();
  bool _obscureQuickKey = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cubit = context.read<MusicRecognitionCubit>();
      unawaited(cubit.syncFloatingBubbleStatus());
      final st = cubit.state.status;
      if (widget.autoStart &&
          st != RecognitionStatus.recording &&
          st != RecognitionStatus.analyzing) {
        cubit.startListening();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = VyroThemeTokens.of(context).reduceAnimations;
    if (reduce) {
      _pulseController.stop();
    } else if (!_pulseController.isAnimating) {
      _pulseController.repeat();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<MusicRecognitionCubit>().completePendingBubbleActivation();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseController.dispose();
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
    final tokens = VyroThemeTokens.of(context);
    final mq = MediaQuery.of(context);
    final maxHeight = mq.size.height - mq.padding.top - 8;
    final bottomPadding = mq.viewInsets.bottom + mq.padding.bottom;
    final reduce = tokens.reduceAnimations;

    return AnimatedSize(
      duration: reduce ? Duration.zero : VyroMotion.slow,
      curve: VyroMotion.settle,
      alignment: Alignment.bottomCenter,
      child: BlocBuilder<MusicRecognitionCubit, MusicRecognitionState>(
        builder: (context, state) {
          final isListeningView = state.status == RecognitionStatus.recording ||
              state.status == RecognitionStatus.analyzing ||
              state.status == RecognitionStatus.idle;
          final track = state.status == RecognitionStatus.success
              ? state.recognizedTrack
              : null;

          Widget shell(Color? tint) {
            final base = tokens.background;
            final color =
                tint == null ? base : (Color.lerp(base, tint, 0.14) ?? base);
            return AnimatedContainer(
              duration: reduce ? Duration.zero : VyroMotion.slow,
              curve: VyroMotion.settle,
              decoration: BoxDecoration(
                color: color,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: EdgeInsets.fromLTRB(24, 12, 24, 20 + bottomPadding),
              child: isListeningView
                  ? SizedBox(
                      height: maxHeight - 32 - bottomPadding,
                      child: _buildListeningView(context, tokens, state),
                    )
                  : ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: maxHeight - 32 - bottomPadding,
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildTopBar(context, tokens),
                            const SizedBox(height: 8),
                            if (track != null)
                              _buildSuccessView(context, tokens, track)
                            else
                              _buildErrorView(context, tokens, state),
                            if (state.history.isNotEmpty) ...[
                              const SizedBox(height: 28),
                              _buildRecentHistory(context, tokens, state),
                            ],
                          ],
                        ),
                      ),
                    ),
            );
          }

          if (track != null) {
            return VyroTint(
              thumbnailUrl: track.coverArtUrl,
              builder: (context, tint) => shell(tint),
            );
          }
          return shell(null);
        },
      ),
    );
  }

  Widget _handle(VyroThemeTokens tokens) => Center(
        child: Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: tokens.textSecondary.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      );

  Widget _buildTopBar(BuildContext context, VyroThemeTokens tokens) {
    return Column(
      children: [
        _handle(tokens),
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            onPressed: () => Navigator.of(context).pop(),
            tooltip: 'Cerrar',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, color: tokens.textSecondary),
          ),
        ),
      ],
    );
  }

  // ───────────────────────── Listening ─────────────────────────

  Widget _buildListeningView(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicRecognitionState state,
  ) {
    final isAnalyzing = state.status == RecognitionStatus.analyzing;
    final amp = state.currentAmplitude.clamp(0.0, 1.0);
    final cubit = context.read<MusicRecognitionCubit>();

    return Column(
      children: [
        _handle(tokens),
        const Spacer(flex: 3),
        Semantics(
          liveRegion: true,
          label: isAnalyzing ? 'Identificando canción' : 'Escuchando',
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: amp),
            duration:
                tokens.reduceAnimations ? Duration.zero : VyroMotion.base,
            curve: Curves.easeOut,
            builder: (context, level, _) => _ListeningPulse(
              animation: _pulseController,
              level: level,
              analyzing: isAnalyzing,
              tokens: tokens,
            ),
          ),
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: 220,
          child: VyroWaveform(
            seed: 'vyro-listening',
            progress: 0,
            loading: true,
            height: 32,
            barWidth: 3,
            gap: 3,
            playedColor: tokens.primary,
            idleColor: tokens.primary.withValues(alpha: 0.35),
          ),
        ),
        const SizedBox(height: 32),
        Text(
          isAnalyzing ? 'Identificando…' : 'Escuchando…',
          textAlign: TextAlign.center,
          style: VyroTypography.headingLarge.copyWith(
            fontSize: 32,
            fontWeight: FontWeight.w800,
            color: tokens.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          isAnalyzing
              ? 'Buscando una coincidencia'
              : 'Acerca el teléfono a la fuente de sonido',
          textAlign: TextAlign.center,
          style: VyroTypography.bodyMedium.copyWith(
            color: tokens.textSecondary,
          ),
        ),
        const Spacer(flex: 4),
        if (!isAnalyzing) ...[
          if (state.canStopEarly)
            TextButton(
              onPressed: cubit.stopAndAnalyze,
              style: TextButton.styleFrom(
                foregroundColor: tokens.primary,
                minimumSize: const Size(44, 44),
              ),
              child: Text(
                'Analizar ya',
                style: VyroTypography.button.copyWith(color: tokens.primary),
              ),
            ),
          TextButton(
            onPressed: () {
              cubit.cancelListening();
              Navigator.of(context).pop();
            },
            style: TextButton.styleFrom(
              foregroundColor: tokens.textSecondary,
              minimumSize: const Size(44, 44),
            ),
            child: Text(
              'Cancelar',
              style: VyroTypography.button.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 4),
          _FloatingBubblePill(
            active: state.floatingBubbleActive,
            awaitingOverlay: state.awaitingOverlayPermission,
            tokens: tokens,
            onTap: cubit.toggleFloatingBubble,
          ),
        ] else
          const SizedBox(height: 44),
      ],
    );
  }

  // ───────────────────────── Result ─────────────────────────

  Widget _buildSuccessView(
    BuildContext context,
    VyroThemeTokens tokens,
    RecognizedTrack track,
  ) {
    final quickFormat = SettingsService.instance.getAudioFormat().shortLabel;
    final cubit = context.read<MusicRecognitionCubit>();
    final width = MediaQuery.sizeOf(context).width;
    final artSize = ((width - 48) * 0.62).clamp(160.0, 260.0);
    final detail = (track.album != null && track.album!.isNotEmpty)
        ? track.album!
        : (track.genre ?? '');

    final actions = <Widget>[
      if (track.hasYoutubeUrl) ...[
        if (widget.onQuickDownloadTrack != null) ...[
          _ResultAction(
            icon: Icons.download_rounded,
            label: 'Descargar',
            caption: quickFormat,
            highlight: true,
            tokens: tokens,
            onTap: () async {
              Navigator.of(context).pop();
              await widget.onQuickDownloadTrack!(track);
            },
          ),
          _ResultAction(
            icon: Icons.tune_rounded,
            label: 'Formatos',
            tokens: tokens,
            onTap: () {
              widget.onUseTrackUrl(track);
              Navigator.of(context).pop();
            },
          ),
        ] else
          _ResultAction(
            icon: Icons.tune_rounded,
            label: 'Ver formatos',
            highlight: true,
            tokens: tokens,
            onTap: () {
              widget.onUseTrackUrl(track);
              Navigator.of(context).pop();
            },
          ),
        _ResultAction(
          icon: Icons.link_rounded,
          label: 'Copiar enlace',
          tokens: tokens,
          onTap: () {
            Clipboard.setData(ClipboardData(text: track.youtubeUrl!));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Enlace copiado')),
            );
          },
        ),
      ],
      _ResultAction(
        icon: Icons.mic_none_rounded,
        label: 'Escuchar otra',
        tokens: tokens,
        onTap: cubit.startListening,
      ),
    ];

    return _ResultReveal(
      key: ValueKey('${track.title}|${track.artist}|${track.recognizedAt}'),
      reduce: tokens.reduceAnimations,
      builder: (context, stage) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          stage(
            0.0,
            0.6,
            scaleFrom: 0.86,
            child: Center(
              child: VyroArt(
                thumbnailUrl: track.coverArtUrl,
                size: artSize,
                radius: 28,
                fallbackIcon: Icons.music_note_rounded,
              ),
            ),
          ),
          const SizedBox(height: 28),
          stage(
            0.25,
            0.8,
            rise: 10,
            child: Column(
              children: [
                Text(
                  track.title,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.headingLarge.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  track.artist,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.bodyLarge.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    detail,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VyroTypography.bodySmall.copyWith(
                      color: tokens.textSecondary.withValues(alpha: 0.7),
                    ),
                  ),
                ],
                if (!track.hasYoutubeUrl) ...[
                  const SizedBox(height: 10),
                  Text(
                    'No encontramos un enlace para guardarla.',
                    textAlign: TextAlign.center,
                    style: VyroTypography.bodySmall.copyWith(
                      color: tokens.warning,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 28),
          stage(
            0.5,
            1.0,
            rise: 8,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final a in actions) Expanded(child: a)],
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── Error / no match ─────────────────────────

  Widget _buildErrorView(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicRecognitionState state,
  ) {
    final errType = state.errorType ?? RecognitionErrorType.unknown;
    final isMissingKey = errType == RecognitionErrorType.missingApiKey ||
        errType == RecognitionErrorType.invalidApiKey;
    final isPermanentPerm =
        errType == RecognitionErrorType.permissionPermanentlyDenied;
    final cubit = context.read<MusicRecognitionCubit>();

    final IconData icon = switch (errType) {
      RecognitionErrorType.permissionDenied ||
      RecognitionErrorType.permissionPermanentlyDenied =>
        Icons.mic_off_rounded,
      RecognitionErrorType.networkError => Icons.wifi_off_rounded,
      RecognitionErrorType.missingApiKey ||
      RecognitionErrorType.invalidApiKey =>
        Icons.vpn_key_off_rounded,
      RecognitionErrorType.quotaExceeded => Icons.hourglass_disabled_rounded,
      RecognitionErrorType.silentAudio ||
      RecognitionErrorType.tooShort =>
        Icons.volume_off_rounded,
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
      _ => (
          'No pudimos identificarla',
          'Inténtalo de nuevo en un momento.',
        ),
    };
    final message = state.errorMessage;
    final body = (message != null && message.trim().isNotEmpty)
        ? message
        : hint;

    return _ResultReveal(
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
            if (widget.onOpenSettings != null &&
                (isMissingKey ||
                    errType == RecognitionErrorType.quotaExceeded))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onOpenSettings!();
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
              child: _FloatingBubblePill(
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

  // ───────────────────────── History ─────────────────────────

  Widget _buildRecentHistory(
    BuildContext context,
    VyroThemeTokens tokens,
    MusicRecognitionState state,
  ) {
    final items = state.history.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Recientes',
                style: VyroTypography.headingSmall.copyWith(
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                ),
              ),
            ),
            TextButton(
              onPressed: () =>
                  context.read<MusicRecognitionCubit>().clearHistory(),
              style: TextButton.styleFrom(
                foregroundColor: tokens.textSecondary,
                minimumSize: const Size(44, 44),
              ),
              child: Text(
                'Limpiar',
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        for (final track in items)
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: track.hasYoutubeUrl
                ? () {
                    widget.onUseTrackUrl(track);
                    Navigator.of(context).pop();
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  VyroArt(
                    thumbnailUrl: track.coverArtUrl,
                    size: 48,
                    radius: 14,
                    fallbackIcon: Icons.music_note_rounded,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.label.copyWith(
                            fontSize: 14,
                            color: tokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VyroTypography.bodySmall.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (track.hasYoutubeUrl)
                    Icon(
                      Icons.download_for_offline_outlined,
                      size: 22,
                      color: tokens.primary,
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ───────────────────────── Parts ─────────────────────────

typedef _StageBuilder = Widget Function(
  double begin,
  double end, {
  required Widget child,
  double scaleFrom,
  double rise,
});

/// One staged entrance for the result (single orchestrated moment).
class _ResultReveal extends StatefulWidget {
  final bool reduce;
  final Widget Function(BuildContext context, _StageBuilder stage) builder;

  const _ResultReveal({
    super.key,
    required this.reduce,
    required this.builder,
  });

  @override
  State<_ResultReveal> createState() => _ResultRevealState();
}

class _ResultRevealState extends State<_ResultReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
      value: widget.reduce ? 1.0 : 0.0,
    );
    if (!widget.reduce) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _stage(
    double begin,
    double end, {
    required Widget child,
    double scaleFrom = 1.0,
    double rise = 0.0,
  }) {
    final curved = CurvedAnimation(
      parent: _c,
      curve: Interval(begin, end, curve: VyroMotion.settle),
    );
    return AnimatedBuilder(
      animation: curved,
      child: child,
      builder: (context, child) {
        final t = curved.value;
        Widget w = Opacity(opacity: t.clamp(0.0, 1.0), child: child);
        if (rise != 0) {
          w = Transform.translate(offset: Offset(0, (1 - t) * rise), child: w);
        }
        if (scaleFrom != 1.0) {
          w = Transform.scale(scale: scaleFrom + (1 - scaleFrom) * t, child: w);
        }
        return w;
      },
    );
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _stage);
}

class _ResultAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? caption;
  final bool highlight;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _ResultAction({
    required this.icon,
    required this.label,
    required this.tokens,
    required this.onTap,
    this.caption,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: caption == null ? label : '$label $caption',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: highlight ? tokens.primary : tokens.surface,
                ),
                child: Icon(
                  icon,
                  size: 24,
                  color: highlight ? tokens.onPrimary : tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: highlight ? tokens.primary : tokens.textPrimary,
                ),
              ),
              if (caption != null)
                Text(
                  caption!,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: VyroTypography.bodySmall.copyWith(
                    fontSize: 11,
                    color: tokens.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Concentric mint rings that expand outward; the mic level widens them.
class _ListeningPulse extends StatelessWidget {
  final Animation<double> animation;
  final double level;
  final bool analyzing;
  final VyroThemeTokens tokens;

  const _ListeningPulse({
    required this.animation,
    required this.level,
    required this.analyzing,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    const box = 260.0;
    const core = 96.0;
    return SizedBox(
      width: box,
      height: box,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _RingsPainter(
                  animation: animation,
                  level: level,
                  color: tokens.primary,
                  coreRadius: core / 2,
                  still: tokens.reduceAnimations,
                ),
              ),
            ),
          ),
          AnimatedScale(
            scale: 1.0 + level * 0.14,
            duration:
                tokens.reduceAnimations ? Duration.zero : VyroMotion.fast,
            curve: VyroMotion.settle,
            child: Container(
              width: core,
              height: core,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tokens.primary,
              ),
              child: Icon(
                analyzing ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                size: 38,
                color: tokens.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  final Animation<double> animation;
  final double level;
  final Color color;
  final double coreRadius;
  final bool still;

  _RingsPainter({
    required this.animation,
    required this.level,
    required this.color,
    required this.coreRadius,
    required this.still,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;
    const rings = 3;
    for (var i = 0; i < rings; i++) {
      final double phase =
          still ? (i + 1) / (rings + 1) : (animation.value + i / rings) % 1.0;
      final eased = Curves.easeOutCubic.transform(phase);
      final reach = (1.0 + level * 0.18).clamp(1.0, 1.2);
      final r = math.min(
        coreRadius + (maxR - coreRadius) * eased * reach,
        maxR * 1.15,
      );
      final fade = still ? 0.5 : (1 - phase);
      final boost = 0.55 + 0.45 * level;
      final alpha = (fade * boost).clamp(0.0, 1.0);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: alpha * 0.10),
      );
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = color.withValues(alpha: alpha * 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.level != level ||
      old.color != color ||
      old.still != still ||
      old.coreRadius != coreRadius;
}

class _FloatingBubblePill extends StatelessWidget {
  final bool active;
  final bool awaitingOverlay;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _FloatingBubblePill({
    required this.active,
    required this.awaitingOverlay,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final label = active
        ? 'Desactivar burbuja flotante'
        : (awaitingOverlay
            ? 'Permiso concedido, activar burbuja'
            : 'Burbuja flotante para otras apps');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active
                    ? Icons.bubble_chart_rounded
                    : Icons.picture_in_picture_alt_rounded,
                size: 18,
                color: active ? tokens.primary : tokens.textSecondary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyroTypography.bodySmall.copyWith(
                    fontWeight: FontWeight.w600,
                    color: active ? tokens.primary : tokens.textSecondary,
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
