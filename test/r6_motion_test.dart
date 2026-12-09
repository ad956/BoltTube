import 'dart:ui' as ui;

import 'package:bolttube/ui/dot_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// How far t moves in one 60 fps frame for a scene that loops every [ms].
double _frame(int ms) => (1000 / 60) / ms;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the falling dots slide a little every frame instead of hopping a cell', () {
    // The head of the first stream (column 9, full brightness), over a second of frames.
    double? head(double t) {
      final ys = [for (final (x, y, v) in DotScenePainter.dotsAt(DotScene.inbox, t)) if (x == 9 && v > 0.95 && y > 0 && y < 8) y];
      return ys.isEmpty ? null : ys.reduce((a, b) => a < b ? a : b);
    }

    final step = _frame(2600);
    var moved = 0, still = 0;
    var worst = 0.0;
    for (var f = 0; f < 60; f++) {
      final a = head(0.1 + f * step), b = head(0.1 + (f + 1) * step);
      if (a == null || b == null || (b - a).abs() > 4) continue; // a new drop came in
      final d = (b - a).abs();
      worst = d > worst ? d : worst;
      d > 1e-6 ? moved++ : still++;
    }
    expect(still, 0, reason: 'a drop that stands still for a frame, then jumps, reads as stutter');
    expect(moved, greaterThan(20));
    expect(worst, lessThan(0.15), reason: 'cells per frame');
  });

  test('the onboarding wave changes a little each frame, never a whole row at once', () {
    final step = _frame(2400);
    var worst = 0.0;
    for (var f = 0; f < 144; f++) {
      Map<double, double> sums(double t) {
        final m = <double, double>{};
        for (final (x, _, v) in DotScenePainter.dotsAt(DotScene.flow, t)) {
          m[x] = (m[x] ?? 0) + v;
        }
        return m;
      }

      final a = sums(f * step), b = sums((f + 1) * step);
      for (final x in {...a.keys, ...b.keys}) {
        final d = ((a[x] ?? 0) - (b[x] ?? 0)).abs();
        if (d > worst) worst = d;
      }
    }
    // A column of the old wave gained or lost two whole dots (2.0) in one frame.
    expect(worst, lessThan(0.35));
  });

  test('a scene frame paints in well under a 60 fps frame', () {
    for (final scene in [DotScene.inbox, DotScene.flow]) {
      const size = Size(312, 178);
      final sw = Stopwatch();
      const frames = 600;
      for (var f = 0; f < frames + 60; f++) {
        if (f == 60) sw.start(); // after warm-up
        final rec = ui.PictureRecorder();
        DotScenePainter(scene, (f % 156) / 156).paint(Canvas(rec), size);
        rec.endRecording().dispose();
      }
      final us = sw.elapsedMicroseconds / frames;
      // ignore: avoid_print
      print('${scene.name}: ${us.toStringAsFixed(0)} us per frame to record (test VM, JIT)');
      expect(us, lessThan(4000));
    }
  });
}
