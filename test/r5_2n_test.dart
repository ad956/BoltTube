// Round-5 phase 2n: MOCK renders of the download and playback notifications
// in the shade and on the lock screen (test/support/shade_mock.dart), and the
// board that lays them out. A test cannot draw Android's own notifications.
// Run with: flutter test test/r5_2n_test.dart --dart-define=SHOTS=true
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:bolttube/core/theme.dart' show buildTheme;
import 'package:bolttube/core/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shade_mock.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/2n');
const _thumbs = 'scratch/thumbs';

String? _thumb(String name) {
  final f = File('$_thumbs/$name.jpg');
  return f.existsSync() ? f.absolute.path : null;
}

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
  // Material icons for the system glyphs (wifi, battery, media buttons).
  await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}

// The strings DownloadWorker.kt builds (statusLine, R.string.*).
const _title = 'Tears of Steel';
const _audio = 'Elephants Dream, score';

// At 1.3x text and up, DownloadWorker moves the speed to the sub text in the header.
Widget _downloading({bool expanded = true, bool top = true, bool bottom = true, bool large = false}) => DownloadCardMock(
  colour: sysSaving,
  title: _title,
  // No-break spaces inside each fact, as DownloadWorker.statusLine writes them.
  text: large ? '62% · 0:42\u00A0left' : '62% · 0:42\u00A0left · 3.1\u00A0MB/s',
  sub: large ? '3.1\u00A0MB/s' : null,
  percent: 62,
  still: _thumb('tos_wide'),
  actions: const ['Pause', 'Cancel'],
  expanded: expanded,
  top: top,
  bottom: bottom,
);

Widget _done({String title = 'Elephants Dream', String thumb = 'elephants', String when = '2m'}) => DownloadCardMock(
  colour: sysDone,
  title: title,
  text: 'Saved to Movies/BoltTube',
  still: _thumb(thumb),
  actions: const ['Open'],
  when: when,
);

Widget _media({bool playing = true}) => MediaCardMock(
  title: _audio,
  artist: 'Jan Morgenstern',
  cover: _thumb('elephants'),
  position: const Duration(minutes: 1, seconds: 12),
  length: const Duration(minutes: 3, seconds: 12),
  playing: playing,
);

Map<String, Widget> _frames({bool large = false}) => {
  'shade_downloading': ShadeMock(cards: [_downloading(large: large), _done()], icons: const [sysSaving, sysDone]),
  'shade_paused': ShadeMock(
    icons: const [sysPaused],
    cards: [
      DownloadCardMock(colour: sysPaused, title: _title, text: 'Paused at 62%', still: _thumb('tos_wide'), actions: const ['Resume', 'Cancel']),
    ],
  ),
  'shade_failed': ShadeMock(
    icons: const [sysFailed, sysDone],
    cards: [
      // The reason uses the app's own words (DownloadWorker.failReason).
      DownloadCardMock(colour: sysFailed, title: 'Tears of Steel', text: "Couldn't save: video is private or removed", still: _thumb('tos_max'), actions: const ['Retry']),
      // SavingWidget.trimBars drops letterbox bars before the still is cached,
      // so the done row's still fills its frame like the saving row's.
      _done(title: 'Elephants Dream', thumb: 'elephants', when: '1h'),
    ],
  ),
  'shade_converting': ShadeMock(
    cards: [
      DownloadCardMock(colour: sysSaving, title: 'Tears of Steel', text: 'Converting · 48%', percent: 48, still: _thumb('tos_wide'), actions: const ['Cancel']),
      DownloadCardMock(colour: sysSaving, title: 'Elephants Dream', text: 'Finishing', indeterminate: true, still: _thumb('elephants'), actions: const ['Cancel'], when: '1m'),
    ],
  ),
  'shade_playing': ShadeMock(icons: const [sysSaving], cards: [_media(), _downloading(expanded: false)]),
  'lock_playing': LockMock(media: _media(), download: _downloading(expanded: false, large: large)),
  'lock_paused': LockMock(media: _media(playing: false)),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  for (final key in _frames().keys) {
    for (final (size, scale, suffix) in [(const Size(360, 800), 1.0, ''), if (key == 'shade_downloading' || key == 'lock_playing') (const Size(360, 800), 1.3, '_text130')]) {
      testWidgets('$key$suffix', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        // Decode the stills for real first; a load started inside the fake clock never finishes.
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        final element = tester.element(find.byType(Overlay).first);
        await tester.runAsync(() async {
          for (final t in ['tos', 'tos_wide', 'tos_max', 'elephants', 'sintel_hd']) {
            final p = _thumb(t);
            if (p != null) await precacheImage(FileImage(File(p)), element);
          }
        });
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('shot'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildTheme(),
              builder: (context, c) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: c!),
              home: Material(type: MaterialType.transparency, child: _frames(large: scale >= 1.3)[key]!),
            ),
          ),
        );
        await tester.pump();
        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final out = File('$_out/$key${suffix}_360x800.png');
          await out.create(recursive: true);
          await out.writeAsBytes(bytes!.buffer.asUint8List());
        });
      }, skip: !_enabled, timeout: const Timeout(Duration(minutes: 1)));
    }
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

/// docs/r5/phase2n-board-1.png (and -2 if it grows past 3000 px).
Future<void> _composeBoard() async {
  const gap = 24.0, margin = 48.0, labelH = 40.0, headH = 48.0, maxH = 3000.0, width = 2600.0;
  String f(String name) => '$_out/${name}_360x800.png';
  final blocks = <(String, int, List<(String, String)>)>[
    ('Download notification · state colour, stats line, still, buttons', 5, [
      ('Saving + done (Pause, Cancel / Open)', f('shade_downloading')),
      ('Paused (Resume, Cancel)', f('shade_paused')),
      ('Failed (Retry) + done', f('shade_failed')),
      ('Converting, finishing (Cancel only)', f('shade_converting')),
      ('Saving, system text 1.3x', f('shade_downloading_text130')),
    ]),
    ('Playback · media session for saved audio, keeps playing in the background', 4, [
      ('Shade: media card + saving', f('shade_playing')),
      ('Lock screen, playing', f('lock_playing')),
      ('Lock screen, paused', f('lock_paused')),
      ('Lock screen, system text 1.3x', f('lock_playing_text130')),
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

  final stem = '$_out/../phase2n-board';
  for (final (n, part) in parts.indexed) {
    final height = titleH + margin + [for (final i in part) laid[i].$1].fold(0.0, (a, b) => a + b) + margin;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFF0B0B0D));
    _text(canvas, 'BoltTube, phase 2n · notifications · part ${n + 1} of ${parts.length}', const Offset(margin, margin), size: 40);
    _text(
      canvas,
      'MOCKS: Flutter copies of Android 14\'s shade and lock screen, drawn from the real text, buttons and colours the app sends. Not phone screenshots; the phone uses its own font.',
      const Offset(margin, margin + 54),
      size: 22,
      color: Tone.sun,
      weight: FontWeight.w400,
    );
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
