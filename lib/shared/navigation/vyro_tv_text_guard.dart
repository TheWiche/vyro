import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/vyro_device.dart';
import '../widgets/vyro_tv_search_field.dart';

/// Keeps D-pad users from getting trapped inside a text field (TV only).
///
/// A focused [EditableText] consumes the arrow keys to move its caret, and it
/// keeps primary focus after the system keyboard is dismissed with Back. This
/// is installed once as an *early* key handler (it runs before the focus tree),
/// so every text field in the app is covered, not just the search pill:
///
/// - Up / Down leave a single-line field in that direction.
/// - Left / Right leave it only when the caret cannot move any further that
///   way (empty text, or caret at the start / end), otherwise they move it.
/// - Back / Escape leave the field (without exiting or popping anything).
///
/// "Leaving" hands focus to the owning [VyroTvSearchField] button when there is
/// one, otherwise traverses from the field in the pressed direction.
class VyroTvTextGuard {
  VyroTvTextGuard._();

  static int _installs = 0;

  /// Installs the handler (idempotent, reference counted). No-op off TV.
  static void install() {
    if (!VyroDevice.isTv) return;
    if (_installs++ == 0) {
      FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    }
  }

  static void uninstall() {
    if (_installs == 0) return;
    if (--_installs == 0) {
      FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    }
  }

  /// True when the primary focus sits inside a text field.
  static bool get isEditingText =>
      _editable(FocusManager.instance.primaryFocus) != null;

  /// Leaves the focused text field (Back semantics). Returns true if one was
  /// focused and focus was moved away from it.
  static bool leaveFocusedField() {
    final node = FocusManager.instance.primaryFocus;
    if (_editable(node) == null) return false;
    _leave(node!, null);
    return true;
  }

  static EditableTextState? _editable(FocusNode? node) =>
      node?.context?.findAncestorStateOfType<EditableTextState>();

  static TraversalDirection? _direction(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowUp) return TraversalDirection.up;
    if (key == LogicalKeyboardKey.arrowDown) return TraversalDirection.down;
    if (key == LogicalKeyboardKey.arrowLeft) return TraversalDirection.left;
    if (key == LogicalKeyboardKey.arrowRight) return TraversalDirection.right;
    return null;
  }

  static KeyEventResult _onKey(KeyEvent event) {
    if (!VyroDevice.isTv || event is KeyUpEvent) return KeyEventResult.ignored;
    final node = FocusManager.instance.primaryFocus;
    final editable = _editable(node);
    if (editable == null) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.goBack || key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) _leave(node!, null);
      return KeyEventResult.handled;
    }

    final dir = _direction(key);
    if (dir == null) return KeyEventResult.ignored;

    final value = editable.widget.controller.value;
    final sel = value.selection;
    final bool leaves;
    switch (dir) {
      case TraversalDirection.up:
      case TraversalDirection.down:
        leaves = editable.widget.maxLines == 1;
      case TraversalDirection.left:
        leaves = !sel.isValid || (sel.isCollapsed && sel.baseOffset <= 0);
      case TraversalDirection.right:
        leaves =
            !sel.isValid ||
            (sel.isCollapsed && sel.extentOffset >= value.text.length);
    }
    if (!leaves) return KeyEventResult.ignored;
    _leave(node!, dir);
    return KeyEventResult.handled;
  }

  static void _leave(FocusNode node, TraversalDirection? dir) {
    final search = node.context
        ?.findAncestorStateOfType<VyroTvSearchFieldState>();
    if (search != null) {
      search.leave(direction: dir);
      return;
    }
    if (dir != null) {
      node.focusInDirection(dir);
    } else {
      node.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    }
  }
}
