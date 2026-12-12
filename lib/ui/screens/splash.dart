import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/brand.dart';
import '../../core/tokens.dart';
import '../fx.dart';
import '../matrix.dart';

/// Opens where the system splash left off: the bolt alone on black, at the
/// same size and place, so the hand-off doesn't flash. Then, over 2.4 s:
///
///   0.00-0.55  the bolt rests dim, as the system left it, while one ring of
///              grey dots ripples out from the centre (ease-out)
///   0.55-0.65  the bolt rests in dim dots
///   0.65-0.90  a bright strike runs down it, top to tip (linear)
///   0.90-1.10  the bolt is chalk; 8 rays of dots burst out and fade
///   1.05-1.45  the colour settles back (ease-in-out); the mint tip pops in last
///   1.45-1.90  the one move: the bolt grows to rest and rises while the name
///              lights under it in the bolt's own dots, left to right in lilac
///              to sky (1.55-2.00), then holds until 2.40 and Home
///
/// The first launch plays it all; later launches run the same story twice as
/// fast ([quick]). A tap skips; under reduced motion the last frame shows at once.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onDone, this.progress, this.quick = false});

  final VoidCallback onDone;

  /// For previews: freezes the animation at this many seconds in.
  final double? progress;

  /// Every launch after the first: the whole run in [quickLength] seconds.
  final bool quick;

  /// The whole run, in seconds of the story above.
  static const length = 2.4;

  /// How long the quick run takes, in real seconds.
  static const quickLength = 1.2;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: ((widget.quick ? SplashScreen.quickLength : SplashScreen.length) * 1000).round()),
  );
  bool _started = false;
  bool _done = false;

  void _finish() {
    if (_done || widget.progress != null) return;
    _done = true;
    widget.onDone();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.progress != null) {
      _c.value = widget.progress! / SplashScreen.length;
    } else if (reduceMotion(context)) {
      _c.value = 1;
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (mounted) _finish();
      });
    } else {
      _c.forward().whenComplete(_finish);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: appName,
    button: true,
    onTapHint: 'Skip',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: Material(
        color: Tone.page,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final s = _c.value * SplashScreen.length;
              final size = MediaQuery.sizeOf(context);
              final pitch = SplashPainter.pitchAt(s);
              final boltBottom = size.height * SplashPainter.centreAt(s) + pitch * boltRows / 2;
              // The name, in dots a little finer than the bolt's, as wide as fits.
              final wordPitch = min(SplashPainter.restPitch * 0.62, (size.width - 48) / Wordmark.cols);
              return Stack(
                children: [
                  Positioned.fill(child: CustomPaint(painter: SplashPainter(s: s))),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: boltBottom + 36,
                    height: wordPitch * Wordmark.rows,
                    child: CustomPaint(painter: Wordmark(reveal: Wordmark.revealAt(s), pitch: wordPitch)),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// The ripple field, the bolt and the burst, at [s] seconds.
class SplashPainter extends CustomPainter {
  SplashPainter({required this.s});

  final double s;

  /// The bolt's dot pitch as the system splash draws it: the 108-unit adaptive
  /// icon at 240 dp, where the SVG's pitch is 2.86 units.
  static const nativePitch = 2.86 * 240 / 108;

  /// The pitch at rest, a third larger, so the end frame has a stage.
  static const restPitch = nativePitch * 1.35;

  static double _in(double a, double b, double s) => ((s - a) / (b - a)).clamp(0.0, 1.0);

  /// The one move: after the mint tip lands the bolt grows to its resting size
  /// and rises to make room for the name. Before that it stays exactly where
  /// and as large as the system splash drew it.
  static double _move(double s) => Curves.easeInOutCubic.transform(_in(1.45, 1.9, s));

  static double pitchAt(double s) => nativePitch + (restPitch - nativePitch) * _move(s);

  /// The bolt's centre as a share of the height: the screen's middle, where the
  /// system draws it, until the move.
  static double centreAt(double s) => 0.5 - 0.06 * _move(s);

  /// The strike's progress, 0 at the top row, 1 past the tip.
  double get _strike => _in(0.65, 0.9, s);

  /// Dim grey for the ripple: it is texture, not a state colour.
  static const _rippleGrey = Color(0xFF8F8C9B);

  @override
  void paint(Canvas canvas, Size size) {
    final pitch = pitchAt(s);
    final centre = Offset(size.width / 2, size.height * centreAt(s));
    final p = Paint();

    // The ripple: one ring of dim grey dots on the bolt's lattice runs out from
    // the centre and fades as it passes, so nothing is left behind by 0.55 s.
    final ring = Curves.easeOutCubic.transform(_in(0.05, 0.55, s));
    if (ring > 0 && ring < 1) {
      final reach = size.width * 0.62;
      const lattice = restPitch;
      final n = (reach / lattice).ceil();
      for (var gy = -n * 2; gy <= n * 2; gy++) {
        for (var gx = -n; gx <= n; gx++) {
          final o = Offset(gx * lattice, gy * lattice);
          final d = o.distance / reach;
          if (d > 1) continue;
          final a = (1 - ((d - ring) / 0.12).abs()).clamp(0.0, 1.0) * (1 - d * 0.7) * (1 - ring * 0.5);
          if (a < 0.02) continue;
          p.color = _rippleGrey.withValues(alpha: 0.6 * a);
          canvas.drawCircle(centre + o, lattice * (0.14 + 0.14 * a), p);
        }
      }
    }

    // The bolt, dim from the first frame (ic_splash_dim, the system splash's
    // icon, is the same 40 % mix toward black).
    final ox = centre.dx - pitch * boltCols / 2, oy = centre.dy - pitch * boltRows / 2;
    final settle = Curves.easeInOutCubic.transform(_in(1.05, 1.35, s));
    final pop = _in(1.3, 1.45, s);
    final front = _strike * (boltRows + 1);
    for (final d in boltDots) {
      final at = Offset(ox + (d.$1 + 0.5) * pitch, oy + (d.$2 + 0.5) * pitch);
      final dim = Color.lerp(Tone.page, d.$3, 0.4)!;
      var r = pitch * boltDot;
      Color c;
      if (s < 0.65) {
        c = dim;
      } else if (boltTip(d)) {
        // The tip stays dim through the strike and the burst, then pops in mint.
        if (pop <= 0) {
          c = dim;
        } else {
          c = Color.lerp(dim, d.$3, min(1, pop * 2))!;
          r *= 1 + 0.3 * sin(pop * pi);
        }
      } else {
        // Chalk once the front has passed its row, fading in over one row.
        final lit = (front - d.$2).clamp(0.0, 1.0);
        final chalk = Color.lerp(dim, Tone.chalk, lit)!;
        c = settle > 0 ? Color.lerp(Tone.chalk, d.$3, settle)! : chalk;
      }
      p.color = c;
      canvas.drawCircle(at, r, p);
    }

    // The burst: 8 rays of 5 flat dots, largest nearest the bolt, running out
    // to about 1.3 bolt-heights, lilac on the upper rays and sky on the lower.
    final burst = _in(0.9, 1.1, s);
    if (burst > 0 && burst < 1) {
      final e = Curves.easeOutCubic.transform(burst);
      final fade = 1 - Curves.easeInCubic.transform(burst);
      final height = pitch * boltRows;
      for (var i = 0; i < 8; i++) {
        final a = i * pi / 4 + pi / 8;
        final dir = Offset(cos(a), sin(a));
        final tint = Color.lerp(Tone.accent, Tone.sky, (dir.dy + 1) / 2)!;
        for (var k = 0; k < 5; k++) {
          // The ray's dots spread outward as it runs; the last reaches 1.3 heights.
          final dist = height * (0.6 + (0.18 + 0.52 * e) * k / 4);
          p.color = tint.withValues(alpha: fade * (1 - k * 0.14));
          canvas.drawCircle(centre + dir * dist, pitch * (0.36 - k * 0.05), p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(SplashPainter old) => old.s != s;
}

/// "BoltTube" in the bolt's dots: 7 rows, lit column by column left to right,
/// each dot coming up from dim to its colour on a lilac to sky sweep.
class Wordmark extends CustomPainter {
  Wordmark({required this.reveal, required this.pitch});

  /// 0 nothing lit, 1 every column lit; a column fades in over a short span.
  final double reveal;
  final double pitch;

  /// The name lights from 1.55 s to 2.00 s, as the bolt settles.
  static double revealAt(double s) => ((s - 1.55) / 0.45).clamp(0.0, 1.0);

  static const rows = 7;

  static const _glyphs = <List<String>>[
    ['11110', '10001', '10001', '11110', '10001', '10001', '11110'], // B
    ['00000', '00000', '01110', '10001', '10001', '10001', '01110'], // o
    ['110', '010', '010', '010', '010', '010', '111'], // l
    ['0100', '0100', '1111', '0100', '0100', '0100', '0011'], // t
    ['11111', '00100', '00100', '00100', '00100', '00100', '00100'], // T
    ['00000', '00000', '10001', '10001', '10001', '10011', '01101'], // u
    ['10000', '10000', '10110', '11001', '10001', '10001', '11110'], // b
    ['00000', '00000', '01110', '10001', '11111', '10000', '01110'], // e
  ];

  /// Every column, with one empty column between letters.
  static final int cols = _glyphs.fold(0, (n, g) => n + g[0].length) + _glyphs.length - 1;

  @override
  void paint(Canvas canvas, Size size) {
    if (reveal <= 0) return;
    final width = cols * pitch;
    final ox = (size.width - width) / 2;
    final p = Paint();
    // Each column takes a fifth of the run to come up, so the front is soft.
    const span = 0.2;
    var x0 = 0;
    for (final g in _glyphs) {
      for (var x = 0; x < g[0].length; x++) {
        final col = x0 + x;
        final start = (1 - span) * col / (cols - 1);
        final t = Curves.easeOutCubic.transform(((reveal - start) / span).clamp(0.0, 1.0));
        if (t <= 0) continue;
        final tint = Color.lerp(Tone.accent, Tone.sky, col / (cols - 1))!;
        // Up through chalk to the colour, as the bolt does after its strike.
        p.color = Color.lerp(Color.lerp(Tone.page, Tone.chalk, 0.5)!, tint, t)!.withValues(alpha: min(1, t * 2));
        for (var y = 0; y < rows; y++) {
          if (g[y][x] != '1') continue;
          canvas.drawCircle(Offset(ox + (col + 0.5) * pitch, (y + 0.5) * pitch), pitch * 0.47 * (0.85 + 0.15 * t), p);
        }
      }
      x0 += g[0].length + 1;
    }
  }

  @override
  bool shouldRepaint(Wordmark old) => old.reveal != reveal || old.pitch != pitch;
}
