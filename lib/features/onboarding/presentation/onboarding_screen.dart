import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../../../core/platform/vyro_device.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/theme/vyro_colors.dart';
import '../../../core/theme/vyro_dimensions.dart';
import '../../../core/theme/vyro_motion.dart';
import '../../../core/theme/vyro_typography.dart';
import '../../../shared/widgets/vyro_focusable.dart';
import '../../../shared/widgets/vyro_logo.dart';
import '../../../shared/widgets/vyro_pulse.dart';
import 'onboarding_content.dart';

/// Asks only for the permissions in [plan]. Never throws and never blocks:
/// a denial just moves on.
Future<void> requestOnboardingPermissions(
  OnboardingPermissionPlan plan,
) async {
  final service = PermissionService.instance;
  Future<void> safe(Future<Object?> Function() ask) async {
    try {
      await ask();
    } catch (_) {}
  }

  if (plan.storage) await safe(service.requestStoragePermission);
  if (plan.notifications) await safe(service.requestNotificationPermission);
  if (plan.microphone) await safe(service.requestMicrophonePermission);
}

/// Shows the app root while the first-run welcome is pending, then the app.
/// Lives above MainScreen so existing screens never see the flow.
class VyroOnboardingGate extends StatefulWidget {
  final bool show;
  final Widget child;

  const VyroOnboardingGate({super.key, required this.show, required this.child});

  @override
  State<VyroOnboardingGate> createState() => _VyroOnboardingGateState();
}

class _VyroOnboardingGateState extends State<VyroOnboardingGate> {
  late bool _show = widget.show;

  @override
  Widget build(BuildContext context) {
    if (!_show) return widget.child;
    return VyroOnboardingScreen(onFinished: () => setState(() => _show = false));
  }
}

/// First-run welcome: three short pages, always skippable.
class VyroOnboardingScreen extends StatefulWidget {
  final VoidCallback onFinished;

  /// Overridable for tests. Defaults to [requestOnboardingPermissions].
  final Future<void> Function(OnboardingPermissionPlan plan)? requestPermissions;

  /// Overridable for tests. Defaults to `Platform.isAndroid`.
  final bool? isAndroid;

  const VyroOnboardingScreen({
    super.key,
    required this.onFinished,
    this.requestPermissions,
    this.isAndroid,
  });

  /// Replays the welcome from Settings ("Ver bienvenida de nuevo").
  static Future<void> replay(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (ctx) =>
            VyroOnboardingScreen(onFinished: () => Navigator.of(ctx).pop()),
      ),
    );
  }

  @override
  State<VyroOnboardingScreen> createState() => _VyroOnboardingScreenState();
}

class _VyroOnboardingScreenState extends State<VyroOnboardingScreen> {
  static const _lastPage = 2;

  final FocusNode _primaryFocus = FocusNode(debugLabel: 'onboarding-primary');
  int _page = 0;
  bool _finishing = false;

  @override
  void dispose() {
    _primaryFocus.dispose();
    super.dispose();
  }

  bool get _isAndroid => widget.isAndroid ?? Platform.isAndroid;

  OnboardingPermissionPlan get _plan => OnboardingPermissionPlan.forDevice(
    isAndroid: _isAndroid,
    isTv: VyroDevice.isTv,
  );

  void _goTo(int page) {
    setState(() => _page = page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && VyroDevice.usesDirectionalPad) {
        _primaryFocus.requestFocus();
      }
    });
  }

  void _next() {
    if (_finishing) return;
    if (_page < _lastPage) {
      _goTo(_page + 1);
    } else {
      _finish(askPermissions: true);
    }
  }

  void _back() {
    if (_finishing) return;
    if (_page > 0) {
      _goTo(_page - 1);
    } else {
      _finish(askPermissions: false);
    }
  }

  Future<void> _finish({required bool askPermissions}) async {
    if (_finishing) return;
    setState(() => _finishing = true);
    if (askPermissions) {
      final plan = _plan;
      if (!plan.isEmpty) {
        try {
          await (widget.requestPermissions ?? requestOnboardingPermissions)(
            plan,
          );
        } catch (_) {}
      }
    }
    try {
      await SettingsService.instance.setOnboardingDone();
    } catch (_) {}
    if (mounted) widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final isTv = VyroDevice.isTv;
    final desktop = !isTv && VyroDevice.of(context) == VyroFormFactor.desktop;
    final pages = onboardingPages(isTv: isTv, permissions: _plan);
    final data = pages[_page];
    final reduce =
        tokens.reduceAnimations || MediaQuery.disableAnimationsOf(context);
    final scale = isTv ? 1.2 : 1.0;
    final target = isTv ? 56.0 : 52.0;

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: VyroLogo(size: 28, showWordmark: true),
              ),
            ),
            _OnboardingTextButton(
              label: 'Omitir',
              semanticLabel: 'Omitir bienvenida',
              height: isTv ? 56 : 48,
              onTap: () => _finish(askPermissions: false),
            ),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: VyroDimensions.space6),
            child: AnimatedSwitcher(
              duration: reduce ? Duration.zero : VyroMotion.base,
              switchInCurve: VyroMotion.settle,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0.03, 0),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: _PageBody(
                key: ValueKey(_page),
                data: data,
                scale: scale,
              ),
            ),
          ),
        ),
        _ProgressWave(page: _page, total: pages.length, reduce: reduce),
        const SizedBox(height: VyroDimensions.space5),
        Row(
          children: [
            if (_page > 0) ...[
              _OnboardingTextButton(
                label: 'Atrás',
                semanticLabel: 'Volver al paso anterior',
                height: target,
                onTap: _back,
              ),
              const SizedBox(width: VyroDimensions.space3),
            ],
            Expanded(
              child: _OnboardingPrimaryButton(
                focusNode: _primaryFocus,
                autofocus: isTv,
                label: _page == _lastPage ? 'Continuar' : 'Siguiente',
                height: target,
                busy: _finishing,
                onTap: _next,
              ),
            ),
          ],
        ),
      ],
    );

    Widget body = column;
    if (desktop) {
      body = Container(
        padding: const EdgeInsets.all(VyroDimensions.space8),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: VyroDimensions.radiusExtraLarge,
          border: Border.all(color: tokens.border),
        ),
        child: column,
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: tokens.background,
        body: SafeArea(
          child: Padding(
            padding: VyroDevice.tvSafeInsets(context).add(
              EdgeInsets.all(desktop ? VyroDimensions.space6 : VyroDimensions.space5),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: desktop ? 560 : (isTv ? 880 : 640),
                  maxHeight: desktop ? 640 : double.infinity,
                ),
                child: body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageBody extends StatelessWidget {
  final OnboardingPageData data;
  final double scale;

  const _PageBody({super.key, required this.data, required this.scale});

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 56 * scale,
          height: 56 * scale,
          decoration: BoxDecoration(
            color: tokens.primary.withValues(alpha: 0.14),
            borderRadius: VyroDimensions.radiusLarge,
          ),
          child: Icon(data.icon, color: tokens.primary, size: 28 * scale),
        ),
        const SizedBox(height: VyroDimensions.space6),
        Semantics(
          header: true,
          child: Text(
            data.title,
            style: VyroTypography.headingLarge.copyWith(
              color: tokens.textPrimary,
              fontSize: 28 * scale,
            ),
          ),
        ),
        const SizedBox(height: VyroDimensions.space3),
        Text(
          data.body,
          style: VyroTypography.bodyLarge.copyWith(
            color: tokens.textSecondary,
            fontSize: 16 * scale,
            height: 1.45,
          ),
        ),
        for (final point in data.points) ...[
          const SizedBox(height: VyroDimensions.space5),
          Semantics(
            container: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(point.icon, color: tokens.primary, size: 22 * scale),
                const SizedBox(width: VyroDimensions.space3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        point.title,
                        style: VyroTypography.label.copyWith(
                          color: tokens.textPrimary,
                          fontSize: 15 * scale,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        point.body,
                        style: VyroTypography.bodyMedium.copyWith(
                          color: tokens.textSecondary,
                          fontSize: 14 * scale,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Signature page indicator: the VYRO waveform filled up to the current step.
class _ProgressWave extends StatelessWidget {
  final int page;
  final int total;
  final bool reduce;

  const _ProgressWave({
    required this.page,
    required this.total,
    required this.reduce,
  });

  @override
  Widget build(BuildContext context) {
    final target = (page + 1) / total;
    return Semantics(
      label: 'Paso ${page + 1} de $total',
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: target),
          duration: reduce ? Duration.zero : VyroMotion.slow,
          curve: VyroMotion.settle,
          builder: (_, value, _) => VyroWaveform(
            seed: 'vyro-welcome',
            progress: value,
            height: 32,
          ),
        ),
      ),
    );
  }
}

class _OnboardingPrimaryButton extends StatelessWidget {
  final String label;
  final double height;
  final bool busy;
  final bool autofocus;
  final FocusNode focusNode;
  final VoidCallback onTap;

  const _OnboardingPrimaryButton({
    required this.label,
    required this.height,
    required this.busy,
    required this.autofocus,
    required this.focusNode,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return VyroFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      semanticLabel: label,
      borderRadius: 16,
      onTap: busy ? null : onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: height),
        padding: const EdgeInsets.symmetric(
          horizontal: VyroDimensions.space5,
          vertical: VyroDimensions.space3,
        ),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: busy ? tokens.disabled : tokens.primary,
          borderRadius: BorderRadius.circular(16),
        ),
        child: ExcludeSemantics(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: VyroTypography.button.copyWith(
              color: tokens.onPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _OnboardingTextButton extends StatelessWidget {
  final String label;
  final String semanticLabel;
  final double height;
  final VoidCallback onTap;

  const _OnboardingTextButton({
    required this.label,
    required this.semanticLabel,
    required this.height,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    return VyroFocusable(
      semanticLabel: semanticLabel,
      borderRadius: 14,
      focusScale: 1.0,
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: height, minWidth: 64),
        padding: const EdgeInsets.symmetric(horizontal: VyroDimensions.space4),
        alignment: Alignment.center,
        child: ExcludeSemantics(
          child: Text(
            label,
            style: VyroTypography.button.copyWith(color: tokens.textSecondary),
          ),
        ),
      ),
    );
  }
}
