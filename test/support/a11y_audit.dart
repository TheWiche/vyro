import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Collects EVERY tappable semantics node that is smaller than [minSize] or has
/// no label (Flutter's built-in guidelines stop at the first failure), with the
/// widget creator chain so the culprit is easy to find.
///
/// [edgeInsets] shrinks the area considered "the viewport": on TV the content
/// lives inside overscan-safe margins, so an item cut by that edge is a
/// partially scrolled item, not an undersized one.
List<String> auditTappables(
  WidgetTester tester, {
  double minSize = 48,
  EdgeInsets edgeInsets = EdgeInsets.zero,
}) {
  final owner = tester.binding.renderViews.first.owner!.semanticsOwner!;
  final root = owner.rootSemanticsNode!;
  final out = <String>[];

  void visit(SemanticsNode node, Matrix4 parent) {
    final transform = node.transform == null
        ? parent
        : (parent.clone()..multiply(node.transform!));
    final data = node.getSemanticsData();
    final hidden =
        data.flagsCollection.isHidden || node.isMergedIntoParent && false;
    final tappable =
        data.hasAction(SemanticsAction.tap) ||
        data.hasAction(SemanticsAction.longPress);
    if (tappable && !hidden) {
      final rect = MatrixUtils.transformRect(transform, node.rect);
      final view = tester.view.physicalSize / tester.view.devicePixelRatio;
      // Items scrolled partly off-screen are clipped, not undersized.
      final clipped =
          rect.left <= edgeInsets.left + 0.5 ||
          rect.top <= edgeInsets.top + 0.5 ||
          rect.right >= view.width - edgeInsets.right - 0.5 ||
          rect.bottom >= view.height - edgeInsets.bottom - 0.5;
      if (clipped) {
        node.visitChildren((c) {
          visit(c, transform);
          return true;
        });
        return;
      }
      final label = '${data.label}${data.value}${data.tooltip}'.trim();
      final problems = <String>[];
      if (label.isEmpty) problems.add('no label');
      if (rect.width < minSize - 0.5 || rect.height < minSize - 0.5) {
        problems.add(
          'size ${rect.width.toStringAsFixed(0)}x${rect.height.toStringAsFixed(0)}',
        );
      }
      if (problems.isNotEmpty) {
        out.add(
          '${problems.join(', ')} "${label.isEmpty ? '-' : label.replaceAll('\n', ' ')}" at (${rect.left.toStringAsFixed(0)},${rect.top.toStringAsFixed(0)}) @ ${_creator(tester, rect.center)}',
        );
      }
    }
    node.visitChildren((c) {
      visit(c, transform);
      return true;
    });
  }

  visit(root, Matrix4.identity());
  return out;
}

String _creator(WidgetTester tester, Offset point) {
  final result = HitTestResult();
  tester.binding.hitTestInView(result, point, tester.view.viewId);
  final parts = <String>[];
  for (final entry in result.path) {
    final target = entry.target;
    if (target is RenderObject) {
      final creator = target.debugCreator;
      if (creator is DebugCreator) {
        parts.add(creator.element.widget.runtimeType.toString());
        if (parts.length >= 6) break;
      }
    }
  }
  return parts.join(' < ');
}
