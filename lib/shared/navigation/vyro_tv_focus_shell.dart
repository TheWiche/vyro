import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Lays out the TV shell (rail | content, now-bar below) and owns its D-pad
/// focus map.
///
/// Each region is its own [FocusScopeNode], so arrow navigation inside a
/// region is geometric and stays inside it, and each region remembers its last
/// focused element. Crossing regions is explicit:
///
/// ```
///   +--------+  Right   +-------------------+
///   |  rail  | -------> |  content          |
///   | (item  | <------- |  (last focused /  |
///   | of the |   Left   |   first item)     |
///   | current|          +-------------------+
///   | tab)   |    Down |  ^ Up
///   +--------+         v  |
///   +-----------------------------------+
///   |  now bar (art, prev, play, next,  |
///   |  waveform, queue)                 |
///   +-----------------------------------+
/// ```
///
/// Modal routes (dialogs, sheets, pushed screens) bring their own scope, so
/// they trap focus while open and Flutter restores the previous focus when they
/// close.
class VyroTvFocusShell extends StatefulWidget {
  const VyroTvFocusShell({
    super.key,
    required this.currentIndex,
    required this.destinationCount,
    required this.railBuilder,
    required this.content,
    required this.nowBar,
    this.gap = 24,
  });

  final int currentIndex;

  /// Number of rail destinations (the "Ajustes" entry comes after them).
  final int destinationCount;

  /// Builds the rail with one [FocusNode] per item (destinations, then Ajustes).
  final Widget Function(BuildContext context, List<FocusNode> itemNodes)
  railBuilder;
  final Widget content;
  final Widget nowBar;
  final double gap;

  @override
  State<VyroTvFocusShell> createState() => VyroTvFocusShellState();
}

class VyroTvFocusShellState extends State<VyroTvFocusShell> {
  final FocusScopeNode _rail = FocusScopeNode(debugLabel: 'tv-rail');
  final FocusScopeNode _content = FocusScopeNode(debugLabel: 'tv-content');
  final FocusScopeNode _bar = FocusScopeNode(debugLabel: 'tv-nowbar');
  late final List<FocusNode> _railNodes = [
    for (var i = 0; i <= widget.destinationCount; i++)
      FocusNode(debugLabel: 'tv-rail-item-$i'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => ensureInitialFocus());
  }

  @override
  void dispose() {
    _rail.dispose();
    _content.dispose();
    _bar.dispose();
    for (final n in _railNodes) {
      n.dispose();
    }
    super.dispose();
  }

  bool _within(FocusNode? node, FocusScopeNode scope) =>
      node != null && (node == scope || node.ancestors.contains(scope));

  /// Whether the primary focus is inside one of the three shell regions.
  bool get hasRegionFocus {
    final p = FocusManager.instance.primaryFocus;
    return _within(p, _rail) || _within(p, _content) || _within(p, _bar);
  }

  /// Lands focus on the first content item, else on the current rail item.
  /// Never leaves the shell with nothing focused. Does not steal focus from a
  /// modal route that sits on top of the shell.
  void ensureInitialFocus() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    if (hasRegionFocus) return;
    if (!focusContent()) focusRail();
  }

  /// Focuses the rail item of the current destination.
  bool focusRail() {
    final i = widget.currentIndex.clamp(0, widget.destinationCount - 1);
    final node = _railNodes[i];
    if (!node.canRequestFocus) return false;
    node.requestFocus();
    return true;
  }

  /// Focuses the last focused content item (or the first one).
  bool focusContent() => _enter(_content);

  /// Focuses the now-playing bar (only when it has focusable controls).
  bool focusNowBar() => _enter(_bar);

  bool _enter(FocusScopeNode scope) {
    final remembered = scope.focusedChild;
    if (remembered != null && remembered.canRequestFocus) {
      remembered.requestFocus();
      return true;
    }
    final first = FocusTraversalGroup.of(
      context,
    ).findFirstFocus(scope, ignoreCurrentFocus: true);
    if (first == null || first == scope || !first.canRequestFocus) return false;
    first.requestFocus();
    return true;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final TraversalDirection dir;
    if (key == LogicalKeyboardKey.arrowUp) {
      dir = TraversalDirection.up;
    } else if (key == LogicalKeyboardKey.arrowDown) {
      dir = TraversalDirection.down;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      dir = TraversalDirection.left;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      dir = TraversalDirection.right;
    } else {
      return KeyEventResult.ignored;
    }
    final p = FocusManager.instance.primaryFocus;
    if (p == null) return KeyEventResult.ignored;
    // Inside a text field the arrows belong to the caret; leaving the field is
    // decided by VyroTvTextGuard.
    if (p.context?.findAncestorStateOfType<EditableTextState>() != null) {
      return KeyEventResult.ignored;
    }

    if (_within(p, _rail)) {
      switch (dir) {
        case TraversalDirection.right:
          if (!focusContent()) focusNowBar();
        case TraversalDirection.down:
          if (!p.focusInDirection(dir)) focusNowBar();
        case TraversalDirection.up:
          p.focusInDirection(dir);
        case TraversalDirection.left:
          break;
      }
      return KeyEventResult.handled;
    }
    if (_within(p, _content)) {
      if (p.focusInDirection(dir)) return KeyEventResult.handled;
      switch (dir) {
        case TraversalDirection.left:
          focusRail();
        case TraversalDirection.down:
          focusNowBar();
        case TraversalDirection.up:
        case TraversalDirection.right:
          break;
      }
      return KeyEventResult.handled;
    }
    if (_within(p, _bar)) {
      if (p.focusInDirection(dir)) return KeyEventResult.handled;
      if (dir == TraversalDirection.up) {
        if (!focusContent()) focusRail();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                FocusScope(
                  node: _rail,
                  child: widget.railBuilder(context, _railNodes),
                ),
                SizedBox(width: widget.gap),
                Expanded(
                  child: FocusScope(node: _content, child: widget.content),
                ),
              ],
            ),
          ),
          FocusScope(node: _bar, child: widget.nowBar),
        ],
      ),
    );
  }
}

/// Gives a pushed TV screen an initial focus target: after the first frame, if
/// nothing inside the current route is focused yet, the first focusable
/// descendant of [child] receives focus (so D-pad users never start on nothing).
class VyroTvInitialFocus extends StatefulWidget {
  const VyroTvInitialFocus({super.key, required this.child});

  final Widget child;

  @override
  State<VyroTvInitialFocus> createState() => _VyroTvInitialFocusState();
}

class _VyroTvInitialFocusState extends State<VyroTvInitialFocus> {
  final FocusNode _marker = FocusNode(
    debugLabel: 'tv-initial-focus',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _marker.hasFocus) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
      final primary = FocusManager.instance.primaryFocus;
      final routeScope = FocusScope.of(context);
      if (primary != null &&
          primary != routeScope &&
          primary.ancestors.contains(routeScope) &&
          primary.canRequestFocus) {
        return;
      }
      for (final node in _marker.traversalDescendants) {
        if (node.canRequestFocus) {
          node.requestFocus();
          return;
        }
      }
    });
  }

  @override
  void dispose() {
    _marker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _marker,
    skipTraversal: true,
    canRequestFocus: false,
    child: widget.child,
  );
}
