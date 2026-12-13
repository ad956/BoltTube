import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/tokens.dart';
import 'fx.dart';
import 'matrix.dart';

/// What a small state badge shows. Each is a 7 × 7 pixel drawing on a neutral
/// well, in the colour of what it means.
enum DotState { ready, saving, paused, done, failed, looking }

/// A state as a pixel drawing on a neutral tile: an arrow into the tray
/// (ready, saving), two bars (paused), a check (done), a cross (failed) or a
/// lens (nothing found). Saving runs a lit pixel down the arrow while
/// [running]; done draws its check on once.
class DotBadge extends StatefulWidget {
  const DotBadge({super.key, required this.state, this.size = 56, this.running = false});

  final DotState state;
  final double size;
  final bool running;

  @override
  State<DotBadge> createState() => _DotBadgeState();
}

class _DotBadgeState extends State<DotBadge> with TickerProviderStateMixin {
  late final _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700));
  late final _draw = AnimationController(vsync: this, duration: const Duration(milliseconds: 640), value: 1);

  @override
  void initState() {
    super.initState();
    if (widget.state == DotState.done) _draw.value = 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
    if (widget.state == DotState.done && _draw.value == 0) {
      reduceMotion(context) ? _draw.value = 1 : _draw.forward();
    }
  }

  @override
  void didUpdateWidget(DotBadge old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state && widget.state == DotState.done && !reduceMotion(context)) _draw.forward(from: 0);
    _sync();
  }

  void _sync() {
    final run = widget.state == DotState.saving && widget.running && !reduceMotion(context);
    if (run && !_loop.isAnimating) _loop.repeat();
    if (!run && _loop.isAnimating) {
      _loop.stop();
      _loop.value = 0;
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return Semantics(
      label: switch (widget.state) {
        DotState.ready => 'Ready',
        DotState.saving => 'Saving',
        DotState.paused => 'Paused',
        DotState.done => 'Saved',
        DotState.failed => 'Something went wrong',
        DotState.looking => 'Nothing found',
      },
      excludeSemantics: true,
      child: Container(
        width: s,
        height: s,
        decoration: BoxDecoration(color: Tone.well, borderRadius: BorderRadius.circular(s * 0.26)),
        padding: EdgeInsets.all(s * 0.2),
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_loop, _draw]),
            builder: (_, _) => CustomPaint(size: Size.square(s * 0.6), painter: badgePainter(widget.state, loop: _loop.value, draw: _draw.value, running: widget.running)),
          ),
        ),
      ),
    );
  }
}

// The 7 × 7 drawings, row by row.
const _arrow = ['...#...', '...#...', '.#.#.#.', '..###..', '...#...', '.......', '#######'];
const _bars = ['.......', '.#...#.', '.#...#.', '.#...#.', '.#...#.', '.#...#.', '.......'];
const _check = ['.......', '......#', '.....#.', '#...#..', '.#.#...', '..#....', '.......'];
const _cross = ['#.....#', '.#...#.', '..#.#..', '...#...', '..#.#..', '.#...#.', '#.....#'];
const _lens = ['.###...', '#...#..', '#...#..', '#...#..', '.###...', '.....#.', '......#'];

/// The order the check's pixels light in, left to right.
const _checkOrder = [(0, 3), (1, 4), (2, 5), (3, 4), (4, 3), (5, 2), (6, 1)];

bool _on(List<String> g, int x, int y) => g[y][x] == '#';

/// The badge drawing at [loop] (saving's falling pixel) and [draw] (the check
/// drawing on, 1 = done).
MatrixPainter badgePainter(DotState state, {double loop = 0, double draw = 1, bool running = false}) {
  final g = switch (state) {
    DotState.ready || DotState.saving => _arrow,
    DotState.paused => _bars,
    DotState.done => _check,
    DotState.failed => _cross,
    DotState.looking => _lens,
  };
  // The lit pixel on the arrow's shaft while saving: rows 0 to 4, then the tray.
  // It glides: each shaft pixel lights by how near the moving head is.
  final fall = Curves.easeInOutSine.transform(loop) * 6 - 0.5;
  return MatrixPainter(
    cols: 7,
    rows: 7,
    off: const Color(0x00000000),
    fill: 0.82,
    tint: (x, y) => switch (state) {
      DotState.ready => y == 6 ? dotGrey : Tone.text,
      DotState.saving => y == 6 ? dotGrey : Color.lerp(Blend.saving[0], Blend.saving[1], y / 4)!,
      DotState.paused => Hue.paused,
      DotState.done => Hue.done,
      DotState.failed => Color.lerp(Blend.failed[0], Blend.failed[1], (x + y) / 12)!,
      DotState.looking => Tone.text2,
    },
    level: (x, y) {
      if (!_on(g, x, y)) return 0;
      if (state == DotState.done) {
        final i = _checkOrder.indexOf((x, y));
        return ((draw * 9 - i) / 2).clamp(0.0, 1.0);
      }
      if (state == DotState.saving && running && loop > 0 && y < 6) {
        // The arrow dims and one pixel runs down its shaft.
        if (x == 3) return 0.5 + 0.5 * (1 - (y - fall).abs()).clamp(0.0, 1.0);
        return 0.5;
      }
      return 1;
    },
  );
}

/// The larger dot illustrations for empty states, errors and onboarding.
enum DotScene {
  /// Off-white dots stream into a tray: nothing saved yet.
  inbox,

  /// An empty shelf of dotted slots with one tile dropping in.
  shelf,

  /// Two dark rails, each led by an off-white head: two at a time, ready.
  lanes,

  /// A lens of dots scanning an empty field: no match.
  search,

  /// A pink block coming apart into loose pixels: something failed.
  scatter,

  /// A dotted frame with a corner gone and its pixels drifting off: file missing.
  gone,

  /// A wave of dots running lilac to sky over a filling bar: saving carries on.
  flow,

  /// A mint check with pixels bursting out from it: saved.
  done,
}

/// A [scene] on a 28 × 16 grid of dots, with a faint field of unlit dots
/// fading out from the middle. Moves slowly; holds a still frame with reduced
/// motion and whenever its tab's tickers are off.
class DotArt extends StatefulWidget {
  const DotArt(this.scene, {super.key, this.width = 300, this.field = true, this.frame});

  final DotScene scene;
  final double width;

  /// Draw the faint dot field behind the scene.
  final bool field;

  /// A fixed time 0…1, for previews; null animates.
  final double? frame;

  static const cols = 28, rows = 16;

  @override
  State<DotArt> createState() => _DotArtState();
}

class _DotArtState extends State<DotArt> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Duration(milliseconds: _period(widget.scene)));

  static int _period(DotScene s) => switch (s) {
    DotScene.inbox => 5600,
    DotScene.flow => 6000,
    DotScene.search => 7200,
    DotScene.shelf => 6000,
    DotScene.done => 6400,
    _ => 6000,
  };

  /// A good-looking still for each scene.
  static double _rest(DotScene s) => switch (s) {
    DotScene.inbox => 0.3,
    DotScene.shelf => 0.62,
    DotScene.search => 0.25,
    DotScene.done => 0.35,
    _ => 0.4,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.frame != null || reduceMotion(context)) {
      _c.stop();
      _c.value = widget.frame ?? _rest(widget.scene);
    } else if (!_c.isAnimating) {
      _c.value = _rest(widget.scene);
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  // One controller drives the painter's repaint directly: no rebuild per frame.
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size(widget.width, widget.width * DotArt.rows / DotArt.cols),
        painter: DotScenePainter.animated(widget.scene, _c, field: widget.field),
      ),
    ),
  );
}

/// Draws a [DotScene] at time [t] (0…1). Moving dots sit at fractional cells
/// and edge dots light in part, so motion is continuous at any frame rate
/// instead of hopping a whole cell at a time. The faint field is recorded once
/// per size; the cell buffers and paints are reused between frames.
class DotScenePainter extends CustomPainter {
  DotScenePainter(this.scene, double t, {this.field = true}) : _t = t, _anim = null;

  /// Repaints as [anim] ticks, without the widget rebuilding.
  DotScenePainter.animated(this.scene, Animation<double> anim, {this.field = true}) : _t = 0, _anim = anim, super(repaint: anim);

  final DotScene scene;
  final double _t;
  final Animation<double>? _anim;
  final bool field;

  double get t => _anim?.value ?? _t;

  /// The dots [scene] puts at time [t], for tests: (x, y, brightness), cells first.
  @visibleForTesting
  static List<(double, double, double)> dotsAt(DotScene scene, double t) {
    _v.fillRange(0, _v.length, 0);
    _nFree = 0;
    DotScenePainter(scene, t)._scene(t);
    return [
      for (var i = 0; i < _v.length; i++)
        if (_v[i] > 0) ((i % _cols).toDouble(), (i ~/ _cols).toDouble(), _v[i]),
      for (var i = 0; i < _nFree; i++) (_free[i * 3], _free[i * 3 + 1], _free[i * 3 + 2]),
    ];
  }

  static const _cols = DotArt.cols, _rows = DotArt.rows;

  // Grid cells: brightness and colour, merged by the brightest.
  static final _v = Float64List(_cols * _rows);
  static final _col = List<Color>.filled(_cols * _rows, Tone.text);
  // Dots between cells: x, y, brightness, and their colours.
  static const _maxFree = 160;
  static final _free = Float64List(_maxFree * 3);
  static final _freeCol = List<Color>.filled(_maxFree, Tone.text);
  static int _nFree = 0;

  static final _paint = Paint();
  static ui.Picture? _field;
  static Size? _fieldSize;

  static void _lit(int x, int y, double v, Color c) {
    if (x < 0 || y < 0 || x >= _cols || y >= _rows || v <= 0.02) return;
    final i = y * _cols + x;
    if (_v[i] < v) {
      _v[i] = min(v, 1);
      _col[i] = c;
    }
  }

  /// A dot at a fractional cell, for anything that moves.
  static void _drop(double x, double y, double v, Color c) {
    if (v <= 0.02 || _nFree >= _maxFree || x < -0.5 || y < -0.5 || x > _cols - 0.5 || y > _rows - 0.5) return;
    _free[_nFree * 3] = x;
    _free[_nFree * 3 + 1] = y;
    _free[_nFree * 3 + 2] = min(v, 1);
    _freeCol[_nFree] = c;
    _nFree++;
  }

  @override
  void paint(Canvas canvas, Size size) {
    _v.fillRange(0, _v.length, 0);
    _nFree = 0;
    _scene(t);

    final cell = min(size.width / _cols, size.height / _rows);
    final ox = (size.width - cell * _cols) / 2, oy = (size.height - cell * _rows) / 2;

    if (field) {
      if (_field == null || _fieldSize != size) {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        final p = Paint();
        for (var y = 0; y < _rows; y++) {
          for (var x = 0; x < _cols; x++) {
            final d = Offset((x - (_cols - 1) / 2) / (_cols / 2), (y - (_rows - 1) / 2) / (_rows / 2)).distance;
            if (d > 1) continue;
            p.color = Tone.text3.withValues(alpha: 0.26 * (1 - d) + 0.04);
            c.drawCircle(Offset(ox + (x + 0.5) * cell, oy + (y + 0.5) * cell), cell * 0.11, p);
          }
        }
        _field?.dispose();
        _field = rec.endRecording();
        _fieldSize = size;
      }
      // A lit cell (at least 0.3 of a cell) covers its field dot (0.22).
      canvas.drawPicture(_field!);
    }

    void draw(double cx, double cy, double v, Color colour) {
      final s = cell * (0.3 + 0.48 * v);
      _paint.color = Color.lerp(Tone.track, colour, 0.35 + 0.65 * v)!;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, cy), width: s, height: s), Radius.circular(s * 0.28)), _paint);
    }

    for (var i = 0; i < _v.length; i++) {
      final v = _v[i];
      if (v <= 0) continue;
      draw(ox + (i % _cols + 0.5) * cell, oy + (i ~/ _cols + 0.5) * cell, v, _col[i]);
    }
    for (var i = 0; i < _nFree; i++) {
      draw(ox + (_free[i * 3] + 0.5) * cell, oy + (_free[i * 3 + 1] + 0.5) * cell, _free[i * 3 + 2], _freeCol[i]);
    }
  }

  void _scene(double t) {
    final wave = 2 * pi * t;
    const lit = _lit, drop = _drop;
    int hash(int a, int b) {
      var h = a * 374761393 + b * 668265263;
      h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
      return h >> 8;
    }

    switch (scene) {
      case DotScene.inbox:
        // The tray: the resting grey, a U open at the top.
        for (var x = 6; x <= 21; x++) {
          lit(x, 14, 1, dotGrey);
        }
        for (var y = 10; y <= 13; y++) {
          lit(6, y, 1, dotGrey);
          lit(21, y, 1, dotGrey);
        }
        // What has landed, off-white, with the logo's one mint pixel on top.
        for (var i = 0; i < 14; i++) {
          lit(7 + i, 13, 0.62 + 0.3 * ((i * 7) % 5) / 4, Tone.text);
          if (i > 1 && i < 11 && i.isOdd) lit(7 + i, 12, 0.6, Tone.text);
        }
        lit(13, 11, 1, Tone.mint);
        // Three streams falling in, two dots wide: each drop a lit head with a
        // fading tail, sliding smoothly (not cell by cell) and easing out as
        // it reaches what has landed.
        for (final (x, phase) in const [(9, 0.0), (13, 0.37), (17, 0.68)]) {
          final floor = x == 13 ? 10.0 : 11.0;
          for (final offset in const [0.0, 0.5]) {
            final head = ((t + phase + offset) % 1) * 16 - 4;
            for (var k = 0; k < 5; k++) {
              final y = head - k * 0.9;
              if (y > floor || y < -0.5) continue;
              final land = ((floor - y) / 1.2).clamp(0.0, 1.0);
              final v = const [1.0, 0.7, 0.45, 0.25, 0.12][k] * land;
              drop(x.toDouble(), y, v, Tone.text);
              drop(x + 1.0, y, v * 0.85, Tone.text);
            }
          }
        }
      case DotScene.shelf:
        for (var x = 2; x <= 25; x++) {
          lit(x, 13, 1, dotGrey);
        }
        // Three empty slots as dotted outlines.
        for (final x0 in const [3, 10, 17]) {
          for (var x = x0; x <= x0 + 5; x++) {
            for (var y = 6; y <= 12; y++) {
              final edge = x == x0 || x == x0 + 5 || y == 6;
              if (edge) lit(x, y, 0.34, Tone.text3);
            }
          }
        }
        // A video tile drops into the first slot, holds, then fades.
        final fall = Curves.easeInCubic.transform((t / 0.35).clamp(0.0, 1.0));
        final fade = Curves.easeInOutSine.transform((t / 0.1).clamp(0.0, 1.0)) * Curves.easeInOutSine.transform(1 - ((t - 0.82) / 0.16).clamp(0.0, 1.0));
        final dy = (1 - fall) * 7;
        for (var x = 4; x <= 7; x++) {
          for (var y = 8; y <= 12; y++) {
            drop(x.toDouble(), y - dy, fade * (y == 8 ? 1 : 0.78), Tone.text);
          }
        }
      case DotScene.lanes:
        // Two at a time, ready: two dark rails, each with the same off-white
        // 3 × 3 head at its start. The heads breathe slowly, together.
        final v = 0.86 + 0.14 * sin(wave);
        for (final y in const [5, 10]) {
          for (var x = 7; x <= 24; x++) {
            lit(x, y, 1, const Color(0xFF2A2A2E));
          }
          for (var dx = 0; dx < 3; dx++) {
            for (var dy = -1; dy <= 1; dy++) {
              lit(3 + dx, y + dy, v, Tone.text);
            }
          }
        }
      case DotScene.search:
        // A lens sweeping back and forth: each dot lights by how near it is
        // to the ring, so the ring glides between cells.
        final cx = 8 + 11 * (0.5 - 0.5 * cos(wave)), cy = 6.5;
        for (var y = 0; y < _rows; y++) {
          for (var x = 0; x < _cols; x++) {
            final d = sqrt(pow(x - cx, 2) + pow(y - cy, 2));
            lit(x, y, 0.95 * (1 - (d - 3.6).abs() / 0.9).clamp(0.0, 1.0), Tone.text2);
          }
        }
        for (var i = 0; i < 3; i++) {
          drop(cx + 3.2 + i, cy + 3.2 + i, 0.95, Tone.text2);
        }
      case DotScene.scatter:
        // The left half holds; the right half breaks off in loose pixels.
        final breath = 0.9 + 0.1 * sin(wave);
        for (var i = 0; i < 8; i++) {
          for (var j = 0; j < 8; j++) {
            final colour = Color.lerp(Blend.failed[0], Blend.failed[1], (i + j) / 14)!;
            if (i < 4) {
              lit(7 + i, 4 + j, 1, colour);
              continue;
            }
            final k = (i - 3) / 4;
            final h = hash(i, j);
            if (h % 7 == 0 && i > 5) continue;
            final push = pow(k, 1.4) * 10 * breath + (h % 3);
            final jitter = ((h ~/ 3) % 5 - 2) * k * 1.4;
            drop(7 + i + push, 4 + j + jitter, 1 - 0.62 * k, colour);
          }
        }
      case DotScene.gone:
        // A frame with its top-right corner gone; those pixels drift off.
        for (var x = 6; x <= 21; x++) {
          for (var y = 3; y <= 12; y++) {
            final edge = x == 6 || x == 21 || y == 3 || y == 12;
            if (!edge) continue;
            if (x >= 15 && y <= 7) continue;
            lit(x, y, 0.62, Tone.text3);
          }
        }
        for (final (i, (x, y)) in const [(15, 3), (17, 3), (19, 3), (21, 3), (21, 5), (21, 7), (18, 3), (21, 4)].indexed) {
          final drift = (t + i * 0.125) % 1;
          drop(x + drift * 5, y - drift * 3, 0.7 * sin(pi * drift), Tone.text2);
        }
      case DotScene.flow:
        // A wave of dot columns running left to right, lilac to sky. Each
        // column's height is continuous: its edge dots light in part, so the
        // wave rolls instead of stepping a row at a time.
        for (var x = 2; x <= 25; x++) {
          final colour = Color.lerp(Blend.saving[0], Blend.saving[1], (x - 2) / 23)!;
          final h = 4.4 * (0.5 + 0.5 * sin(x * 0.62 - wave)) * (0.45 + 0.55 * (0.5 + 0.5 * sin(x * 0.23 + 1)));
          final reach = h.ceil() + 1;
          for (var k = -reach; k <= reach; k++) {
            lit(x, 7 + k, (h + 0.6 - k.abs()).clamp(0.0, 1.0), colour);
          }
        }
      case DotScene.done:
        // A two-pixel-thick check.
        const pts = [(8.0, 8.0), (11.0, 11.0), (19.0, 3.0)];
        for (var s = 0; s < 2; s++) {
          final (x0, y0) = pts[s];
          final (x1, y1) = pts[s + 1];
          final n = ((x1 - x0).abs()).round();
          for (var i = 0; i <= n; i++) {
            final x = (x0 + (x1 - x0) * i / n).round(), y = (y0 + (y1 - y0) * i / n).round();
            lit(x, y, 1, Hue.done);
            lit(x, y + 1, 1, Hue.done);
          }
        }
        // A ring of short sparks bursting out from it, then fading.
        final burst = Curves.easeOutCubic.transform((t / 0.6).clamp(0.0, 1.0));
        final fade = Curves.easeInOutSine.transform((t / 0.12).clamp(0.0, 1.0)) * Curves.easeInOutSine.transform(1 - ((t - 0.45) / 0.45).clamp(0.0, 1.0));
        for (var r = 0; r < 10; r++) {
          final a = r * 2 * pi / 10 + 0.3;
          for (var k = 0; k < 2; k++) {
            final d = 6.5 + burst * 3 + k;
            drop(13.5 + cos(a) * d * 1.3, 7 + sin(a) * d * 0.72, fade * (k == 0 ? 0.9 : 0.45), Blend.done[1]);
          }
        }
    }
  }

  @override
  bool shouldRepaint(DotScenePainter old) => old.scene != scene || old._anim != _anim || old._t != _t || old.field != field;
}
