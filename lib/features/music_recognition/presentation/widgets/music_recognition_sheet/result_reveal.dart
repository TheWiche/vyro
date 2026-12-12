import 'package:flutter/material.dart';
import '../../../../../core/theme/vyro_motion.dart';

typedef StageBuilder =
    Widget Function(
      double begin,
      double end, {
      required Widget child,
      double scaleFrom,
      double rise,
    });

/// One staged entrance for the result (single orchestrated moment).
class ResultReveal extends StatefulWidget {
  final bool reduce;
  final Widget Function(BuildContext context, StageBuilder stage) builder;

  const ResultReveal({super.key, required this.reduce, required this.builder});

  @override
  State<ResultReveal> createState() => ResultRevealState();
}

class ResultRevealState extends State<ResultReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
      value: widget.reduce ? 1.0 : 0.0,
    );
    if (!widget.reduce) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _stage(
    double begin,
    double end, {
    required Widget child,
    double scaleFrom = 1.0,
    double rise = 0.0,
  }) {
    final curved = CurvedAnimation(
      parent: _c,
      curve: Interval(begin, end, curve: VyroMotion.settle),
    );
    return AnimatedBuilder(
      animation: curved,
      child: child,
      builder: (context, child) {
        final t = curved.value;
        Widget w = Opacity(opacity: t.clamp(0.0, 1.0), child: child);
        if (rise != 0) {
          w = Transform.translate(offset: Offset(0, (1 - t) * rise), child: w);
        }
        if (scaleFrom != 1.0) {
          w = Transform.scale(scale: scaleFrom + (1 - scaleFrom) * t, child: w);
        }
        return w;
      },
    );
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _stage);
}
