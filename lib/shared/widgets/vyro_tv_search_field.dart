import 'package:flutter/material.dart';

import 'vyro_focusable.dart';

/// Builds the visual field (a [TextField] using [fieldNode]) for a
/// [VyroTvSearchField]. Call [leave] when the user is done typing (submitted).
typedef VyroTvFieldBuilder =
    Widget Function(
      BuildContext context,
      FocusNode fieldNode,
      VoidCallback leave,
    );

/// TV text entry as a "button that opens the field".
///
/// A bare [TextField] is a focus trap with a remote: it swallows the arrow keys
/// (caret movement) and keeps primary focus after the system keyboard is
/// dismissed with Back. This wrapper keeps the *button* in the D-pad focus
/// order and only moves focus into the field when the user presses Select:
///
/// - Select / Enter on the button focuses the field and shows the keyboard
///   (Select while already typing re-opens a dismissed keyboard).
/// - Back, Escape, "Done"/submit, a dismissed keyboard, or Up/Down (and
///   Left/Right at the ends of the text, see `VyroTvTextGuard`) hand focus
///   back to the button, optionally continuing in a direction.
class VyroTvSearchField extends StatefulWidget {
  const VyroTvSearchField({
    super.key,
    required this.builder,
    required this.semanticLabel,
    this.borderRadius = 28,
  });

  final VyroTvFieldBuilder builder;
  final String semanticLabel;
  final double borderRadius;

  @override
  State<VyroTvSearchField> createState() => VyroTvSearchFieldState();
}

class VyroTvSearchFieldState extends State<VyroTvSearchField>
    with WidgetsBindingObserver {
  final FocusNode _button = FocusNode(debugLabel: 'vyro-tv-search-button');
  final FocusNode _field = FocusNode(debugLabel: 'vyro-tv-search-field');
  bool _editing = false;
  double _lastInset = 0;

  /// Focus node of the button that opens the field.
  FocusNode get buttonNode => _button;

  /// Whether the text field currently owns focus.
  bool get isEditing => _editing && _field.hasFocus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _button.dispose();
    _field.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final inset = View.of(context).viewInsets.bottom;
    final hidden = _lastInset > 0 && inset == 0;
    _lastInset = inset;
    // The system keyboard was dismissed (Back handled by the IME): the field
    // would keep focus and swallow the D-pad, so hand it back to the button.
    if (hidden && _field.hasFocus) leave();
  }

  /// Focuses the text field and shows the keyboard.
  void edit() {
    if (!mounted) return;
    if (_editing && _field.hasFocus) {
      // Already typing: Select re-opens a dismissed keyboard.
      _field.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.requestKeyboard();
      return;
    }
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing) _field.requestFocus();
    });
  }

  /// Returns focus to the button, optionally continuing in [direction].
  void leave({TraversalDirection? direction}) {
    if (!mounted) return;
    final hadFocus = _field.hasFocus;
    if (_editing) setState(() => _editing = false);
    if (!hadFocus) return;
    _button.requestFocus();
    if (direction != null) _button.focusInDirection(direction);
  }

  @override
  Widget build(BuildContext context) {
    return VyroFocusable(
      focusNode: _button,
      onTap: edit,
      borderRadius: widget.borderRadius,
      focusScale: 1.0,
      semanticLabel: widget.semanticLabel,
      child: ExcludeFocus(
        excluding: !_editing,
        child: widget.builder(context, _field, leave),
      ),
    );
  }
}
