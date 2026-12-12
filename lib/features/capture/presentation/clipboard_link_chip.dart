import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/platform/vyro_device.dart';
import '../../../core/theme/vyro_colors.dart';
import '../../../core/theme/vyro_motion.dart';
import '../../../core/theme/vyro_typography.dart';
import '../domain/clipboard_link_watcher.dart';

/// Watches the clipboard (on mount, on app resume and whenever [recheck] flips
/// to true) and offers a small, dismissible "Enlace copiado" chip with a
/// "Guardar" action. Place it inside a [Stack] via `Positioned.fill`.
///
/// Never runs on TV, never polls, and swallows every clipboard failure.
class ClipboardLinkChipHost extends StatefulWidget {
  const ClipboardLinkChipHost({
    super.key,
    required this.onSave,
    this.recheck = false,
    this.alignment = Alignment.bottomCenter,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 96),
    this.watcher,
    this.autoHide = const Duration(seconds: 12),
    this.resumeDelay = const Duration(milliseconds: 350),
  });

  /// Opens the normal save flow with the offered link.
  final ValueChanged<String> onSave;

  /// Re-reads the clipboard each time this turns true (Guardar screen shown).
  final bool recheck;
  final Alignment alignment;
  final EdgeInsets padding;
  final ClipboardLinkWatcher? watcher;
  final Duration autoHide;

  /// Android only lets the focused app read the clipboard; wait for focus.
  final Duration resumeDelay;

  @override
  State<ClipboardLinkChipHost> createState() => ClipboardLinkChipHostState();
}

class ClipboardLinkChipHostState extends State<ClipboardLinkChipHost>
    with WidgetsBindingObserver {
  late final ClipboardLinkWatcher _watcher =
      widget.watcher ?? ClipboardLinkWatcher();
  String? _url;
  Timer? _hideTimer;
  Timer? _resumeTimer;

  bool get _enabled => !VyroDevice.isTv;

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didUpdateWidget(covariant ClipboardLinkChipHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_enabled && widget.recheck && !oldWidget.recheck) _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_enabled || state != AppLifecycleState.resumed) return;
    _resumeTimer?.cancel();
    _resumeTimer = Timer(widget.resumeDelay, _check);
  }

  Future<void> _check() async {
    if (!mounted || !_enabled) return;
    final url = await _watcher.check();
    if (!mounted || url == null) return;
    // A previous, still-visible link is replaced: it counts as handled.
    final previous = _url;
    if (previous != null && previous != url) _watcher.markHandled(previous);
    setState(() => _url = url);
    _hideTimer?.cancel();
    _hideTimer = Timer(widget.autoHide, _dismiss);
  }

  void _dismiss() {
    final url = _url;
    _hideTimer?.cancel();
    if (url == null || !mounted) return;
    _watcher.markHandled(url);
    setState(() => _url = null);
  }

  void _save() {
    final url = _url;
    if (url == null) return;
    _dismiss();
    widget.onSave(url);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _resumeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final url = _enabled && !keyboardOpen ? _url : null;
    final duration = tokens.reduceAnimations ? Duration.zero : VyroMotion.base;

    return Align(
      alignment: widget.alignment,
      child: Padding(
        padding: widget.padding,
        child: AnimatedSwitcher(
          duration: duration,
          reverseDuration: tokens.reduceAnimations
              ? Duration.zero
              : VyroMotion.fast,
          switchInCurve: VyroMotion.settle,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.25),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: url == null
              ? const SizedBox.shrink(key: ValueKey<String>('no-link'))
              : ClipboardLinkChip(
                  key: ValueKey<String>(url),
                  label: LinkTextParser.displayLabel(url),
                  tokens: tokens,
                  onSave: _save,
                  onDismiss: _dismiss,
                ),
        ),
      ),
    );
  }
}

/// The visual chip: "Enlace copiado · youtube.com/watch…  [Guardar] [x]".
class ClipboardLinkChip extends StatelessWidget {
  const ClipboardLinkChip({
    super.key,
    required this.label,
    required this.tokens,
    required this.onSave,
    required this.onDismiss,
  });

  final String label;
  final VyroThemeTokens tokens;
  final VoidCallback onSave;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Semantics(
        container: true,
        liveRegion: true,
        label: 'Enlace copiado: $label',
        child: Material(
          color: tokens.elevated,
          elevation: 6,
          shadowColor: Colors.black54,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: tokens.primary.withValues(alpha: 0.45)),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.link_rounded,
                    size: 20,
                    color: tokens.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Enlace copiado · $label',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: VyroTypography.bodySmall.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onSave,
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.primary,
                    minimumSize: const Size(64, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  child: Text(
                    'Guardar',
                    style: VyroTypography.label.copyWith(
                      color: tokens.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onDismiss,
                  tooltip: 'Descartar enlace copiado',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
