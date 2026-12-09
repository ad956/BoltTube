// Renders the round-5 phase-2k nav bar close-ups and its dot move frame by
// frame, then lays out every 2k render on a board in parts.
// The screens themselves come from r5_board_test, r5_phase2_test and
// r5_features_test run with SHOTS_DIR=../docs/r5/2k.
// Run with: flutter test test/r5_2k_test.dart --dart-define=SHOTS=true
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:bolttube/core/theme.dart' show buildTheme;
import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/ui/dot_art.dart';
import 'package:bolttube/ui/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/2k');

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

Future<void> _capture(WidgetTester tester, String file) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('$_out/$file.png');
    await out.create(recursive: true);
    await out.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Widget _frame(Widget child, {double textScale = 1}) => RepaintBoundary(
  key: const ValueKey('shot'),
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    builder: (context, c) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: c!),
    home: Scaffold(backgroundColor: Tone.page, body: Center(child: child)),
  ),
);

void _view(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

class _Nav extends StatefulWidget {
  const _Nav({required this.index});

  final int index;
  @override
  State<_Nav> createState() => _NavState();
}

class _NavState extends State<_Nav> {
  @override
  Widget build(BuildContext context) => NavBar(index: widget.index, onTap: (_) {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  // Each tab active, then Home active while two download (Queue runs the sweep),
  // then Queue active while downloading; at 1x and 1.3x text.
  for (final (scale, suffix) in [(1.0, ''), (1.3, '_text130')]) {
    for (final width in [360.0, 412.0]) {
      if (scale != 1 && width != 360) continue;
      testWidgets('nav $width $scale', (tester) async {
        _view(tester, Size(width, 520));
        await tester.pumpWidget(_frame(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 4; i++) ...[NavBar(index: i, onTap: (_) {}), const SizedBox(height: 14)],
              NavBar(index: 0, onTap: (_) {}, busy: true, count: 2),
              const SizedBox(height: 14),
              NavBar(index: 1, onTap: (_) {}, busy: true, count: 2),
            ],
          ),
          textScale: scale,
        ));
        await tester.pump(const Duration(milliseconds: 300));
        await _capture(tester, 'nav$suffix${'_${width.toInt()}x520'}');
      }, skip: !_enabled);
    }
  }

  // The dot move from Home to Library, captured as it plays.
  testWidgets('nav move', (tester) async {
    _view(tester, const Size(412, 96));
    await tester.pumpWidget(_frame(const _Nav(index: 0)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(_frame(const _Nav(index: 2)));
    for (final (i, ms) in [0, 70, 70, 70, 120].indexed) {
      await tester.pump(Duration(milliseconds: ms));
      await _capture(tester, 'nav_move_${i}_412x96');
    }
  }, skip: !_enabled);

  // Every dot illustration and badge, still frames, for the art sheet.
  testWidgets('art', (tester) async {
    _view(tester, const Size(412, 1400));
    await tester.pumpWidget(_frame(
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final s in DotScene.values)
                  Container(
                    decoration: BoxDecoration(border: Border.all(color: Tone.hairline), borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: [
                        DotArt(s, width: 168, frame: null),
                        Text(s.name.toUpperCase(), style: Txt.tag),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final s in DotState.values)
                  Column(
                    children: [
                      DotBadge(state: s, size: 56),
                      const SizedBox(height: 6),
                      Text(s.name.toUpperCase(), style: Txt.tag),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 800));
    await _capture(tester, 'art_412x1400');
  }, skip: !_enabled);

  testWidgets('board', (tester) async {
    await tester.runAsync(_composeBoard);
  }, skip: !_enabled, timeout: const Timeout(Duration(minutes: 3)));
}

// ---------------------------------------------------------------------------
// Board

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

/// Parts no taller than 3000 px, so each opens on its own:
/// docs/r5/phase2k-board-1.png, -2.png and so on.
Future<void> _composeBoard() async {
  const gap = 24.0, margin = 48.0, labelH = 40.0, headH = 48.0, maxH = 3000.0, width = 2600.0;
  String f(String name, [String size = '360x800']) => '$_out/${name}_$size.png';
  // (heading, columns, items)
  final blocks = <(String, int, List<(String, String)>)>[
    ('1 · Floating tab bar: each tab, then Home and Queue while two download (saving sweep)', 6, [
      ('360', f('nav', '360x520')), ('412', f('nav', '412x520')), ('360, 1.3x text', f('nav_text130', '360x520')),
      ('Home, saving', f('home_one')), ('Home, empty', f('home_empty')), ('Home, 412', f('home_one', '412x915')),
    ]),
    ('1 · The dot move, Home to Library, as it plays (0, 70, 140, 210, 330 ms)', 5, [
      for (var i = 0; i < 5; i++) ('Frame ${i + 1}', f('nav_move_$i', '412x96')),
    ]),
    ('2 · Home: more states and sizes', 8, [
      ('Saving, 1.3x', f('home_text130')), ('Three saving', f('home_many')), ('Empty, 412', f('home_empty', '412x915')), ('Empty, 1.3x', f('home_empty_text130')),
      ('Copied link', f('home_copied')), ('Just saved', f('home_done')), ('Just saved, 1.3x', f('home_done_text130')), ('Stopped', f('home_failed')),
    ]),
    ('3 · Onboarding', 6, [
      ('Welcome', f('onboarding_0')), ('Keeps going', f('onboarding_1')), ('Share', f('onboarding_2')),
      ('Welcome, 1.3x', f('onboarding_0_text130')), ('Keeps going, 1.3x', f('onboarding_1_text130')), ('Share, 1.3x', f('onboarding_2_text130')),
    ]),
    ('4 · Empty states and the end of each list above the bar', 8, [
      ('Queue empty', f('queue_empty')), ('Library empty', f('library_empty')), ('No match', f('library_nomatch')), ('Nothing ready', f('library_ready_empty')),
      ('Queue', f('queue')), ('Library, end', f('library_end')), ('Settings, end', f('settings_about')), ('Settings, 1.3x', f('settings_text130')),
    ]),
    ('5 · Errors, loading, share card, widget', 8, [
      ('Player: can\u2019t play', f('player_error')), ('Player: file gone', f('player_gone')), ('Sheet: reading', f('sheet_loading')), ('Sheet: error', f('sheet_error')),
      ('Share: no link', f('share_nolink')), ('Share: error', f('share_error')), ('Widget saving', f('widget_saving')), ('Widget empty', f('widget_empty')),
    ]),
    ('All dot illustrations and state badges', 4, [('Art sheet', f('art', '412x1400')), ('Paused (Home)', f('home_paused')), ('Queue paused', f('queue_paused'))]),
    ('Audit 1, 3, 8 · Sheet colours, loading, size card; player gaps, seek head, cover', 8, [
      ('Sheet video', f('sheet_video')), ('Sheet, 1.3x', f('sheet_text130')), ('Clip slider', f('sheet_options')), ('Sheet loading', f('sheet_loading')),
      ('Player video', f('player_video')), ('Player video, 412', f('player_video', '412x915')), ('Player audio', f('player_audio')), ('Audio, 1.3x', f('player_audio_text130')),
    ]),
    ('Audit 1 · Convert: pick, convert for, 1.3x, the snackbar it leaves', 8, [
      ('Pick a video', f('convert_pick')), ('Convert for', f('convert_for')), ('Convert for, 1.3x', f('convert_for_text130')), ('Snackbar', f('convert_snackbar')),
      ('Convert for, 412', f('convert_for', '412x915')), ('Share: reading', f('share_reading')), ('Share: ready', f('share_ready')), ('Widget last saved', f('widget_last')),
    ]),
    ('Audit 7 · Settings engine card and quality picker', 8, [
      ('Settings', f('settings')), ('Starting', f('settings_loading')), ('Engine error', f('settings_error')), ('Quality picker', f('settings_choice')),
      ('Picker, 1.3x', f('settings_choice_text130')), ('Settings, 412', f('settings', '412x915')),
    ]),
    ('Audit 5, 6 · Launcher icon, themed y alone, solid status y', 2, [('Icon check', f('icon_check', '1100x1140'))]),
  ];

  final images = <String, ui.Image>{};
  for (final (_, _, items) in blocks) {
    for (final (_, p) in items) {
      if (File(p).existsSync()) images[p] = await _img(p);
    }
  }

  // Lay each block out from y = 0.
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

  final stem = '$_out/../phase2k-board';
  for (final (n, part) in parts.indexed) {
    final height = titleH + margin + [for (final i in part) laid[i].$1].fold(0.0, (a, b) => a + b) + margin;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFF0B0B0D));
    _text(canvas, 'BoltTube redesign, phase 2k · part ${n + 1} of ${parts.length}', const Offset(margin, margin), size: 40);
    _text(canvas, 'Floating tab bar with a dot marker; the character replaced by dot illustrations. 360 x 800 unless marked.', const Offset(margin, margin + 54),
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
