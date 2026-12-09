// Round-5 phase 2o: the bolt. Renders the splash at its beats and lays out the
// board with the icon sheet (icon_check_test), the notification mock
// (r5_2n_test) and Home (r5_board_test), each run with SHOTS_DIR=../docs/r5/2o.
// Run with: flutter test test/r5_2o_test.dart --dart-define=SHOTS=true
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:bolttube/core/theme.dart' show buildTheme;
import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/ui/screens/splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/2o');

/// The beats, in seconds, with what each shows.
const _beats = [
  (0.0, 'hand-off: dim, system size'),
  (0.3, 'one grey ripple'),
  (0.6, 'bolt in dim dots'),
  (0.78, 'strike, top to tip'),
  (0.97, 'chalk, 8-ray burst'),
  (1.25, 'colour settles'),
  (1.42, 'mint tip pops'),
  (1.7, 'one move up, name in'),
  (2.4, 'name, hold, Home'),
];

String _ms(double s) => '${(s * 1000).round()} ms';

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

  for (final (s, _) in _beats) {
    testWidgets('splash ${_ms(s)}', (tester) async {
      tester.view
        ..physicalSize = const Size(360, 800) * 2
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: SplashScreen(onDone: () {}, progress: s)),
        ),
      );
      await tester.pump();
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final f = File('$_out/splash_${(s * 1000).round()}_360x800.png');
        await f.create(recursive: true);
        await f.writeAsBytes(bytes!.buffer.asUint8List());
      });
    }, skip: !_enabled);
  }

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

/// docs/r5/phase2o-board-1.png (and -2 if it grows past 3200 px).
Future<void> _composeBoard() async {
  const gap = 24.0, margin = 48.0, labelH = 40.0, headH = 48.0, maxH = 3200.0, width = 2600.0;
  final blocks = <(String, int, List<(String, String)>)>[
    ('Launcher 48 / 36 / 24 dp on dark and light, themed dark and light, status bar, row of six', 1, [
      ('Icon sheet (adaptive mask on black; themed from the monochrome layer)', '$_out/icon_check_760x400.png'),
    ]),
    ('Splash, 2.4 s · tap skips · reduced motion shows the last frame', 8, [
      for (final (s, what) in _beats) ('${_ms(s)} · $what', '$_out/splash_${(s * 1000).round()}_360x800.png'),
    ]),
    ('Notification (MOCK of the shade), Home header, Convert icons without play marks', 5, [
      ('Shade mock: the new small icon', '$_out/shade_downloading_360x800.png'),
      ('Lock screen mock: media + download', '$_out/lock_playing_360x800.png'),
      ('Home, header bolt', '$_out/home_one_360x800.png'),
      ('Home, 412', '$_out/home_one_412x915.png'),
      ('Convert: no play marks', '$_out/convert_for_360x800.png'),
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

  final stem = '$_out/../phase2o-board';
  for (final (n, part) in parts.indexed) {
    final height = titleH + margin + [for (final i in part) laid[i].$1].fold(0.0, (a, b) => a + b) + margin;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFF0B0B0D));
    _text(canvas, 'BoltTube, phase 2o · the pixel bolt · part ${n + 1} of ${parts.length}', const Offset(margin, margin), size: 40);
    _text(canvas, 'The bolt from docs/r5/logo-r3, dot for dot, replaces the "y" everywhere. 360 x 800 unless marked. Shade and lock screen are mocks.',
        const Offset(margin, margin + 54), size: 22, color: Tone.text2, weight: FontWeight.w400);
    var y = titleH + margin;
    for (final i in part) {
      final (h, cells, title) = laid[i];
      _text(canvas, title.toUpperCase(), Offset(margin, y), size: 22, color: Tone.accent, family: fontMono, weight: FontWeight.w500);
      for (final (label, path, r) in cells) {
        final rect = r.shift(Offset(0, y));
        _text(canvas, label, Offset(rect.left, rect.top - labelH + 8), size: cells.length >= 8 ? 18 : 21, color: Tone.text2, weight: FontWeight.w500);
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
