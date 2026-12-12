import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/vyro_colors.dart';
import 'vyro_focus_reveal.dart';
import 'vyro_focus_ring.dart';

/// Focus + activation wrapper for anything tappable that is not already a
/// Material button/InkWell: cards, tiles, art, custom controls.
///
/// - Reachable with D-pad / arrow keys / Tab.
/// - Select / Enter / Space activate [onTap]; the context-menu key (and
///   Shift+F10) triggers [onLongPress].
/// - The shared double ring (ice + obsidian, see [VyroFocusStyle]) with a
///   small lift and shadow appears only for keyboard / remote navigation,
///   never for touch, so phones look unchanged.
/// - Scrolls itself into view when focused ([vyroRevealFocused]).
class VyroFocusable extends StatefulWidget {
  const VyroFocusable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.autofocus = false,
    this.focusNode,
    this.borderRadius = 14,
    this.focusScale = VyroFocusStyle.scale,
    this.ringWidth = 3,
    this.semanticLabel,
    this.canRequestFocus = true,
    this.onFocusChange,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final bool autofocus;
  final FocusNode? focusNode;
  final double borderRadius;

  /// Scale applied while focused. Use 1.0 to disable the lift.
  final double focusScale;
  final double ringWidth;
  final String? semanticLabel;
  final bool canRequestFocus;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<VyroFocusable> createState() => _VyroFocusableState();
}

class _VyroFocusableState extends State<VyroFocusable> {
  bool _highlight = false;

  void _onFocus(bool focused) {
    widget.onFocusChange?.call(focused);
    if (!focused || !mounted) return;
    vyroRevealFocused(
      context,
      animate: !VyroThemeTokens.of(context).reduceAnimations,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final enabled = widget.onTap != null || widget.onLongPress != null;

    return Semantics(
      button: enabled,
      label: widget.semanticLabel,
      child: VyroFocusHighlight(
        focused: _highlight,
        child: FocusableActionDetector(
          enabled: enabled && widget.canRequestFocus,
          autofocus: widget.autofocus,
          focusNode: widget.focusNode,
          mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          onShowFocusHighlight: (value) => setState(() => _highlight = value),
          onFocusChange: _onFocus,
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.contextMenu):
                _VyroSecondaryIntent(),
            SingleActivator(LogicalKeyboardKey.f10, shift: true):
                _VyroSecondaryIntent(),
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onTap?.call();
                return null;
              },
            ),
            _VyroSecondaryIntent: CallbackAction<_VyroSecondaryIntent>(
              onInvoke: (_) {
                (widget.onLongPress ?? widget.onSecondaryTap)?.call();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onSecondaryTap: widget.onSecondaryTap,
            child: VyroFocusRing(
              focused: _highlight,
              radius: widget.borderRadius,
              scale: widget.focusScale,
              ringWidth: widget.ringWidth,
              reduceMotion: tokens.reduceAnimations,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _VyroSecondaryIntent extends Intent {
  const _VyroSecondaryIntent();
}
