import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/platform/vyro_device.dart';
import '../../../core/theme/vyro_colors.dart';
import '../../../core/theme/vyro_motion.dart';
import '../../../core/theme/vyro_typography.dart';
import '../../../shared/widgets/vyro_toast.dart';
import '../domain/clipboard_link_watcher.dart';

/// Windows-only: lets the user drop a link (a `.url` shortcut or a text file
/// with a link) anywhere on the window and routes it to the save flow.
///
/// On every other platform (phone, TV, other desktops, tests) it returns
/// [child] untouched, so no plugin code runs there.
class VyroLinkDropTarget extends StatefulWidget {
  const VyroLinkDropTarget({
    super.key,
    required this.child,
    required this.onLink,
  });

  final Widget child;
  final ValueChanged<String> onLink;

  /// Whether drag-and-drop is active on this platform / form factor.
  static bool get supported =>
      !kIsWeb && Platform.isWindows && !VyroDevice.isTv;

  @override
  State<VyroLinkDropTarget> createState() => _VyroLinkDropTargetState();
}

class _VyroLinkDropTargetState extends State<VyroLinkDropTarget> {
  bool _dragging = false;

  Future<void> _onDone(DropDoneDetails details) async {
    setState(() => _dragging = false);
    final url = await DroppedLinkResolver.resolve(
      details.files.map((f) => f.path),
    );
    if (!mounted) return;
    if (url == null) {
      VyroToast.show(
        context,
        'Eso no es un enlace. Suelta un acceso directo .url o un enlace.',
        isError: true,
      );
      return;
    }
    widget.onLink(url);
  }

  @override
  Widget build(BuildContext context) {
    if (!VyroLinkDropTarget.supported) return widget.child;
    final tokens = VyroThemeTokens.of(context);
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: _onDone,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _dragging ? 1 : 0,
                duration: tokens.reduceAnimations
                    ? Duration.zero
                    : VyroMotion.fast,
                child: _dragging
                    ? LinkDropOverlay(tokens: tokens)
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Scrim with a mint dashed frame shown while a drag hovers over the window.
class LinkDropOverlay extends StatelessWidget {
  const LinkDropOverlay({super.key, required this.tokens});

  final VyroThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: 'Suelta el enlace para guardarlo',
      child: ExcludeSemantics(
        child: ColoredBox(
          color: tokens.background.withValues(alpha: 0.82),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: CustomPaint(
              painter: _DashedFramePainter(color: tokens.primary),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.link_rounded, size: 44, color: tokens.primary),
                      const SizedBox(height: 14),
                      Text(
                        'Suelta el enlace para guardarlo',
                        textAlign: TextAlign.center,
                        style: VyroTypography.headingSmall.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedFramePainter extends CustomPainter {
  _DashedFramePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(28),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + 12), paint);
        distance += 20;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedFramePainter old) => old.color != color;
}
