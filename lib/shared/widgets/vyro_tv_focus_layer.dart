import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'vyro_focus_reveal.dart';
import 'vyro_focus_ring.dart';

/// TV app-level focus layer (wrap the Navigator with it).
///
/// 1. Safety net for the cursor: any focused control that does not draw its own
///    ring (plain Material buttons, icon buttons, switches, list tiles, popup
///    entries, dialog actions...) gets the shared double ring from here, so on
///    TV EVERY focus target shows where the cursor is. Controls built on
///    `VyroFocusable` / `VyroTvFocusRing` keep their own (animated, lifting)
///    treatment and are skipped here.
/// 2. D-pad traversal reveals the focused item with [vyroRevealFocused] (a
///    margin, one animation, correct for nested scrollables) instead of
///    Flutter's zero-margin jump.
class VyroTvFocusLayer extends StatefulWidget {
  const VyroTvFocusLayer({super.key, required this.child});

  final Widget child;

  @visibleForTesting
  static const paintKey = ValueKey<String>('vyro-tv-focus-layer-paint');

  @override
  State<VyroTvFocusLayer> createState() => _VyroTvFocusLayerState();
}

class _VyroTvFocusLayerState extends State<VyroTvFocusLayer> {
  final _repaint = _Repaint();
  Rect? _rect;
  double _radius = 14;
  bool _looping = false;
  int _framesLeft = 0;

  static final _policy = ReadingOrderTraversalPolicy(
    requestFocusCallback:
        (
          node, {
          ScrollPositionAlignmentPolicy? alignmentPolicy,
          double? alignment,
          Duration? duration,
          Curve? curve,
        }) {
          node.requestFocus();
          final context = node.context;
          if (context != null) vyroRevealFocused(context);
        },
  );

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_kick);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_kick);
    _repaint.dispose();
    super.dispose();
  }

  /// Where the layer currently draws its ring (null: none). Tests only.
  @visibleForTesting
  Rect? get debugRingRect => _rect;

  /// Tracks the focused control for the next ~40 frames (scroll animations
  /// move it), then goes idle: no per-frame work while nothing changes.
  void _kick() {
    _framesLeft = 40;
    if (_looping) return;
    _looping = true;
    _schedule();
  }

  void _schedule() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measure();
      if (--_framesLeft > 0) {
        SchedulerBinding.instance.scheduleFrame();
        _schedule();
      } else {
        _looping = false;
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _measure() {
    Rect? next;
    var radius = 14.0;
    final primary = FocusManager.instance.primaryFocus;
    final host = context.findRenderObject();
    if (primary != null &&
        primary is! FocusScopeNode &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional &&
        host is RenderBox &&
        host.attached &&
        host.hasSize) {
      final ctx = primary.context;
      final box = ctx?.findRenderObject();
      final skip =
          ctx == null ||
          VyroFocusHighlight.owns(ctx) ||
          ctx.findAncestorStateOfType<EditableTextState>() != null ||
          ctx.findAncestorWidgetOfExactType<EditableText>() != null;
      if (!skip && box is RenderBox && box.attached && box.hasSize) {
        final global = box.localToGlobal(Offset.zero) & box.size;
        final local = Rect.fromPoints(
          host.globalToLocal(global.topLeft),
          host.globalToLocal(global.bottomRight),
        );
        final huge =
            local.width * local.height >
            host.size.width * host.size.height * 0.6;
        if (!huge && local.width > 4 && local.height > 4) {
          next = local;
          final short = math.min(local.width, local.height);
          final squareish = (local.width / local.height - 1).abs() < 0.2;
          radius = squareish && short <= 72
              ? short / 2
              : math.min(14, short / 2);
        }
      }
    }
    if (next != _rect || radius != _radius) {
      _rect = next;
      _radius = radius;
      _repaint.ping();
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        if (_rect != null) _kick();
        return false;
      },
      child: FocusTraversalGroup(
        policy: _policy,
        child: CustomPaint(
          key: VyroTvFocusLayer.paintKey,
          foregroundPainter: _LayerPainter(this, _repaint),
          child: widget.child,
        ),
      ),
    );
  }
}

class _Repaint extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _LayerPainter extends CustomPainter {
  _LayerPainter(this.state, Listenable repaint) : super(repaint: repaint);

  final _VyroTvFocusLayerState state;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = state._rect;
    if (rect == null) return;
    // Draw just outside the control so its own content stays untouched.
    final grow = VyroFocusStyle.thickness(VyroFocusStyle.ringWidth);
    final outer = rect.inflate(grow);
    canvas.save();
    canvas.translate(outer.left, outer.top);
    VyroFocusRingPainter(
      t: 1,
      radius: state._radius + grow,
    ).paint(canvas, outer.size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LayerPainter old) => true;
}
