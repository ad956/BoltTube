// Lays out the round-5 phase-2l renders on a board. The screens come from
// r5_board_test, r5_phase2_test, r5_features_test, r5_2k_test (art) and
// icon_check_test run with SHOTS_DIR=../docs/r5/2l.
// Run with: flutter test test/r5_2l_test.dart --dart-define=SHOTS=true
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:bolttube/core/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/2l');

Future<void> _loadFonts() async {
  final geist = FontLoader('Geist');
  for (final w in ['Regular', 'Medium', 'SemiBold']) {
    geist.addFont(rootBundle.load('assets/fonts/Geist-$w.ttf'));
  }
  await geist.load();
  final mono = FontLoader('GeistMono');
  for (final w in ['Regular', 'Medium']) {
    mono.addFont(rootBundle.load('assets/fonts/GeistMono-$w.ttf'));
  }
  await mono.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  testWidgets('board', (tester) async {
    await tester.runAsync(_composeBoard);
  }, skip: !_enabled, timeout: const Timeout(Duration(minutes: 3)));
}

Future<ui.Image> _img(String path) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  return (await codec.getNextFrame()).image;
}

void _text(Canvas canvas, String s, Offset at, {double size = 28, Color color = Tone.text, FontWeight weight = FontWeight.w600, String family = fontUi}) {
  final b = ui.ParagraphBuilder(ui.ParagraphStyle(fontFamily: family, fontSize: size, fontWeight: weight))
    ..pushStyle(ui.TextStyle(color: color, fontFamily: family, fontSize: size, fontWeight: weight))
    ..addText(s);
  final p = b.build()..layout(const ui.ParagraphConstraints(width: 3000));
  canvas.drawParagraph(p, at);
}

/// Parts no taller than 3000 px: docs/r5/phase2l-board-1.png, -2.png and so on.
Future<void> _composeBoard() async {
  const gap = 24.0, margin = 48.0, labelH = 40.0, headH = 48.0, maxH = 3000.0, width = 2600.0;
  String f(String name, [String size = '360x800']) => '$_out/${name}_$size.png';
  final blocks = <(String, int, List<(String, String)>)>[
    ('1, 5 · Convert note floats 12 dp over the tab bar; the waiting conversion has no saving colours', 6, [
      ('Snackbar, 360', f('convert_snackbar')), ('Snackbar, 412', f('convert_snackbar', '412x915')), ('Snackbar, 1.3x', f('convert_snackbar_text130')),
      ('Saving (kept)', f('home_one')), ('Paused (kept)', f('home_paused')), ('Three saving', f('home_many')),
    ]),
    ('2 · Player: seek 24 dp under the buttons, gaps shared; a wide cover in its own shape', 6, [
      ('Video, 360', f('player_video')), ('Video, 412', f('player_video', '412x915')), ('Audio, 360', f('player_audio')),
      ('Audio, 412', f('player_audio', '412x915')), ('Audio, 1.3x', f('player_audio_text130')), ('Opening', f('player_loading')),
    ]),
    ('3 · Widget: two-cell empty state; last saved with its date', 6, [
      ('Empty, 360', f('widget_empty')), ('Empty, 412', f('widget_empty', '412x915')), ('Empty, 1.3x', f('widget_empty_text130')),
      ('Last saved', f('widget_last')), ('Last saved, 1.3x', f('widget_last_text130')), ('Saving (kept)', f('widget_saving')),
    ]),
    ('6, 7 · Home empty centred; Queue empty with two lane heads', 6, [
      ('Home empty, 360', f('home_empty')), ('Home empty, 412', f('home_empty', '412x915')), ('Home empty, 1.3x', f('home_empty_text130')),
      ('Queue empty, 360', f('queue_empty')), ('Queue empty, 412', f('queue_empty', '412x915')), ('Queue (kept)', f('queue')),
    ]),
    ('4 · Launcher icon: the y alone, mint hook pixel, 1.5 dp gaps', 2, [('Icon check', f('icon_check', '1100x1140')), ('Dot illustrations', f('art', '412x1400'))]),
  ];

  final images = <String, ui.Image>{};
  for (final (_, _, items) in blocks) {
    for (final (_, p) in items) {
      if (File(p).existsSync()) images[p] = await _img(p);
    }
  }

  final laid = <(double, List<(String, String, Rect)>, String)>[];
  for (final (title, cols, items) in blocks) {
    final colW = (width - margin * 2 - gap * (cols - 1)) / cols;
    final cells = <(String, String, Rect)>[];
    var y = headH + labelH, rowH = 0.0;
    for (final (i, (label, path)) in items.indexed) {
      if (i > 0 && i % cols == 0) {
        y += rowH + labelH + gap;
        rowH = 0;
      }
      final im = images[path];
      final h = im == null ? colW * 800 / 360 : im.height * colW / im.width;
      cells.add((label, path, Rect.fromLTWH(margin + (i % cols) * (colW + gap), y, colW, h)));
      rowH = max(rowH, h);
    }
    laid.add((y + rowH + gap * 1.5, cells, title));
  }

  const titleH = 130.0;
  final parts = <List<int>>[[]];
  var used = titleH + margin;
  for (final (i, (h, _, _)) in laid.indexed) {
    if (parts.last.isNotEmpty && used + h + margin > maxH) {
      parts.add([]);
      used = titleH + margin;
    }
    parts.last.add(i);
    used += h;
  }

  final stem = '$_out/../phase2l-board';
  for (final (n, part) in parts.indexed) {
    final height = titleH + margin + [for (final i in part) laid[i].$1].fold(0.0, (a, b) => a + b) + margin;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFF0B0B0D));
    _text(canvas, 'BoltTube redesign, phase 2l · part ${n + 1} of ${parts.length}', const Offset(margin, margin), size: 40);
    _text(canvas, 'The seven 2k items under 9, fixed. Numbers match the 2k critique. 360 x 800 unless marked.', const Offset(margin, margin + 54),
        size: 22, color: Tone.text2, weight: FontWeight.w400);
    var y = titleH + margin;
    for (final i in part) {
      final (h, cells, title) = laid[i];
      _text(canvas, title.toUpperCase(), Offset(margin, y), size: 22, color: Tone.accent, family: fontMono, weight: FontWeight.w500);
      for (final (label, path, r) in cells) {
        final rect = r.shift(Offset(0, y));
        _text(canvas, label, Offset(rect.left, rect.top - labelH + 8), size: 21, color: Tone.text2, weight: FontWeight.w500);
        final im = images[path];
        if (im == null) {
          canvas.drawRect(rect, Paint()..color = Tone.surface2);
          _text(canvas, 'missing', rect.center, size: 22, color: Tone.error);
          continue;
        }
        canvas.drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), rect, Paint()..filterQuality = FilterQuality.medium);
        canvas.drawRect(rect, Paint()
          ..color = Tone.hairline
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
      }
      y += h;
    }
    final board = await recorder.endRecording().toImage(width.round(), height.round());
    final bytes = await board.toByteData(format: ui.ImageByteFormat.png);
    await File('$stem-${n + 1}.png').writeAsBytes(bytes!.buffer.asUint8List());
  }
}
