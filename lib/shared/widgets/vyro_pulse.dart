import 'dart:math' as math;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../../core/platform/vyro_device.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_motion.dart';

/// Deterministic amplitude envelope from a seed (track id/path).
/// Decorative: it is a visual fingerprint of the track, not real audio data.
List<double> vyroWaveAmplitudes(String seed, int count) {
  var h = 2166136261;
  for (final c in seed.codeUnits) {
    h = ((h ^ c) * 16777619) & 0x7fffffff;
  }
  final rnd = math.Random(h);
  final raw = List<double>.generate(count, (_) => rnd.nextDouble());
  final out = List<double>.filled(count, 0);
  for (var i = 0; i < count; i++) {
    final prev = raw[(i - 1).clamp(0, count - 1)];
    final next = raw[(i + 1).clamp(0, count - 1)];
    final smooth = (prev + raw[i] * 2 + next) / 4;
    final t = count <= 1 ? 0.0 : i / (count - 1);
    final swell = 0.62 + 0.38 * math.sin(t * math.pi * (1.6 + (h % 7) / 7));
    out[i] = (0.18 + 0.82 * smooth * swell).clamp(0.14, 1.0);
  }
  return out;
}

/// Resamples a real amplitude envelope to [count] bars.
///
/// Downsampling blends max and mean pooling (keeps transients without turning
/// everything into a wall); upsampling is linear interpolation. Output is
/// clamped to 0.06..1 so silent passages still read as a thin bar.
List<double> vyroResampleAmplitudes(List<double> source, int count) {
  if (count <= 0) return const [];
  if (source.isEmpty) return List<double>.filled(count, 0.06);
  final n = source.length;
  final out = List<double>.filled(count, 0);
  for (var i = 0; i < count; i++) {
    double v;
    if (count < n) {
      final start = (i * n / count).floor().clamp(0, n - 1);
      final end = math.max(start + 1, ((i + 1) * n / count).ceil().clamp(1, n));
      var maxV = 0.0;
      var sum = 0.0;
      for (var j = start; j < end; j++) {
        final s = source[j];
        if (s > maxV) maxV = s;
        sum += s;
      }
      v = 0.5 * maxV + 0.5 * (sum / (end - start));
    } else if (n == 1 || count == 1) {
      v = source[0];
    } else {
      final pos = i * (n - 1) / (count - 1);
      final lo = pos.floor().clamp(0, n - 1);
      final hi = math.min(lo + 1, n - 1);
      final f = pos - lo;
      v = source[lo] + (source[hi] - source[lo]) * f;
    }
    out[i] = (v.isFinite ? v : 0.0).clamp(0.06, 1.0);
  }
  return out;
}

/// VYRO signature: a waveform used as progress bar, scrubber and identity.
/// Played portion is mint, the rest is a quiet tone.
class VyroWaveform extends StatefulWidget {
  final String seed;
  final double progress;
  final double height;
  final double barWidth;
  final double gap;
  final Color? playedColor;
  final Color? idleColor;

  /// Real amplitude envelope (0..1) of the track, resampled to the bar count.
  /// When null the deterministic [seed] envelope is drawn instead.
  final List<double>? amplitudes;

  /// Loading state: bars breathe instead of showing progress.
  final bool loading;

  /// Called continuously while dragging (0..1).
  final ValueChanged<double>? onChanged;

  /// Called once on release / tap (0..1). Seek here.
  final ValueChanged<double>? onChangeEnd;

  const VyroWaveform({
    super.key,
    required this.seed,
    required this.progress,
    this.height = 40,
    this.barWidth = 3,
    this.gap = 3,
    this.playedColor,
    this.idleColor,
    this.amplitudes,
    this.loading = false,
    this.onChanged,
    this.onChangeEnd,
  });

  @override
  State<VyroWaveform> createState() => _VyroWaveformState();
}

class _VyroWaveformState extends State<VyroWaveform>
    with TickerProviderStateMixin {
  late final AnimationController _breath;

  /// One-shot grow/cross-fade when the envelope changes (e.g. real data
  /// replaces the seeded one). Never repeats.
  late final AnimationController _morph;
  double? _drag;
  List<double> _amps = const [];
  List<double>? _prevAmps;
  bool _morphPending = false;
  String _ampKey = '';
  List<double>? _ampSource;

  bool get _interactive =>
      widget.onChanged != null || widget.onChangeEnd != null;

  @override
  void initState() {
    super.initState();
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    if (widget.loading) _breath.repeat();
    _morph = AnimationController(
      vsync: this,
      duration: VyroMotion.slow,
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant VyroWaveform old) {
    super.didUpdateWidget(old);
    if (widget.loading && !_breath.isAnimating) {
      _breath.repeat();
    } else if (!widget.loading && _breath.isAnimating) {
      _breath.stop();
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    _morph.dispose();
    super.dispose();
  }

  double _fraction(double dx, double width) =>
      width <= 0 ? 0 : (dx / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final played = widget.playedColor ?? tokens.primary;
    final idle =
        widget.idleColor ?? tokens.textSecondary.withValues(alpha: 0.28);

    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth.isFinite ? c.maxWidth : 240.0;
        final count = ((width + widget.gap) / (widget.barWidth + widget.gap))
            .floor();
        final bars = math.max(count, 1);
        final real = widget.amplitudes;
        final key = '${widget.seed}:$count';
        if (key != _ampKey || !identical(real, _ampSource)) {
          final previous = _amps;
          final hadAmps = _ampKey.isNotEmpty;
          final sameCount = previous.length == bars;
          _ampKey = key;
          _ampSource = real;
          _amps = (real != null && real.isNotEmpty)
              ? vyroResampleAmplitudes(real, bars)
              : vyroWaveAmplitudes(widget.seed, bars);
          final animate =
              hadAmps &&
              sameCount &&
              !tokens.reduceAnimations &&
              !listEquals(previous, _amps);
          if (animate) {
            _prevAmps = previous;
            _morphPending = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _morphPending = false;
              _morph.forward(from: 0);
            });
          } else {
            _prevAmps = null;
            _morphPending = false;
          }
        }

        Widget paint = AnimatedBuilder(
          animation: Listenable.merge([_breath, _morph]),
          builder: (_, _) => CustomPaint(
            size: Size(width, widget.height),
            painter: _WavePainter(
              amps: _amps,
              prevAmps: _prevAmps,
              morph: _morphPending
                  ? 0.0
                  : VyroMotion.settle.transform(_morph.value),
              progress: (_drag ?? widget.progress).clamp(0.0, 1.0),
              barWidth: widget.barWidth,
              gap: widget.gap,
              played: played,
              idle: idle,
              breath: widget.loading ? _breath.value : null,
              scrubbing: _drag != null,
            ),
          ),
        );

        if (!_interactive) return SizedBox(height: widget.height, child: paint);

        final current = (_drag ?? widget.progress).clamp(0.0, 1.0);
        void nudge(double delta) =>
            widget.onChangeEnd?.call((current + delta).clamp(0.0, 1.0));

        return Semantics(
          slider: true,
          label: 'Posición de reproducción',
          value: '${(current * 100).round()}%',
          increasedValue:
              '${((current + 0.05).clamp(0.0, 1.0) * 100).round()}%',
          decreasedValue:
              '${((current - 0.05).clamp(0.0, 1.0) * 100).round()}%',
          onIncrease: widget.onChangeEnd == null ? null : () => nudge(0.05),
          onDecrease: widget.onChangeEnd == null ? null : () => nudge(-0.05),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) =>
                widget.onChangeEnd?.call(_fraction(d.localPosition.dx, width)),
            onHorizontalDragStart: (d) =>
                setState(() => _drag = _fraction(d.localPosition.dx, width)),
            onHorizontalDragUpdate: (d) {
              final f = _fraction(d.localPosition.dx, width);
              setState(() => _drag = f);
              widget.onChanged?.call(f);
            },
            onHorizontalDragEnd: (_) {
              final f = _drag;
              setState(() => _drag = null);
              if (f != null) widget.onChangeEnd?.call(f);
            },
            onHorizontalDragCancel: () => setState(() => _drag = null),
            child: SizedBox(height: widget.height, child: paint),
          ),
        );
      },
    );
  }
}

class _WavePainter extends CustomPainter {
  final List<double> amps;
  final List<double>? prevAmps;
  final double morph;
  final double progress;
  final double barWidth;
  final double gap;
  final Color played;
  final Color idle;
  final double? breath;
  final bool scrubbing;

  _WavePainter({
    required this.amps,
    required this.prevAmps,
    required this.morph,
    required this.progress,
    required this.barWidth,
    required this.gap,
    required this.played,
    required this.idle,
    required this.breath,
    required this.scrubbing,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = amps.length;
    if (n == 0) return;
    final midY = size.height / 2;
    final paint = Paint();
    final head = progress * n;
    for (var i = 0; i < n; i++) {
      var a = amps[i];
      final prev = prevAmps;
      if (prev != null && morph < 1 && i < prev.length) {
        a = prev[i] + (a - prev[i]) * morph;
      }
      if (breath != null) {
        a = (a * (0.55 + 0.45 * math.sin((breath! * 2 * math.pi) - i * 0.35)))
            .clamp(0.12, 1.0);
      }
      var h = math.max(barWidth, a * size.height);
      final isHead = !scrubbing
          ? (i - head).abs() < 0.9
          : (i - head).abs() < 1.4;
      if (isHead && breath == null) h = math.min(size.height, h * 1.18);
      final x = i * (barWidth + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, midY - h / 2, barWidth, h),
        Radius.circular(barWidth / 2),
      );
      paint.color = (breath != null || i < head) ? played : idle;
      if (isHead && breath == null) paint.color = played;
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.progress != progress ||
      old.breath != breath ||
      old.amps != amps ||
      old.prevAmps != prevAmps ||
      old.morph != morph ||
      old.played != played ||
      old.idle != idle ||
      old.scrubbing != scrubbing;
}

/// Tiny live equalizer glyph (3 bars). Animates only while [active].
class VyroPulseGlyph extends StatefulWidget {
  final bool active;
  final double size;
  final Color? color;

  const VyroPulseGlyph({
    super.key,
    this.active = true,
    this.size = 18,
    this.color,
  });

  @override
  State<VyroPulseGlyph> createState() => _VyroPulseGlyphState();
}

class _VyroPulseGlyphState extends State<VyroPulseGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    // TV boxes have weak GPUs and several glyphs can be on screen at once:
    // keep them static there instead of looping forever.
    if (widget.active) {
      if (VyroDevice.isTv) {
        _c.value = 0.35;
      } else {
        _c.repeat();
      }
    }
  }

  @override
  void didUpdateWidget(covariant VyroPulseGlyph old) {
    super.didUpdateWidget(old);
    if (VyroDevice.isTv) return;
    if (widget.active && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.active && _c.isAnimating) {
      _c.animateTo(0, duration: VyroMotion.base, curve: VyroMotion.settle);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final color = widget.color ?? tokens.primary;
    final reduce = tokens.reduceAnimations;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = reduce ? 0.0 : _c.value * 2 * math.pi;
          final hs = [
            0.45 + 0.4 * math.sin(t),
            0.35 + 0.55 * math.sin(t + 2.1).abs(),
            0.4 + 0.45 * math.sin(t + 4.2),
          ];
          return CustomPaint(
            painter: _GlyphPainter(
              heights: widget.active || _c.value > 0
                  ? hs
                  : const [0.4, 0.7, 0.5],
              color: color,
            ),
          );
        },
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  final List<double> heights;
  final Color color;
  _GlyphPainter({required this.heights, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / 5.2;
    final p = Paint()..color = color;
    for (var i = 0; i < 3; i++) {
      final h = (heights[i].clamp(0.2, 1.0)) * size.height;
      final x = i * (w * 1.6) + w * 0.1;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - h, w, h),
          Radius.circular(w / 2),
        ),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GlyphPainter old) =>
      old.color != color || old.heights != heights;
}
