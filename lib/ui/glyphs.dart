import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'fx.dart';

/// BoltTube's own icons, drawn as strokes on a 24-unit grid so they scale cleanly.
enum Glyph { download, check, link, plus, film, music, photo, gear, pause, play, retry, close, queue, library, home, wifi, convert, lanes }

class GlyphIcon extends StatelessWidget {
  const GlyphIcon(this.glyph, {super.key, this.size = 22, this.color = Palette.text, this.stroke = 2, this.duo = false});

  final Glyph glyph;
  final double size;
  final Color color;
  final double stroke;

  /// Adds a soft filled body under the strokes, for selected states.
  final bool duo;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _GlyphPainter(glyph, color, stroke, duo),
  );
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color, this.stroke, this.duo);

  final Glyph glyph;
  final Color color;
  final double stroke;
  final bool duo;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    final soft = Paint()..color = color.withValues(alpha: duo ? 0.28 : 0);
    Path path(List<Offset> pts) => Path()..addPolygon(pts, false);

    switch (glyph) {
      case Glyph.download:
        canvas.drawPath(path(const [Offset(12, 4), Offset(12, 15)]), p);
        canvas.drawPath(path(const [Offset(7.5, 10.5), Offset(12, 15), Offset(16.5, 10.5)]), p);
        canvas.drawLine(const Offset(5.5, 19.5), const Offset(18.5, 19.5), p);
      case Glyph.check:
        canvas.drawPath(path(const [Offset(5, 12.5), Offset(10, 17.5), Offset(19, 7)]), p);
      case Glyph.lanes:
        // Downloads side by side: three short stacked bars of dots.
        for (final (y, n) in const [(6.5, 4), (12.0, 3), (17.5, 4)]) {
          for (var i = 0; i < n; i++) {
            canvas.drawCircle(Offset(5 + i * 4.5, y), stroke * 0.85, fill);
          }
        }
      case Glyph.link:
        final a = RRect.fromRectAndRadius(const Rect.fromLTWH(3, 9, 10, 6), const Radius.circular(3));
        canvas.save();
        canvas.translate(12, 12);
        canvas.rotate(-pi / 4);
        canvas.translate(-12, -12);
        canvas.drawRRect(a.shift(const Offset(-1.5, 0)), p);
        canvas.drawRRect(a.shift(const Offset(9.5, 0)), p);
        canvas.drawLine(const Offset(9, 12), const Offset(15, 12), p);
        canvas.restore();
      case Glyph.plus:
        canvas.drawLine(const Offset(12, 5), const Offset(12, 19), p);
        canvas.drawLine(const Offset(5, 12), const Offset(19, 12), p);
      case Glyph.film:
        // A strip of film: a frame between two sprocket rails. No play
        // triangle, so the video mark never reads as a video site's logo.
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(3.5, 4.5, 17, 15), const Radius.circular(2.5)), p);
        canvas.drawLine(const Offset(7.8, 4.5), const Offset(7.8, 19.5), p);
        canvas.drawLine(const Offset(16.2, 4.5), const Offset(16.2, 19.5), p);
        for (final y in const [8.0, 12.0, 16.0]) {
          canvas.drawRect(Rect.fromCenter(center: Offset(5.65, y), width: 1.7, height: 1.7), fill);
          canvas.drawRect(Rect.fromCenter(center: Offset(18.35, y), width: 1.7, height: 1.7), fill);
        }
      case Glyph.music:
        canvas.drawLine(const Offset(9, 17), const Offset(9, 5.5), p);
        canvas.drawPath(path(const [Offset(9, 5.5), Offset(18, 4), Offset(18, 15)]), p);
        canvas.drawCircle(const Offset(6.8, 17.2), 2.4, fill);
        canvas.drawCircle(const Offset(15.8, 15.2), 2.4, fill);
      case Glyph.photo:
        // A framed picture: a hill and a small sun, drawn like film and music.
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(3.5, 4.5, 17, 15), const Radius.circular(2.5)), p);
        canvas.drawPath(path(const [Offset(3.5, 17), Offset(9.5, 11.5), Offset(14, 15.5), Offset(16.5, 13.5), Offset(20.5, 17)]), p);
        canvas.drawCircle(const Offset(15.5, 8.8), 1.6, fill);
      case Glyph.gear:
        canvas.drawCircle(const Offset(12, 12), 6.5, soft);
        canvas.drawCircle(const Offset(12, 12), 3, p);
        for (var i = 0; i < 8; i++) {
          final a = i * pi / 4;
          final d = Offset(cos(a), sin(a));
          canvas.drawLine(const Offset(12, 12) + d * 6.5, const Offset(12, 12) + d * 9, p);
        }
        canvas.drawCircle(const Offset(12, 12), 6.5, p);
      case Glyph.pause:
        canvas.drawLine(const Offset(9, 6), const Offset(9, 18), p);
        canvas.drawLine(const Offset(15, 6), const Offset(15, 18), p);
      case Glyph.play:
        canvas.drawPath(
          Path()
            ..moveTo(8, 5.5)
            ..lineTo(18.5, 12)
            ..lineTo(8, 18.5)
            ..close(),
          fill..style = PaintingStyle.fill,
        );
      case Glyph.retry:
        canvas.drawArc(const Rect.fromLTWH(5, 5, 14, 14), -pi / 2, pi * 1.6, false, p);
        canvas.drawPath(path(const [Offset(12, 2.5), Offset(14.5, 5), Offset(12, 7.5)]), p);
      case Glyph.close:
        canvas.drawLine(const Offset(6.5, 6.5), const Offset(17.5, 17.5), p);
        canvas.drawLine(const Offset(17.5, 6.5), const Offset(6.5, 17.5), p);
      case Glyph.queue:
        canvas.drawRRect(RRect.fromLTRBR(3, 4.5, 21, 9.5, const Radius.circular(2.5)), soft);
        canvas.drawLine(const Offset(4, 7), const Offset(20, 7), p);
        canvas.drawLine(const Offset(4, 12), const Offset(14, 12), p);
        canvas.drawLine(const Offset(4, 17), const Offset(11, 17), p);
        canvas.drawPath(path(const [Offset(16, 14), Offset(18.5, 17), Offset(21, 14)]), p);
        canvas.drawLine(const Offset(18.5, 10.5), const Offset(18.5, 17), p);
      case Glyph.library:
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4, 4, 7, 7), const Radius.circular(2)), soft);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(13, 13, 7, 7), const Radius.circular(2)), soft);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4, 4, 7, 7), const Radius.circular(2)), p);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(13, 4, 7, 7), const Radius.circular(2)), p);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4, 13, 7, 7), const Radius.circular(2)), p);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(13, 13, 7, 7), const Radius.circular(2)), p);
      case Glyph.home:
        canvas.drawPath(path(const [Offset(4, 11), Offset(12, 4.5), Offset(20, 11), Offset(20, 19.5), Offset(4, 19.5)])..close(), soft);
        canvas.drawPath(
          path(const [Offset(4, 11), Offset(12, 4.5), Offset(20, 11), Offset(20, 19.5), Offset(4, 19.5), Offset(4, 11)]),
          p,
        );
        canvas.drawLine(const Offset(10, 19.5), const Offset(10, 14.5), p);
        canvas.drawLine(const Offset(14, 19.5), const Offset(14, 14.5), p);
        canvas.drawLine(const Offset(10, 14.5), const Offset(14, 14.5), p);
      case Glyph.wifi:
        canvas.drawArc(const Rect.fromLTWH(2, 6, 20, 20), -pi * 0.78, pi * 0.56, false, p);
        canvas.drawArc(const Rect.fromLTWH(6, 10, 12, 12), -pi * 0.78, pi * 0.56, false, p);
        canvas.drawCircle(const Offset(12, 18.5), 1.6, fill);
      case Glyph.convert:
        // A wide frame becoming a tall one: re-encode for another shape. Not
        // a bolt; the dot bolt is the logo and appears nowhere else.
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(2.5, 3.5, 11, 6.5), const Radius.circular(1.8)), p);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(14.5, 9, 7, 12), const Radius.circular(1.8)), p);
        canvas.drawPath(path(const [Offset(6.5, 13), Offset(6.5, 17.5), Offset(11.5, 17.5)]), p);
        canvas.drawPath(path(const [Offset(9.5, 15.5), Offset(11.5, 17.5), Offset(9.5, 19.5)]), p);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.color != color || old.stroke != stroke || old.duo != duo;
}

/// A download arrow that drops in a loop with trailing speed ticks while [active].
class AnimatedDownloadGlyph extends StatefulWidget {
  const AnimatedDownloadGlyph({super.key, this.active = true, this.size = 22, this.color = Palette.text});

  final bool active;
  final double size;
  final Color color;

  @override
  State<AnimatedDownloadGlyph> createState() => _AnimatedDownloadGlyphState();
}

class _AnimatedDownloadGlyphState extends State<AnimatedDownloadGlyph> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(AnimatedDownloadGlyph old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.active && !reduceMotion(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => CustomPaint(
      size: Size.square(widget.size),
      painter: _DropPainter(_c.value, widget.color),
    ),
  );
}

class _DropPainter extends CustomPainter {
  _DropPainter(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(const Offset(5.5, 19.5), const Offset(18.5, 19.5), p);
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(0, 0, 24, 17));
    // The arrow falls through the clip, then a fresh one drops in from the top.
    final dy = Curves.easeInCubic.transform(t) * 16;
    for (final offset in [dy, dy - 16]) {
      canvas.save();
      canvas.translate(0, offset);
      canvas.drawLine(const Offset(12, 4), const Offset(12, 14), p);
      canvas.drawPath(Path()..addPolygon(const [Offset(8, 10), Offset(12, 14), Offset(16, 10)], false), p);
      if (t > 0.15) {
        final tick = Paint()
          ..color = color.withValues(alpha: 0.45)
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(8.5, 1), const Offset(8.5, 4.5), tick);
        canvas.drawLine(const Offset(15.5, 0), const Offset(15.5, 3), tick);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DropPainter old) => old.t != t;
}

/// A check mark that draws itself on, for finished downloads.
class DrawnCheck extends StatefulWidget {
  const DrawnCheck({super.key, this.size = 22, this.color = Palette.success});

  final double size;
  final Color color;

  @override
  State<DrawnCheck> createState() => _DrawnCheckState();
}

class _DrawnCheckState extends State<DrawnCheck> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduceMotion(context) ? _c.value = 1 : _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => CustomPaint(
      size: Size.square(widget.size),
      painter: _CheckPainter(Curves.easeOutCubic.transform(_c.value), widget.color),
    ),
  );
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final path = Path()
      ..moveTo(5, 12.5)
      ..lineTo(10, 17.5)
      ..lineTo(19, 7);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.t != t;
}


/// Filled marks on a 24-unit square, traced from GitHub's Octicons (MIT):
/// the GitHub mark and the scales used for licences.
enum Mark { github, licence }

class MarkIcon extends StatelessWidget {
  const MarkIcon(this.mark, {super.key, this.size = 20, this.color = Palette.text});

  final Mark mark;
  final double size;
  final Color color;

  static final Map<Mark, Path> _paths = {
    Mark.github: Path()
      ..moveTo(10.226, 17.284)
      ..cubicTo(7.261, 16.924, 5.172, 14.791, 5.172, 12.028)
      ..cubicTo(5.172, 10.905, 5.576, 9.692, 6.250, 8.884)
      ..cubicTo(5.958, 8.143, 6.003, 6.570, 6.340, 5.919)
      ..cubicTo(7.238, 5.807, 8.451, 6.279, 9.170, 6.929)
      ..cubicTo(10.023, 6.660, 10.922, 6.525, 12.023, 6.525)
      ..cubicTo(13.123, 6.525, 14.022, 6.660, 14.830, 6.907)
      ..cubicTo(15.526, 6.278, 16.762, 5.807, 17.660, 5.919)
      ..cubicTo(17.975, 6.525, 18.020, 8.098, 17.727, 8.861)
      ..cubicTo(18.447, 9.715, 18.828, 10.861, 18.828, 12.028)
      ..cubicTo(18.828, 14.791, 16.739, 16.880, 13.730, 17.262)
      ..cubicTo(14.493, 17.756, 15.010, 18.834, 15.010, 20.069)
      ..lineTo(15.010, 22.405)
      ..cubicTo(15.010, 23.079, 15.571, 23.461, 16.245, 23.191)
      ..cubicTo(20.311, 21.641, 23.500, 17.576, 23.500, 12.545)
      ..cubicTo(23.500, 6.188, 18.334, 1.000, 11.978, 1.000)
      ..cubicTo(5.620, 1.000, 0.500, 6.188, 0.500, 12.545)
      ..cubicTo(0.500, 17.531, 3.667, 21.665, 7.935, 23.214)
      ..cubicTo(8.541, 23.439, 9.125, 23.034, 9.125, 22.428)
      ..lineTo(9.125, 20.630)
      ..arcToPoint(const Offset(8.047, 20.854), radius: const Radius.elliptical(2.900, 2.900), rotation: 0.0, largeArc: false, clockwise: true)
      ..cubicTo(6.564, 20.854, 5.688, 20.046, 5.060, 18.541)
      ..cubicTo(4.813, 17.934, 4.543, 17.575, 4.026, 17.508)
      ..cubicTo(3.756, 17.485, 3.667, 17.373, 3.667, 17.238)
      ..cubicTo(3.667, 16.968, 4.117, 16.767, 4.565, 16.767)
      ..cubicTo(5.217, 16.767, 5.778, 17.171, 6.362, 18.002)
      ..cubicTo(6.812, 18.653, 7.283, 18.945, 7.845, 18.945)
      ..cubicTo(8.406, 18.945, 8.765, 18.743, 9.282, 18.226)
      ..cubicTo(9.664, 17.845, 9.956, 17.508, 10.226, 17.283),
    Mark.licence: Path()
      ..moveTo(12.750, 2.750)
      ..lineTo(12.750, 4.500)
      ..lineTo(14.725, 4.500)
      ..cubicTo(15.076, 4.500, 15.419, 4.606, 15.709, 4.803)
      ..lineTo(17.406, 5.957)
      ..cubicTo(17.447, 5.985, 17.496, 6.000, 17.546, 6.000)
      ..lineTo(21.648, 6.000)
      ..arcToPoint(const Offset(21.648, 7.500), radius: const Radius.elliptical(0.750, 0.750), rotation: 0.0, largeArc: false, clockwise: true)
      ..lineTo(20.070, 7.500)
      ..lineTo(23.436, 15.180)
      ..arcToPoint(const Offset(23.206, 16.076), radius: const Radius.elliptical(0.749, 0.749), rotation: 0.0, largeArc: false, clockwise: true)
      ..cubicTo(23.106, 16.150, 23.003, 16.219, 22.896, 16.282)
      ..arcToPoint(const Offset(22.106, 16.681), radius: const Radius.elliptical(6.296, 6.296), rotation: 0.0, largeArc: false, clockwise: true)
      ..arcToPoint(const Offset(19.250, 17.250), radius: const Radius.elliptical(7.349, 7.349), rotation: 0.0, largeArc: false, clockwise: true)
      ..arcToPoint(const Offset(16.395, 16.682), radius: const Radius.elliptical(7.343, 7.343), rotation: 0.0, largeArc: false, clockwise: true)
      ..arcToPoint(const Offset(15.605, 16.282), radius: const Radius.elliptical(6.205, 6.205), rotation: 0.0, largeArc: false, clockwise: true)
      ..arcToPoint(const Offset(15.298, 16.080), radius: const Radius.elliptical(3.205, 3.205), rotation: 0.0, largeArc: false, clockwise: true)
      ..lineTo(15.293, 16.076)
      ..arcToPoint(const Offset(15.063, 15.180), radius: const Radius.elliptical(0.749, 0.749), rotation: 0.0, largeArc: false, clockwise: true)
      ..lineTo(18.431, 7.500)
      ..lineTo(17.545, 7.500)
      ..cubicTo(17.194, 7.500, 16.851, 7.394, 16.561, 7.197)
      ..lineTo(14.864, 6.043)
      ..arcToPoint(const Offset(14.724, 6.000), radius: const Radius.elliptical(0.246, 0.246), rotation: 0.0, largeArc: false, clockwise: false)
      ..lineTo(12.750, 6.000)
      ..lineTo(12.750, 20.500)
      ..lineTo(17.237, 20.500)
      ..arcToPoint(const Offset(17.237, 22.000), radius: const Radius.elliptical(0.750, 0.750), rotation: 0.0, largeArc: false, clockwise: true)
      ..lineTo(6.763, 22.000)
      ..arcToPoint(const Offset(6.763, 20.500), radius: const Radius.elliptical(0.750, 0.750), rotation: 0.0, largeArc: false, clockwise: true)
      ..lineTo(11.250, 20.500)
      ..lineTo(11.250, 6.000)
      ..lineTo(9.275, 6.000)
      ..arcToPoint(const Offset(9.135, 6.043), radius: const Radius.elliptical(0.249, 0.249), rotation: 0.0, largeArc: false, clockwise: false)
      ..lineTo(7.439, 7.197)
      ..cubicTo(7.149, 7.394, 6.806, 7.500, 6.455, 7.500)
      ..lineTo(5.569, 7.500)
      ..lineTo(8.937, 15.180)
      ..arcToPoint(const Offset(8.728, 16.058), radius: const Radius.elliptical(0.750, 0.750), rotation: 0.0, largeArc: false, clockwise: true)
      ..cubicTo(8.648, 16.123, 8.568, 16.184, 8.418, 16.281)
      ..arcToPoint(const Offset(7.626, 16.714), radius: const Radius.elliptical(6.077, 6.077), rotation: 0.0, largeArc: false, clockwise: true)
      ..arcToPoint(const Offset(4.750, 17.334), radius: const Radius.elliptical(6.924, 6.924), rotation: 0.0, largeArc: false, clockwise: true)
      ..arcToPoint(const Offset(1.874, 16.714), radius: const Radius.elliptical(6.913, 6.913), rotation: 0.0, largeArc: false, clockwise: true)
      ..arcToPoint(const Offset(1.082, 16.281), radius: const Radius.elliptical(6.077, 6.077), rotation: 0.0, largeArc: false, clockwise: true)
      ..arcToPoint(const Offset(0.773, 16.060), radius: const Radius.elliptical(3.483, 3.483), rotation: 0.0, largeArc: false, clockwise: true)
      ..arcToPoint(const Offset(0.563, 15.180), radius: const Radius.elliptical(0.762, 0.762), rotation: 0.0, largeArc: false, clockwise: true)
      ..lineTo(3.930, 7.500)
      ..lineTo(2.353, 7.500)
      ..arcToPoint(const Offset(2.353, 6.000), radius: const Radius.elliptical(0.750, 0.750), rotation: 0.0, largeArc: false, clockwise: true)
      ..lineTo(6.455, 6.000)
      ..cubicTo(6.505, 6.000, 6.554, 5.985, 6.596, 5.957)
      ..lineTo(8.291, 4.803)
      ..cubicTo(8.581, 4.605, 8.925, 4.500, 9.276, 4.500)
      ..lineTo(11.250, 4.500)
      ..lineTo(11.250, 2.750)
      ..arcToPoint(const Offset(12.750, 2.750), radius: const Radius.elliptical(0.750, 0.750), rotation: 0.0, largeArc: false, clockwise: true)
      ..close()
      ..moveTo(2.193, 15.198)
      ..arcToPoint(const Offset(4.750, 15.833), radius: const Radius.elliptical(5.414, 5.414), rotation: 0.0, largeArc: false, clockwise: false)
      ..arcToPoint(const Offset(7.307, 15.198), radius: const Radius.elliptical(5.414, 5.414), rotation: 0.0, largeArc: false, clockwise: false)
      ..lineTo(4.750, 9.368)
      ..close()
      ..moveTo(16.703, 15.174)
      ..cubicTo(16.785, 15.214, 16.877, 15.257, 16.978, 15.300)
      ..cubicTo(17.508, 15.523, 18.283, 15.750, 19.250, 15.750)
      ..arcToPoint(const Offset(21.797, 15.174), radius: const Radius.elliptical(5.847, 5.847), rotation: 0.0, largeArc: false, clockwise: false)
      ..lineTo(19.250, 9.367)
      ..close(),
  };

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _MarkPainter(_paths[mark]!, color)),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.path, this.color);

  final Path path;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.path != path || old.color != color;
}
