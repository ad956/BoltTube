// Round-5 phase 2p: the 2o critique's fixes, laid out on one board. The
// renders come from r5_2n_test, r5_2o_test (splash), r5_features_test
// (widget, share card), r5_phase2_test (Settings, Convert), icon_check_test
// and r5_board_test (Home), each run with SHOTS_DIR=../docs/r5/2p.
// Run with: flutter test test/r5_2p_test.dart --dart-define=SHOTS=true
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:bolttube/core/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/2p');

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

String _f(String name, [String size = '360x800']) => '$_out/${name}_$size.png';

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

/// docs/r5/phase2p-board-1.png, -2.png and so on, each no taller than 3200 px.
Future<void> _composeBoard() async {
  const gap = 24.0, margin = 48.0, labelH = 40.0, headH = 48.0, maxH = 3200.0, width = 2600.0;
  final blocks = <(String, int, List<(String, String)>)>[
    ('1 · All nine notification states with the bolt (MOCKS of the shade and lock screen)', 6, [
      ('Saving + done', _f('shade_downloading')), ('Paused', _f('shade_paused')), ('5 · Failed: the reason; done row filled', _f('shade_failed')),
      ('Converting, finishing', _f('shade_converting')), ('Media card + saving', _f('shade_playing')), ('Lock, playing', _f('lock_playing')),
      ('Lock, paused', _f('lock_paused')), ('4 · 1.3x shade: speed in the header', _f('shade_downloading_text130')), ('4 · 1.3x lock: nothing cut', _f('lock_playing_text130')),
    ]),
    ('1 · Widget (Flutter copy of the RemoteViews) · 7 · square-cell bolt at 12 x 16 dp', 6, [
      ('Saving, 360', _f('widget_saving')), ('Saving, 412', _f('widget_saving', '412x915')), ('Saving, 1.3x', _f('widget_saving_text130')),
      ('Last saved, 360', _f('widget_last')), ('Last saved, 412', _f('widget_last', '412x915')), ('Last saved, 1.3x', _f('widget_last_text130')),
      ('Empty, 360', _f('widget_empty')), ('Empty, 412', _f('widget_empty', '412x915')), ('Empty, 1.3x', _f('widget_empty_text130')),
    ]),
    ('2 · Splash: starts dim at the system size, one move after the tip lands', 9, [
      for (final (ms, what) in const [(0, 'dim, system size'), (300, 'one grey ripple'), (600, 'still in place'), (780, 'strike'), (970, '8-ray burst'), (1250, 'colour settles'), (1420, 'mint tip'), (1700, 'one move, name'), (2400, 'rest')])
        ('$ms ms · $what', '$_out/splash_${ms}_360x800.png'),
    ]),
    ('1 · Share card, Settings, About · 3 · Convert glyph · 6 · Reels / Story icons · Home', 6, [
      ('Share card', _f('share_ready')), ('Share card, 1.3x', _f('share_ready_text130')), ('Settings card', _f('settings')),
      ('About: licence page', _f('settings_licences')), ('Convert: own glyph, new icons', _f('convert_for')), ('Home header', _f('home_one')),
    ]),
    ('8 · Launcher dots at 0.46 of the pitch: 48 / 36 / 24 dp, themed, status bar, row of six', 1, [
      ('Icon sheet', _f('icon_check', '760x400')),
    ]),
  ];

  final images = <String, ui.Image>{};
  for (final (_, _, items) in blocks) {
    for (final (_, p) in items) {
      if (File(p).existsSync()) images[p] = await _img(p);
    }
  }

  final laid = <(double, List<(String, String, Rect)>, String)>[];
  for (final (title, cols, items) in blocks) {
    // A single wide sheet is shown at its own width, not stretched.
    final colW = cols == 1 ? 1520.0 : (width - margin * 2 - gap * (cols - 1)) / cols;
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

  final stem = '$_out/../phase2p-board';
  for (final (n, part) in parts.indexed) {
    final height = titleH + margin + [for (final i in part) laid[i].$1].fold(0.0, (a, b) => a + b) + margin;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFF0B0B0D));
    _text(canvas, 'BoltTube, phase 2p · fixes from the 2o critique · part ${n + 1} of ${parts.length}', const Offset(margin, margin), size: 40);
    _text(canvas, 'Numbers match the ranked fixes in 2o-critique.md. 360 x 800 unless marked. Shade, lock screen and widget are Flutter mocks, not phone screenshots.',
        const Offset(margin, margin + 54), size: 22, color: Tone.text2, weight: FontWeight.w400);
    var y = titleH + margin;
    for (final i in part) {
      final (h, cells, title) = laid[i];
      _text(canvas, title.toUpperCase(), Offset(margin, y), size: 22, color: Tone.accent, family: fontMono, weight: FontWeight.w500);
      for (final (label, path, r) in cells) {
        final rect = r.shift(Offset(0, y));
        _text(canvas, label, Offset(rect.left, rect.top - labelH + 8), size: cells.length >= 9 && r.width < 300 ? 16 : 20, color: Tone.text2, weight: FontWeight.w500);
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
