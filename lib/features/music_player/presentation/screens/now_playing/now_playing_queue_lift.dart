import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../bloc/music_player_cubit.dart';

/// TV "pick up and drop" queue reordering.
///
/// Select on a row lifts it, Up/Down move it one position at a time (through
/// [MusicPlayerCubit.reorderQueue]), Select drops it where it is and Back /
/// Escape cancels and restores the original position. While a row is lifted
/// the [liftNode] owns keyboard focus so the D-pad can never escape the list.
class VyroQueueLiftController extends ChangeNotifier {
  VyroQueueLiftController({required this.cubit});

  final MusicPlayerCubit cubit;

  /// Focus owner while a row is lifted (consumes Up/Down/Select/Back).
  final FocusNode liftNode = FocusNode(
    debugLabel: 'queue-lift',
    skipTraversal: true,
  );

  final Map<int, FocusNode> _rowNodes = {};
  int? _lifted;
  int? _origin;

  static int _activeCount = 0;

  /// True while any queue row is lifted (global Escape must not close the
  /// player in that case).
  static bool get anyLifted => _activeCount > 0;

  bool get isLifted => _lifted != null;
  int? get liftedIndex => _lifted;

  /// Focus node for the row at [index], used to hand focus back after a drop.
  FocusNode rowNode(int index) => _rowNodes.putIfAbsent(
    index,
    () => FocusNode(debugLabel: 'queue-row-$index'),
  );

  void lift(int index) {
    if (isLifted) return;
    if (index < 0 || index >= cubit.state.queue.length) return;
    _lifted = index;
    _origin = index;
    _activeCount++;
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isLifted) liftNode.requestFocus();
    });
  }

  /// Select on a row: lifts it, or drops it if something is already lifted.
  void toggle(int index) {
    if (isLifted) {
      drop();
    } else {
      lift(index);
    }
  }

  /// Moves the lifted row one position ([delta] = -1 up, +1 down).
  void moveBy(int delta) {
    final from = _lifted;
    if (from == null) return;
    final target = from + delta;
    if (target < 0 || target >= cubit.state.queue.length) return;
    unawaited(cubit.reorderQueue(from, target));
    _lifted = target;
    notifyListeners();
  }

  void drop() {
    final at = _lifted;
    if (at == null) return;
    _release();
    _restoreFocus(at);
  }

  void cancel() {
    final at = _lifted;
    final origin = _origin;
    if (at == null || origin == null) return;
    if (at != origin && origin < cubit.state.queue.length) {
      unawaited(cubit.reorderQueue(at, origin));
    }
    _release();
    _restoreFocus(origin);
  }

  void _release() {
    _lifted = null;
    _origin = null;
    if (_activeCount > 0) _activeCount--;
    notifyListeners();
  }

  void _restoreFocus(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final node = _rowNodes[index];
      if (node != null && node.context != null && node.canRequestFocus) {
        node.requestFocus();
      }
    });
  }

  KeyEventResult handleKey(FocusNode node, KeyEvent event) {
    if (!isLifted) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final isDown = event is KeyDownEvent;
    final isDownOrRepeat = isDown || event is KeyRepeatEvent;

    if (key == LogicalKeyboardKey.goBack || key == LogicalKeyboardKey.escape) {
      if (isDown) cancel();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (isDownOrRepeat) moveBy(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (isDownOrRepeat) moveBy(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA) {
      if (isDown) drop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    if (isLifted && _activeCount > 0) _activeCount--;
    _lifted = null;
    liftNode.dispose();
    for (final node in _rowNodes.values) {
      node.dispose();
    }
    _rowNodes.clear();
    super.dispose();
  }
}

/// Wires a [VyroQueueLiftController] into a queue list: rebuilds on lift
/// changes, owns the key handler while lifted and turns the system Back into
/// "cancel move" instead of closing the screen / sheet.
class VyroQueueLiftScope extends StatelessWidget {
  const VyroQueueLiftScope({
    super.key,
    required this.controller,
    required this.builder,
  });

  final VyroQueueLiftController controller;
  final Widget Function(BuildContext context, VyroQueueLiftController lift)
  builder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => PopScope(
        canPop: !controller.isLifted,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) controller.cancel();
        },
        child: Focus(
          focusNode: controller.liftNode,
          onKeyEvent: controller.handleKey,
          child: builder(context, controller),
        ),
      ),
    );
  }
}

/// Hint shown above the queue while a row is lifted.
class VyroQueueLiftHint extends StatelessWidget {
  const VyroQueueLiftHint({super.key, required this.tokens});

  final VyroThemeTokens tokens;

  static const text =
      'Sube o baja la canción · Aceptar para soltar · Atrás para cancelar';

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 4, 0, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.swap_vert_rounded, size: 20, color: tokens.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: VyroTypography.bodySmall.copyWith(
                fontSize: 14,
                color: tokens.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps the lifted row on screen while it travels through a long queue.
class VyroQueueLiftVisible extends StatefulWidget {
  const VyroQueueLiftVisible({
    super.key,
    required this.lifted,
    required this.child,
  });

  final bool lifted;
  final Widget child;

  @override
  State<VyroQueueLiftVisible> createState() => _VyroQueueLiftVisibleState();
}

class _VyroQueueLiftVisibleState extends State<VyroQueueLiftVisible> {
  @override
  void initState() {
    super.initState();
    _scheduleReveal();
  }

  @override
  void didUpdateWidget(VyroQueueLiftVisible oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lifted && !oldWidget.lifted) _scheduleReveal();
  }

  void _scheduleReveal() {
    if (!widget.lifted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.lifted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: VyroMotion.fast,
        curve: VyroMotion.settle,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
