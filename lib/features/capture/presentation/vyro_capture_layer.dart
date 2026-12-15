import 'package:flutter/material.dart';
import '../../../core/platform/vyro_device.dart';
import '../../../core/theme/vyro_colors.dart';
import '../../../core/theme/vyro_motion.dart';
import '../../../core/theme/vyro_typography.dart';
import '../../../shared/widgets/vyro_editorial_tabs.dart';

/// "Capture" is VYRO's secondary toolbox: save by link and the download queue.
/// It lives above the app as a layer that slides up on demand and keeps its
/// children mounted (so pasted links and previews survive closing it).
class VyroCaptureLayer extends StatefulWidget {
  final bool open;
  final VoidCallback onClose;
  final Widget capture;
  final Widget queue;
  final int queueCount;

  /// Desktop: slides in from the right as a drawer instead of from the bottom.
  final bool side;
  final double sideWidth;

  /// TV: remote-driven drawer. Traps focus while open, focuses the close
  /// button on open and hands focus back to whatever had it on close.
  final bool tv;

  const VyroCaptureLayer({
    super.key,
    required this.open,
    required this.onClose,
    required this.capture,
    required this.queue,
    this.queueCount = 0,
    this.side = false,
    this.sideWidth = 520,
    this.tv = false,
  });

  @override
  State<VyroCaptureLayer> createState() => VyroCaptureLayerState();
}

class VyroCaptureLayerState extends State<VyroCaptureLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  int _tab = 0;
  double _drag = 0;
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'VyroCaptureScope');
  final FocusNode _closeNode = FocusNode(debugLabel: 'VyroCaptureClose');
  FocusNode? _returnFocus;

  /// 0 = Guardar por enlace, 1 = Cola.
  void showTab(int tab) => setState(() => _tab = tab);

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: VyroMotion.slow);
    if (widget.open) _c.value = 1;
  }

  @override
  void didUpdateWidget(covariant VyroCaptureLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open != oldWidget.open) {
      final reduce = VyroThemeTokens.of(context).reduceAnimations;
      final target = widget.open ? 1.0 : 0.0;
      if (widget.tv) _handleTvFocus();
      if (!widget.open) _releaseFocus();
      // A muted ticker (another route is covering this screen, e.g. the full
      // player opened right after closing) would freeze the slide half way and
      // leave the layer on top of the app. Snap instead of animating.
      final tickerOn = TickerMode.valuesOf(context).enabled;
      if (reduce || !tickerOn) {
        _c.value = target;
      } else {
        _c.animateTo(target, curve: VyroMotion.settle);
      }
    }
  }

  /// Hands focus back to the app when the layer closes: a text field inside
  /// the (still mounted, offstage) layer must not keep swallowing keys.
  void _releaseFocus() {
    final focused = FocusManager.instance.primaryFocus;
    if (focused != null && focused.ancestors.contains(_scope)) {
      focused.unfocus();
      return;
    }
    // Desktop/phone layers have no scope: unfocus when the focus belongs to a
    // widget below this layer in the tree.
    final ctx = focused?.context;
    if (ctx != null && ctx.mounted && context.mounted) {
      var inside = false;
      ctx.visitAncestorElements((e) {
        if (identical(e, context)) {
          inside = true;
          return false;
        }
        return true;
      });
      if (inside) focused!.unfocus();
    }
  }

  void _handleTvFocus() {
    if (widget.open) {
      final current = FocusManager.instance.primaryFocus;
      if (current != null && !current.ancestors.contains(_scope)) {
        _returnFocus = current;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.open) _closeNode.requestFocus();
      });
    } else {
      final back = _returnFocus;
      _returnFocus = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.open) return;
        if (back != null && back.context != null && back.canRequestFocus) {
          back.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _scope.dispose();
    _closeNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final top = widget.side ? 0.0 : MediaQuery.paddingOf(context).top + 18;

    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final tvInsets = widget.tv
            ? VyroDevice.tvSafeInsets(context)
            : EdgeInsets.zero;
        // A closed layer never takes touches or focus, even mid-slide or when
        // its animation is frozen by a muted ticker.
        Widget layer = Offstage(
          offstage: !widget.open && _c.isDismissed,
          child: IgnorePointer(
            ignoring: !widget.open,
            child: ExcludeFocus(
              excluding: !widget.open,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: widget.onClose,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.62 * t),
                      ),
                    ),
                  ),
                  Positioned(
                    top: top,
                    bottom: 0,
                    left: widget.side ? null : 0,
                    right: 0,
                    width: widget.side ? widget.sideWidth : null,
                    child: FractionalTranslation(
                      translation: widget.side
                          ? Offset(1 - t, 0)
                          : Offset(0, (1 - t) + (_drag / 900)),
                      child: Container(
                        decoration: BoxDecoration(
                          color: tokens.background,
                          borderRadius: widget.side
                              ? const BorderRadius.horizontal(
                                  left: Radius.circular(32),
                                )
                              : const BorderRadius.vertical(
                                  top: Radius.circular(32),
                                ),
                          border: Border(
                            top: widget.side
                                ? BorderSide.none
                                : BorderSide(
                                    color: tokens.primary.withValues(
                                      alpha: 0.35,
                                    ),
                                    width: 1.2,
                                  ),
                            left: widget.side
                                ? BorderSide(
                                    color: tokens.primary.withValues(
                                      alpha: 0.35,
                                    ),
                                    width: 1.2,
                                  )
                                : BorderSide.none,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        padding: EdgeInsets.only(
                          top: tvInsets.top,
                          bottom: tvInsets.bottom,
                          right: tvInsets.right,
                        ),
                        child: Column(
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onVerticalDragUpdate: (d) => setState(
                                () =>
                                    _drag = (_drag + d.delta.dy).clamp(0, 900),
                              ),
                              onVerticalDragEnd: (d) {
                                final close =
                                    _drag > 140 ||
                                    (d.primaryVelocity ?? 0) > 700;
                                setState(() => _drag = 0);
                                if (close) widget.onClose();
                              },
                              child: Column(
                                children: [
                                  SizedBox(height: widget.side ? 18 : 10),
                                  if (!widget.side)
                                    Container(
                                      width: 38,
                                      height: 4,
                                      decoration: BoxDecoration(
                                        color: tokens.textSecondary.withValues(
                                          alpha: 0.4,
                                        ),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  const SizedBox(height: 10),
                                  VyroEditorialTabs(
                                    labels: [
                                      'Guardar',
                                      widget.queueCount > 0
                                          ? 'Cola · ${widget.queueCount}'
                                          : 'Cola',
                                    ],
                                    index: _tab,
                                    onChanged: (i) => setState(() => _tab = i),
                                    activeSize: 28,
                                    trailing: IconButton(
                                      focusNode: widget.tv ? _closeNode : null,
                                      onPressed: widget.onClose,
                                      tooltip: 'Cerrar',
                                      icon: Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      0,
                                      20,
                                      8,
                                    ),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        _tab == 0
                                            ? 'Pega un enlace y guárdalo en tu música o tus archivos.'
                                            : 'Lo que se está descargando y lo que falló.',
                                        style: VyroTypography.bodySmall
                                            .copyWith(
                                              color: tokens.textSecondary,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: IndexedStack(
                                index: _tab,
                                children: widget.tv
                                    ? [
                                        ExcludeFocus(
                                          excluding: _tab != 0,
                                          child: widget.capture,
                                        ),
                                        ExcludeFocus(
                                          excluding: _tab != 1,
                                          child: widget.queue,
                                        ),
                                      ]
                                    : [widget.capture, widget.queue],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        if (widget.tv) {
          layer = FocusScope(node: _scope, child: layer);
        }
        return layer;
      },
    );
  }
}

/// Small header chip that opens Capture. Shows a ring when downloads run.
class VyroCaptureChip extends StatelessWidget {
  final int activeCount;
  final double? progress;
  final VoidCallback onTap;

  const VyroCaptureChip({
    super.key,
    required this.activeCount,
    required this.progress,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final busy = activeCount > 0;
    return Semantics(
      button: true,
      label: busy ? 'Descargas activas: $activeCount' : 'Guardar por enlace',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // Hit area >= 48dp; the visual chip stays 38dp tall.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: AnimatedContainer(
              duration: VyroMotion.base,
              curve: VyroMotion.settle,
              height: 38,
              padding: EdgeInsets.symmetric(horizontal: busy ? 12 : 10),
              decoration: BoxDecoration(
                color: busy
                    ? tokens.primary.withValues(alpha: 0.14)
                    : tokens.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (busy)
                          CircularProgressIndicator(
                            value: progress,
                            strokeWidth: 2,
                            color: tokens.primary,
                            backgroundColor: tokens.primary.withValues(
                              alpha: 0.2,
                            ),
                          ),
                        Icon(
                          Icons.add_link_rounded,
                          size: busy ? 12 : 20,
                          color: busy ? tokens.primary : tokens.textSecondary,
                        ),
                      ],
                    ),
                  ),
                  if (busy) ...[
                    const SizedBox(width: 8),
                    Text(
                      '$activeCount',
                      style: VyroTypography.label.copyWith(
                        color: tokens.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
