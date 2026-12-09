// Renders the round-5 phase-1 screens, components and logo,
// then lays them out on one review board.
// Run with: flutter test test/r5_board_test.dart --dart-define=SHOTS=true
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/core/theme.dart' show buildTheme;
import 'package:bolttube/data/app_state.dart';
import 'package:bolttube/data/models.dart';
import 'package:bolttube/ui/app.dart';
import 'package:bolttube/ui/glyphs.dart';
import 'package:bolttube/ui/kit.dart';
import 'package:bolttube/ui/matrix.dart';
import 'package:bolttube/ui/screens/sheet.dart';
import 'package:bolttube/ui/screens/splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/1e');

/// The sample link with the 60 fps streams YouTube also lists, so "More formats"
/// has real duplicates, and a local still as its thumbnail.
Map<String, dynamic> _sheetInfo() {
  final info = sampleInfo();
  final formats = [...(info['formats'] as List).cast<Map<String, dynamic>>()];
  formats.addAll([
    {'format_id': '299', 'ext': 'mp4', 'vcodec': 'avc1.64002a', 'acodec': 'none', 'height': 1080, 'fps': 60, 'tbr': 6100, 'filesize': 676000000},
    {'format_id': '303', 'ext': 'webm', 'vcodec': 'vp9', 'acodec': 'none', 'height': 1080, 'fps': 60, 'tbr': 4300, 'filesize': 477000000},
    {'format_id': '298', 'ext': 'mp4', 'vcodec': 'avc1.4d4020', 'acodec': 'none', 'height': 720, 'fps': 60, 'tbr': 3400, 'filesize': 377000000},
  ]);
  final still = File('$_thumbs/sintel_max.jpg');
  return {...info, 'formats': formats, 'thumbnail': still.existsSync() ? Uri.file(still.absolute.path).toString() : null};
}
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

/// Real stills for the sample films, so rows are judged with thumbnails.
const _thumbFor = {
  'sintel': 'sintel_max',
  'big-buck-bunny': 'bbb',
  'tears-of-steel': 'tos_max',
  'spring': 'spring',
  'agent-327': 'agent',
  'cosmos-laundromat': 'cosmos',
  'elephants-dream': 'elephants',
};

List<DownloadRecord> _records(DateTime now, {bool active = true, bool many = false, bool failed = false}) {
  final all = sampleRecords(now);
  for (final r in all) {
    final t = _thumbFor[r.id];
    if (t != null && File('$_thumbs/$t.jpg').existsSync()) r.thumbPath = File('$_thumbs/$t.jpg').absolute.path;
  }
  final elephants = all.firstWhere((r) => r.id == 'elephants-dream');
  if (many) {
    elephants
      ..state = JobState.downloading
      ..percent = 18
      ..speedBps = 1900000
      ..etaSec = 214
      ..expectedBytes = 515 * 1024 * 1024
      ..error = null;
  }
  return [
    for (final r in all)
      if ((r.isDone) ||
          (active && r.id == 'agent-327') ||
          (many && (r.id == 'spring' || r.id == 'elephants-dream')) ||
          (failed && r.id == 'elephants-dream'))
        r,
  ];
}

Future<void> _precache(WidgetTester tester) async {
  final element = tester.element(find.byType(Overlay).first);
  await tester.runAsync(() async {
    // Same path spelling as the records use, or the cache key differs.
    for (final t in _thumbFor.values) {
      final f = File('$_thumbs/$t.jpg');
      if (!f.existsSync()) continue;
      await precacheImage(FileImage(File(f.absolute.path)), element);
      // The sheet reaches the same file through a file:// URL, spelt with backslashes.
      await precacheImage(FileImage(File(Uri.file(f.absolute.path).toFilePath())), element);
    }
    for (final a in ['assets/art/home_empty.png']) {
      if (File(a).existsSync()) await precacheImage(AssetImage(a), element);
    }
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
    builder: (context, c) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: c!,
    ),
    home: child,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);
  final now = DateTime.now();

  void render(
    String name,
    Future<Widget> Function() build, {
    Future<void> Function(WidgetTester tester)? then,
    List<Size> sizes = _sizes,
    double textScale = 1,
  }) {
    for (final size in sizes) {
      testWidgets('$name ${size.width.toInt()}', (tester) async {
        tester.view
          ..physicalSize = size * 3
          ..devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        // Decode the thumbnails before any Image widget asks for them.
        await tester.pumpWidget(_frame(const SizedBox()));
        await _precache(tester);
        await tester.pumpWidget(_frame(await build(), textScale: textScale));
        await tester.pump();
        if (then != null) await then(tester);
        await tester.pump(const Duration(milliseconds: 900));
        await _capture(tester, '${name}_${size.width.toInt()}x${size.height.toInt()}');
        await tester.pumpWidget(const SizedBox());
      }, skip: !_enabled);
    }
  }

  Future<AppState> state({bool active = true, bool many = false, bool failed = false, bool empty = false, FakeEngineApi? api}) =>
      fakeState(api: api, records: empty ? const [] : _records(now, active: active, many: many, failed: failed));

  render('home_empty', () async => Shell(state: await state(empty: true), readClipboard: false));
  render('home_one', () async => Shell(state: await state(), readClipboard: false));
  render('home_many', () async => Shell(state: await state(many: true), readClipboard: false));
  render('home_copied', () async => Shell(
    state: await state(active: false, api: FakeEngineApi(info: _sheetInfo())),
    readClipboard: false,
    initialCopied: 'https://www.youtube.com/watch?v=eRsGyueVLvQ',
  ));
  late AppState doneState;
  render('home_done', () async {
    doneState = await state(active: false);
    return Shell(state: doneState, readClipboard: false);
  }, then: (t) async {
    doneState.justFinished.value = 'sintel';
    await t.pump(const Duration(milliseconds: 700));
  });
  render('home_failed', () async => Shell(state: await state(active: false, failed: true), readClipboard: false));
  render('home_empty_text130', () async => Shell(state: await state(empty: true), readClipboard: false), sizes: const [Size(360, 800)], textScale: 1.3);
  render('home_done_text130', () async {
    doneState = await state(active: false);
    return Shell(state: doneState, readClipboard: false);
  }, then: (t) async {
    doneState.justFinished.value = 'sintel';
    await t.pump(const Duration(milliseconds: 700));
  }, sizes: const [Size(360, 800)], textScale: 1.3);
  render('home_text130', () async => Shell(state: await state(), readClipboard: false), sizes: const [Size(360, 800)], textScale: 1.3);

  Future<void> openSheet(WidgetTester tester, AppState s, {bool preload = true, MediaKind? kind, bool options = false, bool formats = false}) async {
    final context = tester.element(find.byType(Scaffold).first);
    showAppSheet<void>(
      context,
      (_) => DownloadSheet(
        state: s,
        url: 'https://www.youtube.com/watch?v=eRsGyueVLvQ',
        preloaded: preload ? MediaInfo.fromJson(_sheetInfo()) : null,
        initialKind: kind,
        showOptions: options,
        showAllFormats: formats,
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  late AppState sheetState;
  Future<Widget> sheetBase({FakeEngineApi? api}) async {
    final records = _records(now);
    // The engine still knows the running download, so it stays saving behind
    // the sheet instead of turning into a second "stopped" fixture.
    api?.jobs = [
      for (final r in records.where((r) => r.isActive))
        JobUpdate(jobId: r.id, state: r.state, percent: r.percent, etaSec: r.etaSec, speedBps: r.speedBps),
    ];
    sheetState = await fakeState(api: api, records: records);
    return Shell(state: sheetState, readClipboard: false);
  }

  render('sheet_video', sheetBase, then: (t) => openSheet(t, sheetState));
  render('sheet_text130', sheetBase, then: (t) => openSheet(t, sheetState), sizes: const [Size(360, 800)], textScale: 1.3);
  render('sheet_audio', sheetBase, then: (t) => openSheet(t, sheetState, kind: MediaKind.audio));
  render('sheet_formats', sheetBase, then: (t) => openSheet(t, sheetState, formats: true));
  // Options open and scrolled to Convert for, so the render shows what it is named for.
  Future<void> openOptions(WidgetTester t) async {
    await openSheet(t, sheetState, options: true);
    final body = find.descendant(of: find.byType(DownloadSheet), matching: find.byType(SingleChildScrollView)).first;
    await t.scrollUntilVisible(
      find.text('CONVERT FOR').hitTestable(),
      120,
      scrollable: find.descendant(of: body, matching: find.byType(Scrollable)).first,
    );
    await t.pump(const Duration(milliseconds: 300));
  }

  render('sheet_options', sheetBase, then: openOptions);
  render('sheet_options_text130', sheetBase, then: openOptions, sizes: const [Size(360, 800)], textScale: 1.3);
  render('sheet_loading', () => sheetBase(api: _SlowApi()), then: (t) => openSheet(t, sheetState, preload: false));
  render(
    'sheet_error',
    () => sheetBase(
      api: FakeEngineApi(infoError: PlatformException(code: 'engine', message: 'ERROR: [youtube] eRsGyueVLvQ: Video unavailable')),
    ),
    then: (t) async {
      await openSheet(t, sheetState, preload: false);
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Details'));
      await t.pump(const Duration(milliseconds: 400));
    },
  );

  render(
    'sheet_error_text130',
    () => sheetBase(
      api: FakeEngineApi(infoError: PlatformException(code: 'engine', message: 'ERROR: [youtube] eRsGyueVLvQ: Video unavailable')),
    ),
    then: (t) async {
      await openSheet(t, sheetState, preload: false);
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Details'));
      await t.pump(const Duration(milliseconds: 400));
    },
    sizes: const [Size(360, 800)],
    textScale: 1.3,
  );

  render('components', () async => const _Components(), sizes: const [Size(360, 1352)]);
  render('matrix', () async => const _Matrix(), sizes: const [Size(360, 800)]);
  render('queue', () async => Shell(state: await state(many: true), initialTab: 1, readClipboard: false));
  render('queue_paused', () async {
    final s = await state(many: true);
    s.records.firstWhere((r) => r.id == 'spring')
      ..state = JobState.paused
      ..percent = 35;
    return Shell(state: s, initialTab: 1, readClipboard: false);
  });
  render('icon', () async => const _Icon(), sizes: const [Size(840, 720)]);
  // Key frames: ring out, ring folding back, pixels locking in, the tip's spark, rest.
  // Field waking with the ring and echo, pixels flying in, tip landing, name wipe, rest.
  for (final (i, p) in [0.3, 0.78, 0.97, 1.25, SplashScreen.length].indexed) {
    render('splash_$i', () async => SplashScreen(onDone: () {}, progress: p), sizes: const [Size(360, 800)]);
  }
  render('home_paused', () async {
    final s = await state();
    s.active.first
      ..state = JobState.paused
      ..speedBps = null;
    return Shell(state: s, readClipboard: false);
  });

  // This board always writes phase1e-board.png, so it only runs for phase-1
  // folders; later rounds use the parted board in r5_phase2_test.dart.
  testWidgets('board', (tester) async {
    await tester.runAsync(_composeBoard);
  }, skip: !_enabled || !_out.split('/').last.startsWith('1'), timeout: const Timeout(Duration(minutes: 3)));
}

class _SlowApi extends FakeEngineApi {
  @override
  Future<String> fetchInfo(String url) => Completer<String>().future;
}

// ---------------------------------------------------------------------------
// Sheets rendered as widgets

class _Components extends StatelessWidget {
  const _Components();

  @override
  Widget build(BuildContext context) {
    const swatches = [
      ('page', Tone.page),
      ('surface1', Tone.surface1),
      ('surface2', Tone.surface2),
      ('surface3', Tone.surface3),
      ('hairline', Tone.hairline),
      ('control', Tone.control),
      ('text', Tone.text),
      ('text2', Tone.text2),
      ('text3', Tone.text3),
      ('lilac audio', Tone.accent),
      ('sky video', Tone.sky),
      ('mint done', Tone.mint),
      ('coral failed', Tone.coral),
      ('sun paused', Tone.sun),
    ];
    // The darkest-to-lightest point of a card: its top-left corner under the 11 % wash.
    final washTop = Color.alphaBlend(Blend.failed[0].withValues(alpha: 0.11), Tone.surface1);
    String c(Color a, Color b) => contrast(a, b).toStringAsFixed(1);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('TOKENS · contrast on page / surface2', style: Txt.tag),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (name, color) in swatches)
                    Container(
                      width: 106,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Tone.surface1, borderRadius: BorderRadius.circular(10), border: Border.all(color: Tone.hairline)),
                      child: Row(
                        children: [
                          Container(width: 18, height: 18, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4), border: Border.all(color: const Color(0x33FFFFFF)))),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name, style: Txt.dataSmall.copyWith(color: Tone.text, fontSize: 10)),
                                Text('${c(color, Tone.page)} / ${c(color, Tone.surface2)}', style: Txt.dataSmall.copyWith(fontSize: 10)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'dark label on lilac ${c(Tone.onAccent, Tone.accent)} / on sky ${c(Tone.onAccent, Tone.sky)} · '
                'card labels (text2) on the wash ${c(Tone.text2, washTop)} · text on wash ${c(Tone.text, washTop)}',
                style: Txt.dataSmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final (name, g) in [('action', Blend.saving), ('done', Blend.done), ('failed', Blend.failed), ('paused', Blend.paused)])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Container(
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(gradient: LinearGradient(colors: g), borderRadius: BorderRadius.circular(8)),
                          child: Text(name, style: Txt.dataSmall.copyWith(color: Tone.onAccent, fontSize: 10.5)),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Text('TYPE · Geist / Geist Mono', style: Txt.tag),
              const SizedBox(height: 8),
              const Text('Title 22 Semibold', style: Txt.title),
              const Text('Heading 15 Semibold', style: Txt.heading),
              const Text('Row title 15 Medium', style: Txt.rowTitle),
              const Text('Body 14 · the quiet explanation line', style: Txt.body),
              const Text('412 MB · 3.1 MB/s · 0:42 left', style: Txt.data),
              const Text('0:42', style: Txt.eta),
              const SizedBox(height: 16),
              const Text('CONTROLS', style: Txt.tag),
              const SizedBox(height: 8),
              LinkField(onTap: () {}),
              const SizedBox(height: 8),
              ClipboardPrompt(
                site: 'YouTube',
                link: 'youtube.com/watch?v=eRsGyueVLvQ',
                title: 'Sintel',
                thumb: const PlainThumb(audio: false, width: 64, height: 36, radius: 6),
                onGet: () {},
                onDismiss: () {},
              ),
              const SizedBox(height: 8),
              Segmented<int>(items: const [(0, 'Video', Glyph.film, true), (1, 'Audio', Glyph.music, true)], value: 0, onChanged: (_) {}),
              const SizedBox(height: 8),
              PrimaryButton(label: 'Download', detail: '392 MB', onTap: () {}, leading: const GlyphIcon(Glyph.download, size: 19, color: Tone.onAccent, stroke: 2.2)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: SecondaryButton(label: 'Open', onTap: () {})),
                  const SizedBox(width: 8),
                  const Expanded(child: PrimaryButton(label: 'Disabled', onTap: null)),
                ],
              ),
              const SizedBox(height: 12),
              const Progress(value: 0.62),
              const SizedBox(height: 8),
              const Progress(value: 0.35, color: Tone.text3),
              const SizedBox(height: 12),
              RowGroup(
                children: [
                  SwitchRow(title: 'Skip sponsors', detail: 'SponsorBlock', value: true, onChanged: (_) {}),
                  SwitchRow(title: 'Subtitles', value: false, onChanged: (_) {}),
                ],
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: NavBar(index: 0, onTap: (_) {}, busy: true),
    );
  }
}

class _Matrix extends StatelessWidget {
  const _Matrix();

  @override
  Widget build(BuildContext context) {
    Widget mark(double size, [double t = 1]) => CustomPaint(size: Size.square(size), painter: BoltPainter(strike: t >= 1 ? null : t));
    Widget box(Widget child) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Tone.surface1, borderRadius: BorderRadius.circular(14), border: Border.all(color: Tone.hairline)),
      child: child,
    );
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('THE MARK · 96 / 48 / 26 / 18 dp', style: Txt.tag),
              const SizedBox(height: 8),
              box(Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [mark(96), mark(48), mark(26), mark(18)],
              )),
              const SizedBox(height: 16),
              const Text('DROP · plays once when a download starts or lands', style: Txt.tag),
              const SizedBox(height: 8),
              box(Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [for (final t in [0.1, 0.3, 0.5, 0.7, 1.0]) mark(52, t)],
              )),
              const SizedBox(height: 16),
              const Text('PROGRESS · 12% / 62% / paused 35% / done', style: Txt.tag),
              const SizedBox(height: 8),
              // The same state colours the Home cards use.
              box(const Column(
                children: [
                  MatrixProgress(value: 0.12, colors: Blend.saving),
                  SizedBox(height: 14),
                  MatrixProgress(value: 0.62, colors: Blend.saving),
                  SizedBox(height: 14),
                  MatrixProgress(value: 0.35, colors: Blend.paused),
                  SizedBox(height: 14),
                  MatrixProgress(value: 1, colors: Blend.done),
                ],
              )),
              const SizedBox(height: 16),
              const Text('SCAN · reading a link, joining files', style: Txt.tag),
              const SizedBox(height: 8),
              box(const Column(
                children: [
                  MatrixScan(height: 52, rows: 5),
                  SizedBox(height: 14),
                  MatrixScan(height: 10, rows: 2),
                ],
              )),
            ],
          ),
        ),
      ),
    );
  }
}

class _Icon extends StatelessWidget {
  const _Icon();

  @override
  Widget build(BuildContext context) {
    // The mark fills the middle 48 % of the visible icon, as in the vector drawable.
    Widget icon(double size, {bool circle = true, Color tile = Tone.page, Color? on, Color? off}) => ClipRRect(
      borderRadius: BorderRadius.circular(circle ? size / 2 : size * 0.22),
      child: Container(
        width: size,
        height: size,
        color: tile,
        padding: EdgeInsets.all(size * 0.24),
        child: CustomPaint(painter: BoltPainter(on: on)),
      ),
    );
    Widget wall(Color c, Widget child) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(12)),
      child: child,
    );
    Widget labelled(String label, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(label, style: Txt.tag), const SizedBox(height: 8), child],
    );
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('LOGO C · launcher icon (adaptive, black background), 108 / 96 / 48 dp', style: Txt.tag),
            const SizedBox(height: 12),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                labelled('MONO ON WHITE', Container(
                  width: 108,
                  height: 108,
                  padding: const EdgeInsets.all(26),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                  child: CustomPaint(painter: BoltPainter(on: Colors.black)),
                )),
                labelled('COLOUR 108', DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(108 * 0.22), border: Border.all(color: Tone.control)),
                  child: icon(108, circle: false),
                )),
                labelled('LIGHT WALLPAPER', wall(const Color(0xFFDCD6E8), Row(mainAxisSize: MainAxisSize.min, children: [icon(96), const SizedBox(width: 10), icon(48)]))),
                labelled('DARK WALLPAPER', wall(const Color(0xFF1B1A20), Row(mainAxisSize: MainAxisSize.min, children: [icon(96), const SizedBox(width: 10), icon(48)]))),
                labelled('THEMED MONO', wall(const Color(0xFFDCD6E8), Row(mainAxisSize: MainAxisSize.min, children: [
                  icon(48, tile: const Color(0xFFEDE4FF), on: const Color(0xFF2D2147), off: const Color(0x662D2147)),
                  const SizedBox(width: 8),
                  icon(48, tile: const Color(0xFF2D2147), on: const Color(0xFFE6DAFF), off: const Color(0x66E6DAFF)),
                ]))),
                labelled('STATUS BAR 24', Container(
                  padding: const EdgeInsets.all(10),
                  color: const Color(0xFF1B1A20),
                  child: SizedBox.square(dimension: 24, child: CustomPaint(painter: BoltPainter(on: Colors.white))),
                )),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Board

Future<ui.Image> _img(String path) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  return (await codec.getNextFrame()).image;
}

void _text(Canvas canvas, String s, Offset at, {double size = 28, Color color = Tone.text, FontWeight weight = FontWeight.w600, double width = 3000, String family = fontUi}) {
  final b = ui.ParagraphBuilder(ui.ParagraphStyle(fontFamily: family, fontSize: size, fontWeight: weight))
    ..pushStyle(ui.TextStyle(color: color, fontFamily: family, fontSize: size, fontWeight: weight))
    ..addText(s);
  final p = b.build()..layout(ui.ParagraphConstraints(width: width));
  canvas.drawParagraph(p, at);
}

Future<void> _composeBoard() async {
  const gap = 40.0, margin = 64.0, colW = 720.0, labelH = 56.0;
  final rows = <(String, List<(String, String)>)>[
    ('Home: each state', [
      ('1 downloading', '$_out/home_one_360x800.png'),
      ('Just saved', '$_out/home_done_360x800.png'),
      ('Paused (neutral card)', '$_out/home_paused_360x800.png'),
      ('Download failed', '$_out/home_failed_360x800.png'),
      ('Empty', '$_out/home_empty_360x800.png'),
    ]),
    ('Home: more, and the Queue tab', [
      ('3 downloading + up next', '$_out/home_many_360x800.png'),
      ('Link copied', '$_out/home_copied_360x800.png'),
      ('Text at 1.3x (stacked)', '$_out/home_text130_360x800.png'),
      ('Queue: running + up next', '$_out/queue_360x800.png'),
      ('Queue: a paused row', '$_out/queue_paused_360x800.png'),
    ]),
    ('Bigger phone, 412 x 915', [
      ('412 x 915, 1 downloading', '$_out/home_one_412x915.png'),
      ('412 x 915, just saved', '$_out/home_done_412x915.png'),
      ('412 x 915, empty', '$_out/home_empty_412x915.png'),
    ]),
    ('Splash: the ring goes out, folds back and builds the mark (1.6 s, tap skips)', [
      ('320 ms: ring runs out', '$_out/splash_0_360x800.png'),
      ('750 ms: ring folds back to the mark', '$_out/splash_1_360x800.png'),
      ('1060 ms: tray, then the arrow locks in (1.45x)', '$_out/splash_2_360x800.png'),
      ('1280 ms: tip lands, spark', '$_out/splash_3_360x800.png'),
      ('1600 ms: at rest', '$_out/splash_4_360x800.png'),
    ]),
    ('Download sheet', [
      ('Video, quality ruler', '$_out/sheet_video_360x800.png'),
      ('More formats', '$_out/sheet_formats_360x800.png'),
      ('Options open', '$_out/sheet_options_360x800.png'),
      ('Audio, bitrate list', '$_out/sheet_audio_360x800.png'),
      ('Reading the link', '$_out/sheet_loading_360x800.png'),
    ]),
    ('Errors, components, logo concepts', [
      ('Error with details', '$_out/sheet_error_360x800.png'),
      ('Components and tokens', '$_out/components_360x1352.png'),
      ('Dot matrix: mark, drop frames, progress, scan', '$_out/matrix_360x800.png'),
    ]),
  ];
  final wide = [
    ('Launcher icon (logo C), now in the app', '$_out/icon_840x720.png'),
  ];

  final images = <String, ui.Image>{};
  for (final (_, items) in rows) {
    for (final (_, path) in items) {
      if (File(path).existsSync()) images[path] = await _img(path);
    }
  }
  for (final (_, path) in wide) {
    if (File(path).existsSync()) images[path] = await _img(path);
  }

  const cols = 5;
  final width = margin * 2 + cols * colW + (cols - 1) * gap;
  var y = margin + 120;
  final layout = <(String, Rect)>[];
  final heads = <(String, double)>[];
  for (final (title, items) in rows) {
    heads.add((title, y));
    y += 60;
    var x = margin;
    var rowH = 0.0;
    for (final (label, path) in items) {
      final im = images[path];
      final w = colW, h = im == null ? 1600.0 : im.height * colW / im.width;
      layout.add((label, Rect.fromLTWH(x, y + labelH, w, h)));
      rowH = h > rowH ? h : rowH;
      x += colW + gap;
    }
    y += labelH + rowH + gap * 2;
  }
  // The two wide sheets side by side, each spanning 2.5 columns.
  heads.add(('Character and logo', y));
  y += 60;
  final half = (width - margin * 2 - gap) / 2;
  var wideH = 0.0;
  for (final (i, (label, path)) in wide.indexed) {
    final im = images[path];
    final h = im == null ? 1000.0 : im.height * half / im.width;
    layout.add((label, Rect.fromLTWH(margin + i * (half + gap), y + labelH, half, h)));
    wideH = h > wideH ? h : wideH;
  }
  y += labelH + wideH + margin;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Rect.fromLTWH(0, 0, width, y), Paint()..color = const Color(0xFF0B0B0D));
  _text(canvas, 'BoltTube redesign, phase 1: Home, download sheet, character, logo and splash', Offset(margin, margin), size: 44);
  _text(canvas, 'Black base, off-white actions. Each state has its own colour: saving lilac-sky, done mint, failed pink, paused yellow on a neutral card.',
      Offset(margin, margin + 60), size: 24, color: Tone.text2, weight: FontWeight.w400);
  for (final (t, hy) in heads) {
    _text(canvas, t.toUpperCase(), Offset(margin, hy), size: 26, color: Tone.accent, family: fontMono, weight: FontWeight.w500);
  }
  var i = 0;
  final all = [for (final (_, items) in rows) ...items, ...wide];
  for (final (label, rect) in layout) {
    final path = all[i++].$2;
    _text(canvas, label, Offset(rect.left, rect.top - labelH + 8), size: 26, color: Tone.text2, weight: FontWeight.w500);
    final im = images[path];
    if (im == null) {
      canvas.drawRect(rect, Paint()..color = Tone.surface2);
      _text(canvas, 'missing', rect.center, size: 24, color: Tone.error);
      continue;
    }
    canvas.drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), rect, Paint()..filterQuality = FilterQuality.medium);
    canvas.drawRect(rect, Paint()
      ..color = Tone.hairline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
  }
  final board = await recorder.endRecording().toImage(width.round(), y.round());
  final bytes = await board.toByteData(format: ui.ImageByteFormat.png);
  await File('$_out/../phase1e-board.png').writeAsBytes(bytes!.buffer.asUint8List());
}
