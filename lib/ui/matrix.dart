import 'dart:math';

import 'package:flutter/material.dart';

import '../core/tokens.dart';
import 'fx.dart';

/// The logo: a lightning bolt of 74 round dots on an 11 × 15 grid, lilac at
/// the shoulder, sky down the spike, and a three-dot mint tip (saved). Copied
/// dot for dot from the approved bolt SVG (columns 2-12 of its 15-wide grid);
/// never redraw it.
const boltCols = 11, boltRows = 15;

/// Each dot: column, row, colour.
const boltDots = <(int, int, Color)>[
  (5, 0, Color(0xFFC6A8FF)), (6, 0, Color(0xFFC6A8FF)), (7, 0, Color(0xFFC6A8FF)), (8, 0, Color(0xFFC6A8FF)), (9, 0, Color(0xFFC6A8FF)), (10, 0, Color(0xFFC6A8FF)),
  (4, 1, Color(0xFFBFABFF)), (5, 1, Color(0xFFC1AAFF)), (6, 1, Color(0xFFC3A9FF)), (7, 1, Color(0xFFC4A9FF)), (8, 1, Color(0xFFC6A8FF)), (9, 1, Color(0xFFC6A8FF)),
  (3, 2, Color(0xFFB8ADFF)), (4, 2, Color(0xFFBAADFF)), (5, 2, Color(0xFFBBACFF)), (6, 2, Color(0xFFBDABFF)), (7, 2, Color(0xFFBFABFF)), (8, 2, Color(0xFFC1AAFF)),
  (2, 3, Color(0xFFB1B0FF)), (3, 3, Color(0xFFB2AFFF)), (4, 3, Color(0xFFB4AFFF)), (5, 3, Color(0xFFB6AEFF)), (6, 3, Color(0xFFB8ADFF)), (7, 3, Color(0xFFBAADFF)),
  (1, 4, Color(0xFFA9B3FF)), (2, 4, Color(0xFFABB2FF)), (3, 4, Color(0xFFADB1FF)), (4, 4, Color(0xFFAFB1FF)), (5, 4, Color(0xFFB1B0FF)), (6, 4, Color(0xFFB3AFFF)),
  (0, 5, Color(0xFFA2B6FF)), (1, 5, Color(0xFFA4B5FF)), (2, 5, Color(0xFFA6B4FF)), (3, 5, Color(0xFFA8B3FF)), (4, 5, Color(0xFFAAB3FF)), (5, 5, Color(0xFFACB2FF)),
  (6, 5, Color(0xFFADB1FF)), (7, 5, Color(0xFFAFB1FF)), (8, 5, Color(0xFFB1B0FF)), (9, 5, Color(0xFFB3AFFF)), (10, 5, Color(0xFFB5AEFF)),
  (4, 6, Color(0xFFA4B5FF)), (5, 6, Color(0xFFA6B4FF)), (6, 6, Color(0xFFA8B3FF)), (7, 6, Color(0xFFAAB3FF)), (8, 6, Color(0xFFACB2FF)), (9, 6, Color(0xFFAEB1FF)),
  (4, 7, Color(0xFF9FB7FF)), (5, 7, Color(0xFFA1B6FF)), (6, 7, Color(0xFFA3B5FF)), (7, 7, Color(0xFFA5B5FF)), (8, 7, Color(0xFFA7B4FF)),
  (3, 8, Color(0xFF98B9FF)), (4, 8, Color(0xFF9AB9FF)), (5, 8, Color(0xFF9CB8FF)), (6, 8, Color(0xFF9EB7FF)), (7, 8, Color(0xFF9FB7FF)),
  (3, 9, Color(0xFF93BBFF)), (4, 9, Color(0xFF95BBFF)), (5, 9, Color(0xFF96BAFF)), (6, 9, Color(0xFF98B9FF)),
  (2, 10, Color(0xFF8CBEFF)), (3, 10, Color(0xFF8DBDFF)), (4, 10, Color(0xFF8FBDFF)), (5, 10, Color(0xFF91BCFF)),
  (2, 11, Color(0xFF86C0FF)), (3, 11, Color(0xFF88BFFF)), (4, 11, Color(0xFF8ABFFF)),
  (1, 12, Color(0xFF7FC3FF)), (2, 12, Color(0xFF81C2FF)), (3, 12, Color(0xFF83C1FF)),
  (1, 13, Color(0xFF6FE3B4)), (2, 13, Color(0xFF6FE3B4)),
  (1, 14, Color(0xFF6FE3B4)),
];

/// The dot radius as a share of the pitch, as in the SVG (0.42 of 1).
const boltDot = 0.42;

/// True for the three mint dots at the tip.
bool boltTip((int, int, Color) d) => d.$3 == Tone.mint;

/// Grey for empty trays and resting dots in the illustrations.
const dotGrey = Color(0xFF6E6C78);

/// Paints the bolt into its 11 × 15 box. [on] draws it in one colour (themed
/// icon, status bar). [strike] 0…1 runs a chalk front from the top row to the tip.
class BoltPainter extends CustomPainter {
  BoltPainter({this.on, this.strike, this.dim, this.dot = boltDot});

  /// Dot radius as a share of the pitch; the launcher draws 0.46.
  final double dot;

  final Color? on;

  /// Null at rest; 0…1 while the front runs down.
  final double? strike;

  /// Unlit dots: draw every dot in this colour instead.
  final Color? dim;

  @override
  void paint(Canvas canvas, Size size) {
    final pitch = min(size.width / boltCols, size.height / boltRows);
    final ox = (size.width - pitch * boltCols) / 2, oy = (size.height - pitch * boltRows) / 2;
    final p = Paint()..isAntiAlias = true;
    for (final d in boltDots) {
      var c = dim ?? on ?? d.$3;
      final s = strike;
      if (s != null && s < 1) {
        // A short chalk band, two rows deep, runs from the top to the tip.
        final front = s * (boltRows + 2) - 1;
        final k = (1 - ((d.$2 - front) / 1.6).abs()).clamp(0.0, 1.0);
        c = Color.lerp(c, Tone.chalk, k)!;
      }
      p.color = c;
      canvas.drawCircle(Offset(ox + (d.$1 + 0.5) * pitch, oy + (d.$2 + 0.5) * pitch), pitch * dot, p);
    }
  }

  @override
  bool shouldRepaint(BoltPainter old) => old.on != on || old.strike != strike || old.dim != dim || old.dot != dot;
}

/// Paints a grid of dots. Each cell is unlit (a small dim dot) or lit (a rounded
/// square) with a brightness 0…1; [accent] cells light in lilac.
class MatrixPainter extends CustomPainter {
  MatrixPainter({
    required this.cols,
    required this.rows,
    required this.level,
    this.accent = const {},
    this.on = Tone.text,
    this.off = const Color(0x40ECE9F3),
    this.fill = 0.8,
    this.tint,
  });

  /// Per-cell lit colour, for gradients across the grid. Overrides [on].
  final Color Function(int x, int y)? tint;

  final int cols;
  final int rows;

  /// Brightness of each cell, 0 = unlit.
  final double Function(int x, int y) level;
  final Set<(int, int)> accent;
  final Color on;
  final Color off;

  /// Lit square size as a share of the cell.
  final double fill;

  static final _dim = Paint(), _lit = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final cell = min(size.width / cols, size.height / rows);
    final ox = (size.width - cell * cols) / 2, oy = (size.height - cell * rows) / 2;
    // Reused between frames: these painters are made every frame.
    final dim = _dim..color = off;
    final lit = _lit;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        final c = Offset(ox + (x + 0.5) * cell, oy + (y + 0.5) * cell);
        final v = level(x, y).clamp(0.0, 1.0);
        if (v <= 0.01) {
          if (off.a > 0) canvas.drawCircle(c, cell * 0.14, dim);
          continue;
        }
        // Lit pixels grow from the dot to a rounded square as they brighten.
        final s = cell * (0.28 + (fill - 0.28) * v);
        final color = accent.contains((x, y)) ? Tone.mint : tint?.call(x, y) ?? on;
        lit.color = Color.lerp(off, color, v)!;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: s, height: s), Radius.circular(s * 0.3)), lit);
      }
    }
  }

  @override
  bool shouldRepaint(MatrixPainter old) => true;
}

/// The logo as a live mark. Changing [pulse] runs one strike: a chalk front
/// runs down the bolt from the top to the mint tip, then it holds still.
class MatrixMark extends StatefulWidget {
  const MatrixMark({super.key, this.size = 24, this.pulse, this.flat = false});

  /// The bolt's height; its width is 11/15 of that.
  final double size;

  /// The rule: wherever BoltTube names itself in the app (header, Settings, share
  /// card, widget, launcher) the bolt is in colour, at any size. Only places
  /// the system would draw in one colour (the status bar and notification
  /// shown in onboarding, themed icons) use the flat one-colour bolt.
  final bool flat;

  /// Any new value replays the strike once (e.g. a download started or finished).
  final Object? pulse;

  @override
  State<MatrixMark> createState() => _MatrixMarkState();
}

class _MatrixMarkState extends State<MatrixMark> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 720), value: 1);

  @override
  void didUpdateWidget(MatrixMark old) {
    super.didUpdateWidget(old);
    if (old.pulse != widget.pulse && widget.pulse != null && !reduceMotion(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => CustomPaint(
          size: Size(widget.size * boltCols / boltRows, widget.size),
          painter: BoltPainter(on: widget.flat ? Tone.text : null, strike: _c.value >= 1 ? null : _c.value),
        ),
      ),
    ),
  );
}

/// Progress as a strip of dots, two rows high. Lit dots fill left to right;
/// while [running], the leading column breathes so a moving download reads as alive.
class MatrixProgress extends StatefulWidget {
  const MatrixProgress({super.key, required this.value, this.running = false, this.muted = false, this.height = 10, this.rows = 2, required this.colors, this.off = Tone.track});

  /// Colour of the unlit dots.
  final Color off;

  /// 2 on the pass card, 1 (with 4 px dots) on queue rows.
  final int rows;

  /// Start and end of the fill's gradient across the full width.
  final List<Color> colors;

  final double value;
  final bool running;
  final bool muted;
  final double height;

  @override
  State<MatrixProgress> createState() => _MatrixProgressState();
}

class _MatrixProgressState extends State<MatrixProgress> with TickerProviderStateMixin {
  late final _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));
  late final _fill = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), value: widget.value.clamp(0, 1));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(MatrixProgress old) {
    super.didUpdateWidget(old);
    final v = widget.value.clamp(0.0, 1.0);
    if (reduceMotion(context)) {
      _fill.value = v;
    } else if (v != _fill.value) {
      _fill.animateTo(v, curve: Curves.easeInOutSine);
    }
    _sync();
  }

  void _sync() {
    final loop = widget.running && !reduceMotion(context);
    if (loop && !_loop.isAnimating) _loop.repeat();
    if (!loop && _loop.isAnimating) {
      _loop.stop();
      _loop.value = 0;
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    value: '${(widget.value * 100).round()}%',
    child: SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final cols = max(8, (box.maxWidth / (widget.height / widget.rows)).floor());
          return RepaintBoundary(
            child: AnimatedBuilder(
              animation: Listenable.merge([_loop, _fill]),
              builder: (_, _) {
                final lit = _fill.value * cols;
                final lead = lit.floor();
                final breathe = 0.35 + 0.65 * (0.5 + 0.5 * sin(_loop.value * 2 * pi));
                return CustomPaint(
                  size: Size(box.maxWidth, widget.height),
                  painter: MatrixPainter(
                    cols: cols,
                    rows: widget.rows,
                    tint: widget.muted ? null : (x, _) => Color.lerp(widget.colors.first, widget.colors.last, x / cols)!,
                    on: Tone.text3,
                    off: widget.off,
                    fill: 0.78,
                    level: (x, _) {
                      if (x < lead) return 1;
                      // The lead dot lights as far as the fill has reached it, and
                      // breathes while running, so the bar creeps rather than jumps.
                      if (x == lead) return widget.running ? max(0.25, lit - lead) * breathe : (lit - lead);
                      return 0;
                    },
                  ),
                );
              },
            ),
          );
        },
      ),
    ),
  );
}

/// A band of lit dots sweeping across a dim field, while something is being read.
class MatrixScan extends StatefulWidget {
  const MatrixScan({super.key, this.height = 40, this.rows = 4, this.neutral = false});

  final double height;
  final int rows;

  /// A white sweep on grey, for loading that is not a download (skeletons,
  /// opening a file). The lilac-to-sky sweep belongs to saving and reading a link.
  final bool neutral;

  @override
  State<MatrixScan> createState() => _MatrixScanState();
}

class _MatrixScanState extends State<MatrixScan> with SingleTickerProviderStateMixin {
  /// How fast the band travels, in logical pixels a second, whatever the width:
  /// a wide bar no longer races and a small tile no longer crawls.
  static const _speed = 105.0;

  /// The shortest time for one pass, so small tiles stay calm.
  static const _minPass = 2.2;

  late final _ticker = createTicker((e) => _seconds.value = e.inMicroseconds / 1e6);
  final _seconds = ValueNotifier<double>(0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      if (_ticker.isActive) _ticker.stop();
      _seconds.value = -1;
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final cell = widget.height / widget.rows;
          final cols = (box.maxWidth / cell).floor();
          // One pass runs the band from off the left edge to off the right.
          final span = cols + 10.0;
          final pass = max(_minPass, span * cell / _speed);
          return RepaintBoundary(
            child: ValueListenableBuilder<double>(
              valueListenable: _seconds,
              builder: (_, s, _) {
                final t = s < 0 ? 0.5 : (s / pass) % 1;
                final head = -5 + t * span;
                return CustomPaint(
                  size: Size(box.maxWidth, widget.height),
                  painter: MatrixPainter(
                    cols: cols,
                    rows: widget.rows,
                    off: Tone.track,
                    on: widget.neutral ? Tone.text2 : Tone.accent,
                    tint: widget.neutral ? null : (x, y) => Color.lerp(Tone.accent, Tone.sky, (x / cols).clamp(0, 1))!,
                    fill: 0.62,
                    level: (x, y) {
                      // A slanted band: a soft leading edge and a long tail
                      // that eases out, so dots glow on and fade off.
                      final d = head - (x + y * 0.6);
                      if (d < -1.5 || d > 6) return 0;
                      if (d < 0) return Curves.easeInOutSine.transform(1 + d / 1.5);
                      return Curves.easeInOutSine.transform(1 - d / 6);
                    },
                  ),
                );
              },
            ),
          );
        },
      ),
    ),
  );
}

/// A dotted rule between sections, the tear line of the boarding pass.
class DotRule extends StatelessWidget {
  const DotRule({super.key, this.colour = Tone.hairline});

  final Color colour;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(height: 4, width: double.infinity, child: CustomPaint(painter: _DotRulePainter(colour))),
  );
}

class _DotRulePainter extends CustomPainter {
  _DotRulePainter(this.colour);

  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = colour;
    for (var x = 2.0; x < size.width; x += 7) {
      canvas.drawCircle(Offset(x, size.height / 2), 1.4, p);
    }
  }

  @override
  bool shouldRepaint(_DotRulePainter old) => old.colour != colour;
}

/// 5 × 7 pixel glyphs for dot-matrix numerals: digits, '.', ':', ' ' and 'K'/'p'.
/// The decimal point is one whole cell, so "3.6" never reads as a broken 3.
const _glyphs = <String, List<String>>{
  '0': ['01110', '10001', '10011', '10101', '11001', '10001', '01110'],
  '1': ['00100', '01100', '00100', '00100', '00100', '00100', '01110'],
  '2': ['01110', '10001', '00001', '00010', '00100', '01000', '11111'],
  '3': ['11110', '00001', '00001', '01110', '00001', '00001', '11110'],
  '4': ['00010', '00110', '01010', '10010', '11111', '00010', '00010'],
  '5': ['11111', '10000', '11110', '00001', '00001', '10001', '01110'],
  // The standard six: a curved top that lifts off the right, so it never reads as a 5 or a "Б".
  '6': ['00110', '01000', '10000', '11110', '10001', '10001', '01110'],
  '7': ['11111', '00001', '00010', '00100', '01000', '01000', '01000'],
  '8': ['01110', '10001', '10001', '01110', '10001', '10001', '01110'],
  '9': ['01110', '10001', '10001', '01111', '00001', '00001', '11111'],
  '.': ['0', '0', '0', '0', '0', '0', '1'],
  ':': ['0', '0', '1', '0', '1', '0', '0'],
  ' ': ['000', '000', '000', '000', '000', '000', '000'],
  'K': ['10001', '10010', '10100', '11000', '10100', '10010', '10001'],
  'p': ['00000', '00000', '11110', '10001', '11110', '10000', '10000'],
};

/// A key figure drawn in pixels: "10", "4.1", "1080p".
/// Unknown characters are skipped. Lit pixels take [colour]; unlit cells show
/// as faint dots so the figure reads as a display. [pixel] sets the height as
/// before (5 × 1.25 × pixel); the 7 rows share it, snapped to device pixels.
class DotDigits extends StatelessWidget {
  const DotDigits(this.text, {super.key, this.pixel = 4, this.colour = Tone.text, this.ghost = true});

  final String text;
  final double pixel;
  final Color colour;
  final bool ghost;

  @override
  Widget build(BuildContext context) {
    final chars = [for (final c in text.split('')) if (_glyphs.containsKey(c)) c];
    var cols = 0;
    for (final c in chars) {
      cols += _glyphs[c]![0].length + 1;
    }
    cols = max(0, cols - 1);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    // One cell is a whole number of device pixels, so every dot lands crisp.
    final step = max(1.0, (pixel * 1.25 * 5 / 7 * dpr).roundToDouble()) / dpr;
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: CustomPaint(size: Size(cols * step, 7 * step), painter: _DigitsPainter(chars, step, dpr, colour, ghost)),
    );
  }
}

class _DigitsPainter extends CustomPainter {
  _DigitsPainter(this.chars, this.step, this.dpr, this.colour, this.ghost);

  final List<String> chars;
  final double step;
  final double dpr;
  final Color colour;
  final bool ghost;

  @override
  void paint(Canvas canvas, Size size) {
    // Each lit pixel is a solid rounded square filling about 80 % of its cell,
    // in whole device pixels with at least two device pixels of gap so cells
    // never join into strokes.
    final px = step * dpr;
    final dot = max(1.0, min((px * 0.8).roundToDouble(), px - 2)) / dpr;
    final inset = ((step - dot) / 2 * dpr).floorToDouble() / dpr;
    final on = Paint()
      ..color = colour
      ..isAntiAlias = true;
    final off = Paint()..color = Tone.track;
    var x0 = 0.0;
    for (final c in chars) {
      final g = _glyphs[c]!;
      for (var y = 0; y < 7; y++) {
        for (var x = 0; x < g[y].length; x++) {
          final cell = Offset(x0 + x * step, y * step);
          if (g[y][x] == '1') {
            canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cell.dx + inset, cell.dy + inset, dot, dot), Radius.circular(dot * 0.28)), on);
          } else if (ghost) {
            canvas.drawCircle(cell + Offset(step / 2, step / 2), step * 0.13, off);
          }
        }
      }
      x0 += (g[0].length + 1) * step;
    }
  }

  @override
  bool shouldRepaint(_DigitsPainter old) => old.chars.join() != chars.join() || old.colour != colour || old.step != step;
}

/// A share of a whole as a strip of dots, e.g. storage used. Each segment is
/// (fraction, colour); the rest stays as dim dots.
class DotMeter extends StatelessWidget {
  const DotMeter({super.key, required this.segments, this.height = 8, this.rows = 2, this.off = Tone.track});

  final List<(double, Color)> segments;

  /// Colour of the unlit dots.
  final Color off;
  final double height;
  final int rows;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, box) {
          final cell = height / rows;
          final cols = (box.maxWidth / cell).floor();
          final bounds = <(int, Color)>[];
          var acc = 0.0;
          for (final (f, c) in segments) {
            acc += f;
            bounds.add(((acc * cols).round(), c));
          }
          Color? at(int x) {
            for (final (end, c) in bounds) {
              if (x < end) return c;
            }
            return null;
          }

          return CustomPaint(
            painter: MatrixPainter(
              cols: cols,
              rows: rows,
              off: off,
              fill: 0.7,
              tint: (x, y) => at(x) ?? off,
              level: (x, y) => at(x) == null ? 0 : 1,
            ),
          );
        },
      ),
    ),
  );
}
