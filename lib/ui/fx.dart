import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Effects borrowed from hand-drawn anime timing: focus lines, impact bursts and sparks.
/// Each one plays once and is skipped when the system asks for reduced motion.

bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Manga focus lines converging on [focus]. [t] runs 0→1: lines rush in, then fade.
class FocusLinesPainter extends CustomPainter {
  FocusLinesPainter({
    required this.t,
    this.focus = const Alignment(0, 0),
    this.color = Palette.accent,
    this.count = 28,
    this.seed = 7,
    this.innerRadius = 0.22,
  });

  final double t;
  final Alignment focus;
  final Color color;
  final int count;
  final int seed;
  final double innerRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final rand = Random(seed);
    final center = focus.alongSize(size);
    final reach = size.longestSide;
    final fade = t < 0.35 ? t / 0.35 : (1 - t) / 0.65;
    for (var i = 0; i < count; i++) {
      final angle = (i / count) * 2 * pi + rand.nextDouble() * 0.18;
      final width = 1.0 + rand.nextDouble() * 2.6;
      final start = reach * (0.75 + rand.nextDouble() * 0.3);
      // Lines travel inward as t grows and stop short of the focus.
      final end = reach * (innerRadius + (1 - Curves.easeOutCubic.transform(t)) * 0.45 + rand.nextDouble() * 0.12);
      final dir = Offset(cos(angle), sin(angle));
      final p1 = center + dir * start;
      final p2 = center + dir * end;
      final paint = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width
        ..shader = LinearGradient(
          colors: [color.withValues(alpha: 0), color.withValues(alpha: 0.75 * fade)],
        ).createShader(Rect.fromPoints(p1, p2));
      canvas.drawLine(p1, p2, paint);
    }
  }

  @override
  bool shouldRepaint(FocusLinesPainter old) => old.t != t;
}

/// A spiky impact star with streaks and sparks, drawn around the centre of its box.
class ImpactPainter extends CustomPainter {
  ImpactPainter({required this.t, this.color = Palette.accent, this.seed = 3});

  final double t;
  final Color color;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final grow = Curves.easeOutExpo.transform(t);
    final fade = (1 - t).clamp(0.0, 1.0);
    final rand = Random(seed);

    // Star: alternating long and short spikes, slightly irregular like a drawn frame.
    if (t < 0.55) {
      final starT = t / 0.55;
      final star = Path();
      const spikes = 10;
      for (var i = 0; i <= spikes * 2; i++) {
        final a = i * pi / spikes - pi / 2 + 0.1;
        final len = (i.isEven ? 1.0 : 0.46) * r * (0.35 + 0.65 * Curves.easeOutBack.transform(starT)) *
            (0.85 + rand.nextDouble() * 0.3);
        final p = c + Offset(cos(a), sin(a)) * len;
        i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
      }
      star.close();
      canvas.drawPath(star, Paint()..color = color.withValues(alpha: 0.9 * (1 - starT)));
      canvas.drawPath(
        star,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.8 * (1 - starT)),
      );
    }

    // Streaks flying outward.
    for (var i = 0; i < 12; i++) {
      final a = i / 12 * 2 * pi + rand.nextDouble() * 0.3;
      final dir = Offset(cos(a), sin(a));
      final from = c + dir * r * (0.35 + grow * 0.55);
      final to = c + dir * r * (0.5 + grow * 0.75);
      canvas.drawLine(
        from,
        to,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.4 * fade + 0.4
          ..color = (i.isEven ? color : Colors.white).withValues(alpha: fade),
      );
    }

    // Sparks with a little gravity.
    for (var i = 0; i < 14; i++) {
      final a = rand.nextDouble() * 2 * pi;
      final speed = 0.6 + rand.nextDouble() * 0.6;
      final p = c + Offset(cos(a), sin(a)) * r * grow * speed + Offset(0, r * 0.35 * t * t);
      canvas.drawCircle(
        p,
        (1.2 + rand.nextDouble() * 1.8) * fade,
        Paint()..color = (i % 3 == 0 ? Colors.white : Palette.lavender).withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(ImpactPainter old) => old.t != t;
}

/// Plays an [ImpactPainter] over [child] each time [trigger] changes.
class ImpactBurst extends StatefulWidget {
  const ImpactBurst({
    super.key,
    required this.trigger,
    required this.child,
    this.size = 160,
    this.color = Palette.accent,
  });

  final Object? trigger;
  final Widget child;
  final double size;
  final Color color;

  @override
  State<ImpactBurst> createState() => _ImpactBurstState();
}

class _ImpactBurstState extends State<ImpactBurst> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));

  @override
  void didUpdateWidget(ImpactBurst old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger && widget.trigger != null && !reduceMotion(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: OverflowBox(
              minWidth: 0,
              minHeight: 0,
              maxWidth: widget.size,
              maxHeight: widget.size,
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, _) => CustomPaint(
                  size: Size.square(widget.size),
                  painter: ImpactPainter(t: _c.value, color: widget.color),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Horizontal smear streaks, used while a sheet slides in.
class SmearPainter extends CustomPainter {
  SmearPainter({required this.t, this.color = Palette.accent});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final rand = Random(11);
    final fade = 1 - t;
    for (var i = 0; i < 9; i++) {
      final y = size.height * rand.nextDouble() * 0.5;
      final w = size.width * (0.2 + rand.nextDouble() * 0.5);
      final x = -w + (size.width + w) * Curves.easeOutCubic.transform((t + i * 0.04).clamp(0, 1));
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, 1.5 + rand.nextDouble() * 2.5), const Radius.circular(2)),
        Paint()..color = (i.isEven ? color : Colors.white).withValues(alpha: 0.35 * fade),
      );
    }
  }

  @override
  bool shouldRepaint(SmearPainter old) => old.t != t;
}

/// Slow drifting speed lines for empty states: the only looping effect, kept faint.
class DriftLines extends StatefulWidget {
  const DriftLines({super.key, this.color = Palette.accent, this.height = 140});

  final Color color;
  final double height;

  @override
  State<DriftLines> createState() => _DriftLinesState();
}

class _DriftLinesState extends State<DriftLines> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, _) => CustomPaint(
        size: Size.infinite,
        painter: _DriftPainter(_c.value, widget.color),
      ),
    ),
  );
}

class _DriftPainter extends CustomPainter {
  _DriftPainter(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rand = Random(5);
    for (var i = 0; i < 14; i++) {
      final y = size.height * rand.nextDouble();
      final w = 30 + rand.nextDouble() * 90;
      final speed = 0.6 + rand.nextDouble();
      final x = ((rand.nextDouble() + t * speed) % 1.0) * (size.width + w) - w;
      final edge = 1 - ((y / size.height) - 0.5).abs() * 2;
      canvas.drawLine(
        Offset(x, y),
        Offset(x + w, y),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.2 + rand.nextDouble() * 1.4
          ..color = color.withValues(alpha: 0.05 + 0.13 * edge),
      );
    }
  }

  @override
  bool shouldRepaint(_DriftPainter old) => old.t != t;
}

/// Vertical speed streaks falling past the centre, like a sakuga drop frame.
class FallStreaksPainter extends CustomPainter {
  FallStreaksPainter({required this.t, this.color = Palette.accent});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final rand = Random(21);
    final fade = t < 0.2 ? t / 0.2 : (1 - t) / 0.8;
    for (var i = 0; i < 26; i++) {
      final x = size.width * (0.08 + rand.nextDouble() * 0.84);
      // Streaks near the centre column are longer and brighter.
      final centre = 1 - ((x / size.width) - 0.5).abs() * 2;
      final len = size.height * (0.12 + rand.nextDouble() * 0.22) * (0.6 + centre * 0.6);
      final speed = 0.8 + rand.nextDouble() * 0.7;
      final y = -len + (size.height + len) * ((rand.nextDouble() * 0.5 + t * speed * 1.4) % 1.0);
      final paint = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.2 + rand.nextDouble() * 2.2
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0),
            (i % 4 == 0 ? Colors.white : color).withValues(alpha: (0.25 + 0.5 * centre) * fade),
          ],
        ).createShader(Rect.fromLTWH(x, y, 1, len));
      canvas.drawLine(Offset(x, y), Offset(x, y + len), paint);
    }
  }

  @override
  bool shouldRepaint(FallStreaksPainter old) => old.t != t;
}

/// A landing hit: an expanding ring, short radial dashes and a few sparks. Lighter than [ImpactPainter].
class LandingPainter extends CustomPainter {
  LandingPainter({required this.t, this.color = Palette.accent});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final grow = Curves.easeOutCubic.transform(t);
    final fade = 1 - t;
    canvas.drawCircle(
      c,
      r * (0.35 + 0.6 * grow),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * fade + 0.5
        ..color = color.withValues(alpha: 0.8 * fade),
    );
    canvas.drawCircle(
      c,
      r * (0.25 + 0.45 * grow),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * fade
        ..color = Colors.white.withValues(alpha: 0.5 * fade),
    );
    final rand = Random(9);
    for (var i = 0; i < 16; i++) {
      final a = i / 16 * 2 * pi + rand.nextDouble() * 0.2;
      final d = Offset(cos(a), sin(a));
      final from = r * (0.45 + grow * 0.4);
      final to = from + r * (0.1 + 0.12 * rand.nextDouble()) * fade;
      canvas.drawLine(
        c + d * from,
        c + d * to,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.4
          ..color = (i.isEven ? color : Colors.white).withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(LandingPainter old) => old.t != t;
}
