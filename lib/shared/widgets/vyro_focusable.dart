import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';

/// Focus + activation wrapper for anything tappable that is not already a
/// Material button/InkWell: cards, tiles, art, custom controls.
///
/// - Reachable with D-pad / arrow keys / Tab.
/// - Select / Enter / Space activate [onTap]; the context-menu key (and
///   Shift+F10) triggers [onLongPress].
/// - A mint focus ring (and a small lift on TV) appears only for keyboard /
///   remote navigation, never for touch, so phones look unchanged.
/// - Scrolls itself into view when focused.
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
    this.focusScale = 1.03,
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

const double _kRevealMargin = 24;

class _VyroFocusableState extends State<VyroFocusable> {
  bool _highlight = false;

  void _onFocus(bool focused) {
    widget.onFocusChange?.call(focused);
    if (focused && mounted) _reveal();
  }

  /// Scrolls every ancestor scrollable that does not already show this item
  /// with a [_kRevealMargin] of breathing room (so the focus ring and the lift
  /// are never clipped). Items that are comfortably visible do not move the
  /// list, which avoids a recentering jolt on every D-pad step.
  void _reveal() {
    final target = context.findRenderObject();
    if (target is! RenderBox || !target.attached) return;
    final scrollables = <ScrollableState>[];
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        scrollables.add(element.state as ScrollableState);
      }
      return true;
    });
    for (final scrollable in scrollables) {
      final viewport = scrollable.context.findRenderObject();
      if (viewport is! RenderBox || !viewport.attached || !viewport.hasSize) {
        continue;
      }
      final rect = target.localToGlobal(Offset.zero, ancestor: viewport) &
          target.size;
      final horizontal =
          axisDirectionToAxis(scrollable.axisDirection) == Axis.horizontal;
      final start = horizontal ? rect.left : rect.top;
      final end = horizontal ? rect.right : rect.bottom;
      final extent = horizontal ? viewport.size.width : viewport.size.height;
      if (start >= _kRevealMargin && end <= extent - _kRevealMargin) continue;
      scrollable.position.ensureVisible(
        target,
        alignment: 0.5,
        duration: VyroMotion.fast,
        curve: VyroMotion.settle,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final radius = BorderRadius.circular(widget.borderRadius);
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final scale = _highlight ? widget.focusScale : 1.0;
    final duration = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;

    return Semantics(
      button: enabled,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: enabled && widget.canRequestFocus,
        autofocus: widget.autofocus,
        focusNode: widget.focusNode,
        mouseCursor:
            enabled ? SystemMouseCursors.click : MouseCursor.defer,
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
          child: AnimatedScale(
            scale: scale,
            duration: duration,
            curve: VyroMotion.settle,
            child: AnimatedContainer(
              duration: duration,
              curve: VyroMotion.settle,
              foregroundDecoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: _highlight ? tokens.primary : Colors.transparent,
                  width: widget.ringWidth,
                ),
              ),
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
