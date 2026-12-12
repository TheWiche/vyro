import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_art.dart';
import '../../../../shared/widgets/vyro_pulse.dart';
import '../../data/models/recognized_track.dart';
import '../bloc/music_recognition_cubit.dart';
import '../bloc/music_recognition_state.dart';
import 'music_recognition_sheet/error_view.dart';
import 'music_recognition_sheet/floating_bubble_pill.dart';
import 'music_recognition_sheet/listening_pulse.dart';
import 'music_recognition_sheet/recent_history.dart';
import 'music_recognition_sheet/result_action.dart';
import 'music_recognition_sheet/result_reveal.dart';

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
    super.dispose();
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
          final isListeningView =
              state.status == RecognitionStatus.recording ||
              state.status == RecognitionStatus.analyzing ||
              state.status == RecognitionStatus.idle;
          final track = state.status == RecognitionStatus.success
              ? state.recognizedTrack
              : null;

          Widget shell(Color? tint) {
            final base = tokens.background;
            final color = tint == null
                ? base
                : (Color.lerp(base, tint, 0.14) ?? base);
            return AnimatedContainer(
              duration: reduce ? Duration.zero : VyroMotion.slow,
              curve: VyroMotion.settle,
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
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
                              RecognitionErrorView(
                                tokens: tokens,
                                state: state,
                                onOpenSettings: widget.onOpenSettings,
                              ),
                            if (state.history.isNotEmpty) ...[
                              const SizedBox(height: 28),
                              RecognitionRecentHistory(
                                tokens: tokens,
                                state: state,
                                onUseTrackUrl: widget.onUseTrackUrl,
                              ),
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
            duration: tokens.reduceAnimations ? Duration.zero : VyroMotion.base,
            curve: Curves.easeOut,
            builder: (context, level, _) => ListeningPulse(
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
          FloatingBubblePill(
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
          ResultAction(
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
          ResultAction(
            icon: Icons.tune_rounded,
            label: 'Formatos',
            tokens: tokens,
            onTap: () {
              widget.onUseTrackUrl(track);
              Navigator.of(context).pop();
            },
          ),
        ] else
          ResultAction(
            icon: Icons.tune_rounded,
            label: 'Ver formatos',
            highlight: true,
            tokens: tokens,
            onTap: () {
              widget.onUseTrackUrl(track);
              Navigator.of(context).pop();
            },
          ),
        ResultAction(
          icon: Icons.link_rounded,
          label: 'Copiar enlace',
          tokens: tokens,
          onTap: () {
            Clipboard.setData(ClipboardData(text: track.youtubeUrl!));
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('Enlace copiado')));
          },
        ),
      ],
      ResultAction(
        icon: Icons.mic_none_rounded,
        label: 'Escuchar otra',
        tokens: tokens,
        onTap: cubit.startListening,
      ),
    ];

    return ResultReveal(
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
}
