import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'fx.dart';

/// The living background: a perspective grid tunnel drifting toward the viewer, a violet glow
/// and a halftone field of pixels that ripple slowly. Pauses with the app and with reduce motion.
class Backdrop extends StatefulWidget {
  const Backdrop({super.key, required this.child, this.glow = 1, this.horizon = 0.34, this.time});

  final Widget child;

  /// 0…1 strength of the violet glow. Home uses 1; lists use less so rows stay readable.
  final double glow;

  /// Vanishing point height as a fraction of the screen.
  final double horizon;

  /// For previews: a fixed time in seconds.
  final double? time;

  @override
  State<Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<Backdrop> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // One loop is long enough that the repeat is never noticed.
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 40));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync(state);

  void _sync([AppLifecycleState? state]) {
    final s = state ?? WidgetsBinding.instance.lifecycleState;
    final visible = s == null || s == AppLifecycleState.resumed;
    if (widget.time == null && visible && !reduceMotion(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => CustomPaint(
              painter: BackdropPainter(
                t: widget.time ?? _c.value * loopSeconds,
                glow: widget.glow,
                horizon: widget.horizon,
              ),
            ),
          ),
        ),
      ),
      _BackdropScope(child: widget.child),
    ],
  );
}

class _BackdropScope extends InheritedWidget {
  const _BackdropScope({required super.child});

  @override
  bool updateShouldNotify(_BackdropScope old) => false;
}

/// A screen's background.
class PageBackdrop extends StatelessWidget {
  const PageBackdrop({super.key, required this.child, this.glow = 0.6, this.horizon = 0.34});

  final Widget child;
  final double glow;
  final double horizon;

  // The always-on grid and glow are gone from the app's screens: plain black,
  // nothing ticking. Splash and onboarding still use [Backdrop] directly.
  @override
  Widget build(BuildContext context) => ColoredBox(color: Tone.page, child: child);
}

const loopSeconds = 40.0;

// Whole cycles per loop, so the wrap from 40 s back to 0 is seamless.
const _w3 = 2 * pi * 3 / loopSeconds;
const _w4 = 2 * pi * 4 / loopSeconds;

class BackdropPainter extends CustomPainter {
  BackdropPainter({required this.t, this.glow = 1, this.horizon = 0.34});

  /// Seconds.
  final double t;
  final double glow;
  final double horizon;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final hy = h * horizon;
    canvas.drawRect(Offset.zero & size, Paint()..color = Palette.page);

    if (glow > 0) {
      // The reference's violet light behind the header, breathing very slowly.
      final breathe = 1 + 0.05 * sin(t * _w3);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(w * 0.72, -h * 0.04),
            h * 0.62 * breathe,
            [
              Palette.bright.withValues(alpha: 0.62 * glow),
              Palette.mid.withValues(alpha: 0.5 * glow),
              Palette.deep.withValues(alpha: 0.35 * glow),
              Palette.page.withValues(alpha: 0),
            ],
            const [0, 0.3, 0.62, 1],
          ),
      );
      // A weaker pool lower down so long pages don't fall to flat black.
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(w * 0.2, h * 0.78),
            h * 0.5,
            [Palette.deep.withValues(alpha: 0.5 * glow), Palette.page.withValues(alpha: 0)],
          ),
      );
    }

    _grid(canvas, size, hy);
    if (glow > 0) _dots(canvas, size, hy);

    // Keep the top calm for headings and the bottom calm for the tab bar.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, h),
          [
            Palette.page.withValues(alpha: 0),
            Palette.page.withValues(alpha: 0),
            Palette.page.withValues(alpha: 0.75),
          ],
          const [0, 0.72, 1],
        ),
    );
  }

  void _grid(Canvas canvas, Size size, double hy) {
    final w = size.width, h = size.height;
    final vp = Offset(w / 2, hy);
    final line = Paint()
      ..strokeWidth = 1
      ..color = Palette.grid;
    // Rails fan out from the vanishing point to the floor and the ceiling.
    const rails = 13;
    for (var i = 0; i <= rails; i++) {
      final x = (i / rails - 0.5) * w * 4.2 + w / 2;
      _fadeLine(canvas, vp, Offset(x, h), line, 0.9);
      _fadeLine(canvas, vp, Offset(x, 0), line, 0.45);
    }
    // Cross lines move toward the viewer: z shrinks over time, so they spread and pass.
    const rows = 11;
    final drift = (t * 5 / loopSeconds) % 1.0;
    for (var i = 0; i < rows; i++) {
      final z = (i + 1 - drift) / rows; // 1 far … 0 near
      final p = pow(1 - z, 2.4).toDouble();
      final alpha = (1 - z) * 0.9;
      final yFloor = hy + (h - hy) * p;
      final yCeil = hy - hy * p;
      final paint = Paint()
        ..strokeWidth = 1
        ..color = Palette.grid.withValues(alpha: alpha.clamp(0, 1));
      canvas.drawLine(Offset(0, yFloor), Offset(w, yFloor), paint);
      canvas.drawLine(Offset(0, yCeil), Offset(w, yCeil), paint..color = Palette.grid.withValues(alpha: (alpha * 0.5).clamp(0, 1)));
    }
  }

  void _fadeLine(Canvas canvas, Offset a, Offset b, Paint p, double alpha) {
    canvas.drawLine(
      a,
      b,
      Paint()
        ..strokeWidth = p.strokeWidth
        ..shader = ui.Gradient.linear(a, b, [Palette.grid.withValues(alpha: 0), Palette.grid.withValues(alpha: alpha)]),
    );
  }

  /// Halftone pixels over the glow. Sizes follow two slow travelling waves.
  void _dots(Canvas canvas, Size size, double hy) {
    final w = size.width, h = size.height;
    const step = 9.0;
    final cols = (w / step).ceil();
    const top = 0.0;
    final bottom = h * 0.7;
    final rowsN = ((bottom - top) / step).ceil();
    // Four size buckets keep the draw calls few.
    final buckets = List.generate(4, (_) => <double>[]);
    for (var r = 0; r < rowsN; r++) {
      final y = top + r * step;
      // Strongest inside the header glow, fading toward the edges.
      final band = 1 - ((y - h * 0.22).abs() / (h * 0.4)).clamp(0.0, 1.0);
      if (band <= 0.05) continue;
      for (var c = 0; c < cols; c++) {
        final x = c * step + (r.isOdd ? step / 2 : 0);
        final edge = 1 - ((x - w * 0.7).abs() / (w * 0.9)).clamp(0.0, 1.0);
        final wave = 0.5 +
            0.25 * sin(x * 0.035 + t * _w4) +
            0.25 * sin(y * 0.05 - t * _w3 + x * 0.012);
        final v = band * edge * wave;
        final b = (v * 5).floor() - 1;
        if (b < 0) continue;
        buckets[min(b, 3)]..add(x)..add(y);
      }
    }
    for (var b = 0; b < 4; b++) {
      if (buckets[b].isEmpty) continue;
      final pts = Float32List.fromList(buckets[b]);
      canvas.drawRawPoints(
        ui.PointMode.points,
        pts,
        Paint()
          ..strokeCap = StrokeCap.square
          ..strokeWidth = 1.4 + b * 0.9
          ..color = Palette.lilac.withValues(alpha: (0.07 + b * 0.05) * glow),
      );
    }
  }

  @override
  bool shouldRepaint(BackdropPainter old) => old.t != t || old.glow != glow || old.horizon != horizon;
}
