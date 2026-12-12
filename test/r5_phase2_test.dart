// Renders the round-5 phase-2a screens (Library, Settings, player, onboarding)
// in their empty, loading and error states, then lays them out on one board.
// Run with: flutter test test/r5_phase2_test.dart --dart-define=SHOTS=true --plain-name <group>
import 'dart:async';
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/core/theme.dart' show buildTheme;
import 'package:bolttube/data/app_state.dart';
import 'package:bolttube/data/models.dart';
import 'package:bolttube/ui/app.dart';
import 'package:bolttube/ui/kit.dart';
import 'package:bolttube/ui/screens/convert_sheet.dart';
import 'package:bolttube/ui/screens/onboarding.dart';
import 'package:bolttube/ui/screens/player.dart';
import 'package:bolttube/ui/screens/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

import 'support/fake_engine.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/2c');
const _thumbs = 'scratch/thumbs';
const _sizes = [Size(360, 800), Size(412, 915)];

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
  final icons = FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

String? _thumb(String name) {
  final f = File('$_thumbs/$name.jpg');
  return f.existsSync() ? f.absolute.path : null;
}

/// A full library: the sample saves plus the sample films saved too, with
/// lengths and real stills, spread over today, this week and earlier.
List<DownloadRecord> _library(DateTime now) {
  DownloadRecord done(DownloadRecord r, {required int mb, required Duration ago, required int secs, String? thumb, String? ext}) {
    final j = r.toJson()
      ..['state'] = JobState.done.name
      ..['percent'] = 100
      ..['size'] = mb * 1024 * 1024
      ..['finishedAt'] = now.subtract(ago).millisecondsSinceEpoch
      ..['createdAt'] = now.subtract(ago).millisecondsSinceEpoch
      ..['duration'] = secs
      ..['error'] = null
      ..['mediaUri'] = r.mediaUri ?? 'content://media/external/${r.id}'
      ..['fileName'] = r.fileName ?? '${r.title}.${ext ?? (r.kind == MediaKind.audio ? 'mp3' : 'mp4')}'
      ..['folder'] = r.folder ?? (r.kind == MediaKind.audio ? 'Music/BoltTube' : 'Movies/BoltTube');
    return DownloadRecord.fromJson(j)..thumbPath = thumb == null ? null : _thumb(thumb);
  }

  final s = {for (final r in sampleRecords(now)) r.id: r};
  return [
    // Sintel matches the download sheet's 1080p (405 MB). Agent 327 is left
    // out: Home shows it still saving.
    done(s['sintel']!, mb: 405, ago: const Duration(hours: 2), secs: 888, thumb: 'sintel_max'),
    done(s['big-buck-bunny']!, mb: 1210, ago: const Duration(hours: 20), secs: 596, thumb: 'bbb'),
    done(s['sprite-fright-soundtrack']!, mb: 9, ago: const Duration(days: 1, hours: 3), secs: 214),
    done(s['spring']!, mb: 1210, ago: const Duration(days: 2), secs: 464, thumb: 'spring'),
    done(s['tears-of-steel']!, mb: 365, ago: const Duration(days: 3), secs: 734, thumb: 'tos_max'),
    done(s['charge-score']!, mb: 9, ago: const Duration(days: 4), secs: 187),
    done(s['elephants-dream']!, mb: 515, ago: const Duration(days: 5), secs: 654, thumb: 'elephants'),
    done(s['cosmos-laundromat']!, mb: 802, ago: const Duration(days: 6), secs: 730, thumb: 'cosmos'),
    done(s['sintel,-main-theme']!, mb: 6, ago: const Duration(days: 12), secs: 192, thumb: 'sintel_max'),
  ];
}

Future<void> _precache(WidgetTester tester) async {
  final element = tester.element(find.byType(Overlay).first);
  await tester.runAsync(() async {
    for (final t in ['agent', 'bbb', 'cosmos', 'elephants', 'sintel', 'sintel_max', 'sintel_wide', 'spring', 'tos', 'tos_max']) {
      final f = File('$_thumbs/$t.jpg');
      if (!f.existsSync()) continue;
      await precacheImage(FileImage(File(f.absolute.path)), element);
      await precacheImage(FileImage(File(Uri.file(f.absolute.path).toFilePath())), element);
    }
    if (File('assets/art/home_empty.png').existsSync()) await precacheImage(const AssetImage('assets/art/home_empty.png'), element);
  });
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
    home: child,
  ),
);

/// Never answers: the engine stays "starting" and the file check stays open.
class _HangingApi extends FakeEngineApi {
  @override
  Future<bool> fileExists(String uri) => Completer<bool>().future;

  @override
  Future<List<int>> storageBytes() => Completer<List<int>>().future;
}

class _BrokenApi extends FakeEngineApi {
  @override
  Future<String> init() async => throw PlatformException(code: 'engine', message: 'ERROR: No space left on device');
}

/// A controller that reports a loaded file without touching the platform.
/// Its length is the record's, so times match the file (a 3:12 song, not 14:48).
VideoPlayerController _controller(DownloadRecord r, {bool ready = true, bool playing = false, String? error}) {
  final c = VideoPlayerController.networkUrl(Uri.parse('https://example.org/x.mp4'));
  final length = Duration(seconds: r.durationSec ?? 600);
  if (ready || error != null) {
    c.value = VideoPlayerValue(
      duration: length,
      position: length * 0.12,
      size: const Size(1920, 1080),
      isInitialized: error == null,
      isPlaying: playing,
      errorDescription: error,
    );
  }
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);
  final now = DateTime.now();

  void render(String name, Future<Widget> Function() build, {Future<void> Function(WidgetTester tester)? then, List<Size> sizes = _sizes, double textScale = 1}) {
    for (final size in sizes) {
      testWidgets('$name ${size.width.toInt()}', (tester) async {
        tester.view
          ..physicalSize = size * 3
          ..devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_frame(const SizedBox()));
        await _precache(tester);
        await tester.pumpWidget(_frame(await build(), textScale: textScale));
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (then != null) await then(tester);
        await tester.pump(const Duration(milliseconds: 900));
        await _capture(tester, '${name}_${size.width.toInt()}x${size.height.toInt()}');
        await tester.pumpWidget(const SizedBox());
      }, skip: !_enabled);
    }
  }

  Future<AppState> lib({FakeEngineApi? api, bool empty = false}) => fakeState(api: api, records: empty ? const [] : _library(now));

  // Library
  render('library', () async => Shell(state: await lib(), initialTab: 2, readClipboard: false));
  late AppState menuState;
  render('library_menu', () async {
    menuState = await lib();
    return Shell(state: menuState, initialTab: 2, readClipboard: false);
  }, then: (t) async {
    await t.tap(find.byTooltip('More for Sintel').first);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  });
  render('library_loading', () async => Shell(state: await lib(api: _HangingApi(), empty: true), initialTab: 2, readClipboard: false));
  // A recheck: the deleted file is already known from the last check, so the
  // total matches the main Library render.
  render('library_checking', () async {
    final s = await lib(api: _HangingApi());
    s.records.firstWhere((r) => r.id == 'cosmos-laundromat').missing = true;
    return Shell(state: s, initialTab: 2, readClipboard: false);
  });
  render('library_text130', () async => Shell(state: await lib(), initialTab: 2, readClipboard: false), sizes: const [Size(360, 800)], textScale: 1.3);
  render('library_empty', () async => Shell(state: await lib(empty: true), initialTab: 2, readClipboard: false));
  // Scrolled to the end: the last row clears the floating bar.
  render('library_end', () async => Shell(state: await lib(), initialTab: 2, readClipboard: false), then: (t) async {
    await t.drag(find.byType(CustomScrollView).last, const Offset(0, -4000));
    await t.pump(const Duration(milliseconds: 400));
  });
  render('library_nomatch', () async => Shell(state: await lib(), initialTab: 2, readClipboard: false), then: (t) async {
    await t.enterText(find.byType(TextField), 'tangent');
    await t.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
  });

  // Settings
  render('settings', () async => Shell(state: await lib(), initialTab: 3, readClipboard: false));
  render('settings_more', () async => Shell(state: await lib(), initialTab: 3, readClipboard: false), then: (t) async {
    await t.drag(find.byType(ListView).last, const Offset(0, -520));
    await t.pump(const Duration(milliseconds: 400));
  });
  // The foot of Settings, with the GitHub and licence icons.
  render('settings_about', () async => Shell(state: await lib(), initialTab: 3, readClipboard: false), then: (t) async {
    await t.drag(find.byType(ListView).last, const Offset(0, -4000));
    await t.pump(const Duration(milliseconds: 400));
  });
  // The licence page carries the bolt as its application icon.
  render('settings_licences', () async => Shell(state: await lib(), initialTab: 3, readClipboard: false), then: (t) async {
    await t.drag(find.byType(ListView).last, const Offset(0, -4000));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byTooltip('Licences'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  });
  render('settings_loading', () async => Shell(state: await lib(api: _HangingApi()), initialTab: 3, readClipboard: false));
  render('settings_error', () async => Shell(state: await lib(api: _BrokenApi()), initialTab: 3, readClipboard: false));
  Future<void> openQuality(WidgetTester t) async {
    await t.tap(find.text('Video quality').first);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  render('settings_choice', () async => Shell(state: await lib(), initialTab: 3, readClipboard: false), then: openQuality);
  render('settings_choice_text130', () async => Shell(state: await lib(), initialTab: 3, readClipboard: false),
      then: openQuality, sizes: const [Size(360, 800)], textScale: 1.3);

  // Player
  DownloadRecord pick(String id) => _library(now).firstWhere((r) => r.id == id);
  Future<Widget> player(DownloadRecord r, VideoPlayerController? c) async => PlayerScreen(state: await lib(), record: r, controller: c);
  Future<Widget> play(String id, {bool ready = true, bool playing = false, String? error}) {
    final r = pick(id);
    return player(r, _controller(r, ready: ready, playing: playing, error: error));
  }

  render('player_video', () => play('sintel'));
  render('player_loading', () => play('spring', ready: false));
  render('player_audio', () => play('sintel,-main-theme', playing: true));
  render('player_error', () => play('tears-of-steel', error: 'MediaCodec: av01 not supported'));
  render('player_gone', () async {
    final r = pick('cosmos-laundromat')..missing = true;
    return player(r, null);
  });
  const big = [Size(360, 800)];
  render('player_audio_text130', () => play('sintel,-main-theme', playing: true), sizes: big, textScale: 1.3);
  render('player_error_text130', () => play('tears-of-steel', error: 'MediaCodec: av01 not supported'), sizes: big, textScale: 1.3);
  render('settings_text130', () async => Shell(state: await lib(), initialTab: 3, readClipboard: false), sizes: big, textScale: 1.3);
  render('settings_more_text130', () async => Shell(state: await lib(), initialTab: 3, readClipboard: false), then: (t) async {
    await t.drag(find.byType(ListView).last, const Offset(0, -520));
    await t.pump(const Duration(milliseconds: 400));
  }, sizes: big, textScale: 1.3);

  // Onboarding
  for (var i = 0; i < 3; i++) {
    render('onboarding_$i', () async => OnboardingScreen(state: await fakeState(onboarded: false), onDone: () {}, initialPage: i));
    render('onboarding_${i}_text130', () async => OnboardingScreen(state: await fakeState(onboarded: false), onDone: () {}, initialPage: i),
        sizes: const [Size(360, 800)], textScale: 1.3);
  }

  render('queue_empty', () async => Shell(state: await lib(empty: true), initialTab: 1, readClipboard: false));
  render('queue_empty_text130', () async => Shell(state: await lib(empty: true), initialTab: 1, readClipboard: false),
      sizes: const [Size(360, 800)], textScale: 1.3);

  // The standalone convert flow: pick a video, then the Convert for sheet, then
  // the snackbar it leaves on Home.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  late AppState convertState;
  Future<Widget> convertBase() async {
    convertState = await lib();
    return Shell(state: convertState, readClipboard: false);
  }

  render('convert_pick', convertBase, then: (t) async {
    unawaited(showPickVideoSheet(t.element(find.byType(Scaffold).first), convertState));
    await settle(t);
  });
  render('convert_for', convertBase, then: (t) async {
    unawaited(showConvertSheet(t.element(find.byType(Scaffold).first), convertState, convertState.saved.firstWhere((r) => r.id == 'sintel')));
    await settle(t);
  });
  render('convert_for_text130', convertBase, then: (t) async {
    unawaited(showConvertSheet(t.element(find.byType(Scaffold).first), convertState, convertState.saved.firstWhere((r) => r.id == 'sintel')));
    await settle(t);
  }, sizes: const [Size(360, 800)], textScale: 1.3);
  render('convert_snackbar', convertBase, then: (t) async {
    unawaited(showConvertSheet(t.element(find.byType(Scaffold).first), convertState, convertState.saved.firstWhere((r) => r.id == 'sintel')));
    await settle(t);
    await t.tap(find.textContaining('Convert for ').last);
    await settle(t);
  });
  render('convert_snackbar_text130', convertBase, then: (t) async {
    unawaited(showConvertSheet(t.element(find.byType(Scaffold).first), convertState, convertState.saved.firstWhere((r) => r.id == 'sintel')));
    await settle(t);
    await t.tap(find.textContaining('Convert for ').last);
    await settle(t);
  }, sizes: const [Size(360, 800)], textScale: 1.3);

  // The nav bar close-up: each tab active, then Queue while downloading.
  render('nav', () async => Scaffold(
    backgroundColor: Tone.page,
    body: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < 4; i++) ...[NavBar(index: i, onTap: (_) {}), const SizedBox(height: 18)],
        NavBar(index: 0, onTap: (_) {}, busy: true, count: 2),
      ],
    ),
  ), sizes: const [Size(412, 560)]);

  // Settings pushed as its own screen keeps a back button; not on the board.
  render('settings_pushed', () async => SettingsScreen(state: await lib()), sizes: const [Size(360, 800)]);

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

/// The board in parts no taller than 3000 px, so each opens on its own:
/// docs/r5/phase2e-board-1.png, -2.png and so on. Two rows of five per part.
Future<void> _composeBoard() async {
  // Eight across and parts no taller than 2600 px, so each part opens on its own.
  const gap = 24.0, margin = 48.0, colW = 300.0, labelH = 40.0, headH = 48.0, maxH = 2600.0;
  String f(String name, [String size = '360x800']) => '$_out/${name}_$size.png';
  // Only the screens this round's fixes touch.
  final rows = <(String, List<(String, String)>)>[
    ('1 · The hooked y: splash build-up and the Home header mark', [
      ('Field wakes', f('splash_0')), ('Pixels fly in', f('splash_1')), ('Hook lands', f('splash_2')), ('Cursor becomes the i', f('splash_3')),
      ('At rest', f('splash_4')), ('Home header', f('home_one')), ('Home, 412', f('home_one', '412x915')), ('Home, 1.3x', f('home_text130')),
    ]),
    ('2 and 6 · Player: neutral bars, tint only as glow, one gap above the seek bar', [
      ('Video', f('player_video')), ('Video, 412', f('player_video', '412x915')), ('Tinted video', f('tint_player_video')), ('Tinted video, 412', f('tint_player_video', '412x915')),
      ('Audio', f('player_audio')), ('Tinted audio', f('tint_player_audio')), ('Audio, 412', f('player_audio', '412x915')), ('Audio, 1.3x', f('player_audio_text130')),
    ]),
    ('3, 4, 5 and 7 · Solid numerals, widget time as hero, Settings source row, share glyphs', [
      ('Widget saving', f('widget_saving')), ('Widget, 1.3x', f('widget_saving_text130')), ('Widget last saved', f('widget_last')), ('Library numerals', f('library')),
      ('Settings, About', f('settings_about')), ('Share card', f('share_ready')), ('Remembered', f('share_remembered')), ('Share, 1.3x', f('share_ready_text130')),
    ]),
  ];
  final wide = [
    ('Icon check: 108 / 48 / 36 / 24 dp, light, dark, themed, a row of six, the small mark, next to the name', '$_out/icon_check_1100x1140.png'),
    ('All ten numerals in solid cells', '$_out/digits_420x150.png'),
  ];

  final images = <String, ui.Image>{};
  for (final path in [for (final (_, items) in rows) for (final (_, p) in items) p, for (final (_, p) in wide) p]) {
    if (File(path).existsSync()) images[path] = await _img(path);
  }

  const cols = 8;
  final width = margin * 2 + cols * colW + (cols - 1) * gap;

  // Each block is a heading and its images, laid out from y = 0.
  final blocks = <(double, List<(String, String, Rect)>, String)>[];
  for (final (title, items) in rows) {
    var x = margin, rowH = 0.0;
    final cells = <(String, String, Rect)>[];
    for (final (label, path) in items) {
      final im = images[path];
      final h = im == null ? colW * 800 / 360 : im.height * colW / im.width;
      cells.add((label, path, Rect.fromLTWH(x, headH + labelH, colW, h)));
      rowH = max(rowH, h);
      x += colW + gap;
    }
    blocks.add((headH + labelH + rowH + gap * 1.5, cells, title));
  }
  {
    final half = (width - margin * 2 - gap * (wide.length - 1)) / wide.length;
    var wideH = 0.0;
    final cells = <(String, String, Rect)>[];
    for (final (i, (label, path)) in wide.indexed) {
      final im = images[path];
      final h = im == null ? 800.0 : im.height * half / im.width;
      cells.add((label, path, Rect.fromLTWH(margin + i * (half + gap), headH + labelH, half, h)));
      wideH = max(wideH, h);
    }
    blocks.add((headH + labelH + wideH + gap * 1.5, cells, '1 and 3 · Icon check sheet and the digit strip'));
  }

  // Pack blocks into parts under the height cap.
  const titleH = 130.0;
  final parts = <List<int>>[[]];
  var used = titleH + margin;
  for (final (i, (h, _, _)) in blocks.indexed) {
    if (parts.last.isNotEmpty && used + h + margin > maxH) {
      parts.add([]);
      used = titleH + margin;
    }
    parts.last.add(i);
    used += h;
  }

  final stem = '$_out/../phase${_out.split('/').last}-board';
  for (final (n, part) in parts.indexed) {
    final height = titleH + margin + [for (final i in part) blocks[i].$1].fold(0.0, (a, b) => a + b) + margin;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFF0B0B0D));
    _text(canvas, 'BoltTube redesign, phase ${_out.split('/').last} · part ${n + 1} of ${parts.length}', Offset(margin, margin), size: 40);
    _text(canvas, 'The screens this round changes, from the current head. 360 x 800 unless marked.', Offset(margin, margin + 54), size: 22, color: Tone.text2, weight: FontWeight.w400);
    var y = titleH + margin;
    for (final i in part) {
      final (h, cells, title) = blocks[i];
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
