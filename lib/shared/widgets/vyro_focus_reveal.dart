import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/theme/vyro_motion.dart';

/// TV overscan-safe breathing room kept around a focused item.
const double kVyroRevealMargin = 48;

/// Scroll offsets this reveal is still animating towards, per position. Rapid
/// D-pad repeats compare against the destination (not the half-way pixels), so
/// the list scrolls monotonically instead of oscillating.
final Expando<double> _pendingOffset = Expando<double>('vyro-reveal');

/// Scrolls every ancestor scrollable (nearest first) just enough to show
/// [context]'s render box with [margin] of context around it.
///
/// Unlike `ScrollPosition.ensureVisible(target)` called on an outer position,
/// each scrollable is revealed against ITS OWN viewport: after the nearest one
/// is handled, the next one reveals the nested scrollable's box. That is what
/// keeps focus visible inside horizontal shelves nested in a vertical feed or
/// a queue list nested in a scrolling panel.
///
/// Items that already sit comfortably inside a viewport do not move it.
void vyroRevealFocused(
  BuildContext context, {
  double margin = kVyroRevealMargin,
  bool animate = true,
}) {
  if (!context.mounted) return;
  final target = context.findRenderObject();
  if (target is! RenderBox || !target.attached) return;
  if (!target.hasSize) {
    // Focused in the same frame it was built: lay out first, then reveal.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      final box = context.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        vyroRevealFocused(context, margin: margin, animate: animate);
      }
    });
    return;
  }

  RenderBox current = target;
  var scrollable = Scrollable.maybeOf(context);
  var currentMargin = margin;
  while (scrollable != null) {
    _revealIn(scrollable, current, currentMargin, animate);
    final box = scrollable.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) break;
    current = box;
    // Outer scrollables reveal the whole nested list; leave room for the
    // section title that sits above it.
    currentMargin = margin + 24;
    scrollable = Scrollable.maybeOf(scrollable.context);
  }
}

void _revealIn(
  ScrollableState scrollable,
  RenderBox current,
  double margin,
  bool animate,
) {
  final position = scrollable.position;
  if (!position.hasPixels || !position.hasContentDimensions) return;
  final viewport = RenderAbstractViewport.maybeOf(current);
  if (viewport == null) return;

  final horizontal =
      axisDirectionToAxis(scrollable.axisDirection) == Axis.horizontal;
  final extent = position.viewportDimension;
  final size = horizontal ? current.size.width : current.size.height;

  double? destination;
  if (size >= extent) {
    // Larger than the viewport: show its middle.
    destination = viewport.getOffsetToReveal(current, 0.5).offset;
  } else {
    final m = math.min(margin, (extent - size) / 2);
    final bounds = Offset.zero & current.size;
    final padded = horizontal
        ? Rect.fromLTRB(
            bounds.left - m,
            bounds.top,
            bounds.right + m,
            bounds.bottom,
          )
        : Rect.fromLTRB(
            bounds.left,
            bounds.top - m,
            bounds.right,
            bounds.bottom + m,
          );
    final a = viewport.getOffsetToReveal(current, 0.0, rect: padded).offset;
    final b = viewport.getOffsetToReveal(current, 1.0, rect: padded).offset;
    final lo = math.min(a, b);
    final hi = math.max(a, b);
    final from = position.isScrollingNotifier.value
        ? (_pendingOffset[position] ?? position.pixels)
        : position.pixels;
    if (from < lo) {
      destination = lo;
    } else if (from > hi) {
      destination = hi;
    }
  }
  if (destination == null) return;

  destination = destination.clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  if ((destination - position.pixels).abs() < 0.5) return;

  final far = (destination - position.pixels).abs() > extent * 1.5;
  if (!animate || far) {
    _pendingOffset[position] = null;
    position.jumpTo(destination);
    return;
  }
  final goal = destination;
  _pendingOffset[position] = goal;
  // animateTo replaces any running animation: never two at once.
  position
      .animateTo(goal, duration: VyroMotion.fast, curve: VyroMotion.settle)
      .whenComplete(() {
        if (_pendingOffset[position] == goal) _pendingOffset[position] = null;
      });
}
