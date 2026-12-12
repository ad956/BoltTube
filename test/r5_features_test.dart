// Renders the five features (thumbnail tint, share card, Library groups,
// haptics switch, home-screen widget) in their states, then the board parts.
// Run with: flutter test test/r5_features_test.dart --dart-define=SHOTS=true --name <group>
import 'dart:async';
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/theme.dart' show buildTheme;
import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/data/app_state.dart';
import 'package:bolttube/data/models.dart';
import 'package:bolttube/ui/app.dart';
import 'package:bolttube/ui/screens/player.dart';
import 'package:bolttube/ui/screens/share_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

import 'support/fake_engine.dart';
import 'support/widget_mock.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/features');
const _thumbs = 'scratch/thumbs';
const _sizes = [Size(360, 800), Size(412, 915)];
const _mb = 1024 * 1024;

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

/// Saved files with the stream each one asked for, so Ready to post has
/// something to show: a Reels conversion, a Status conversion and a small
/// portrait clip, next to originals too big or in the wrong codec or shape.
List<DownloadRecord> _library(DateTime now) {
  DownloadRecord done(
    String id,
    String title, {
    required int mb,
    required Duration ago,
    MediaKind kind = MediaKind.video,
    String quality = '1080p',
    String site = 'youtube',
    String uploader = 'Blender Studio',
    String? codec,
    int? w,
    int? h,
    String? preset,
    String? thumb,
    int secs = 600,
    bool missing = false,
  }) => DownloadRecord(
    id: id,
    url: 'https://example.org/$id',
    site: site,
    title: title,
    kind: kind,
    qualityLabel: quality,
    selector: 'b',
    createdAt: now.subtract(ago),
    finishedAt: now.subtract(ago),
    uploader: uploader,
    durationSec: secs,
    state: JobState.done,
    percent: 100,
    sizeBytes: mb * _mb,
    mediaUri: missing ? 'content://media/missing/$id' : 'content://media/external/$id',
    fileName: '$title.${kind == MediaKind.audio ? 'm4a' : 'mp4'}',
    folder: kind == MediaKind.audio ? 'Music/BoltTube' : 'Movies/BoltTube',
    codec: codec,
    width: w,
    height: h,
    convertPreset: preset,
    missing: missing,
  )..thumbPath = thumb == null ? null : _thumb(thumb);

  return [
    done('sintel', 'Sintel', mb: 405, ago: const Duration(hours: 2), codec: 'H.264', w: 1920, h: 1080, thumb: 'sintel_max', secs: 888),
    done('spring-reels', 'Spring (Reels)', mb: 48, ago: const Duration(hours: 3), quality: 'Instagram Reels', preset: 'ig_reels', thumb: 'spring', secs: 90),
    done(
      'charge-teaser',
      'Charge, teaser',
      mb: 22,
      ago: const Duration(hours: 6),
      quality: '720p',
      codec: 'H.264',
      w: 720,
      h: 1280,
      uploader: 'Blender Animation',
      thumb: 'agent',
      secs: 41,
    ),
    done(
      'bbb',
      'Big Buck Bunny',
      mb: 1210,
      ago: const Duration(hours: 20),
      quality: '4K',
      site: 'vimeo',
      codec: 'VP9',
      w: 3840,
      h: 2160,
      uploader: 'Blender Foundation',
      thumb: 'bbb',
      secs: 596,
    ),
    done(
      'sprite',
      'Sprite Fright soundtrack',
      mb: 9,
      ago: const Duration(days: 1, hours: 3),
      kind: MediaKind.audio,
      quality: 'M4A',
      site: 'soundcloud',
      uploader: 'Blender Open Movies',
      secs: 214,
    ),
    done(
      'sintel-status',
      'Sintel (Status)',
      mb: 31,
      ago: const Duration(days: 1, hours: 5),
      quality: 'WhatsApp Status',
      preset: 'wa_status',
      thumb: 'sintel_wide',
      secs: 90,
    ),
    done('tos', 'Tears of Steel', mb: 365, ago: const Duration(days: 3), quality: '720p', codec: 'H.264', w: 1280, h: 720, thumb: 'tos_max', secs: 734),
    done(
      'elephants',
      'Elephants Dream',
      mb: 515,
      ago: const Duration(days: 5),
      site: 'vimeo',
      codec: 'AV1',
      w: 1920,
      h: 1080,
      uploader: 'Blender Foundation',
      thumb: 'elephants',
      secs: 654,
    ),
    done(
      'theme',
      'Sintel, main theme',
      mb: 6,
      ago: const Duration(days: 12),
      kind: MediaKind.audio,
      quality: 'MP3',
      site: 'soundcloud',
      uploader: 'Jan Morgenstern',
      secs: 192,
      thumb: 'spring',
    ),
  ];
}

/// A download in progress with a real still, for the tinted saving card.
DownloadRecord _saving(DateTime now, String title, String thumb, {JobState state = JobState.downloading}) => DownloadRecord(
  id: 'saving-$thumb',
  url: 'https://www.youtube.com/watch?v=$thumb',
  site: 'youtube',
  title: title,
  kind: MediaKind.video,
  qualityLabel: '1080p',
  selector: 'b',
  createdAt: now,
  state: state,
  percent: 62,
  speedBps: state == JobState.downloading ? 3250000 : null,
  etaSec: 42,
  expectedBytes: 365 * _mb,
)..thumbPath = _thumb(thumb);

Future<void> _precache(WidgetTester tester) async {
  final element = tester.element(find.byType(Overlay).first);
  await tester.runAsync(() async {
    for (final t in ['agent', 'bbb', 'cosmos', 'elephants', 'sintel', 'sintel_max', 'sintel_wide', 'spring', 'tos', 'tos_max']) {
      final f = File('$_thumbs/$t.jpg');
      if (!f.existsSync()) continue;
      await precacheImage(FileImage(File(f.absolute.path)), element);
      await precacheImage(FileImage(File(Uri.file(f.absolute.path).toFilePath())), element);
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

/// Never answers, so the share card stays on "Reading the link".
class _SlowApi extends FakeEngineApi {
  @override
  Future<String> fetchInfo(String url) => Completer<String>().future;
}

VideoPlayerController _controller(DownloadRecord r, {bool playing = false}) {
  final c = VideoPlayerController.networkUrl(Uri.parse('https://example.org/x.mp4'));
  final length = Duration(seconds: r.durationSec ?? 600);
  c.value = VideoPlayerValue(duration: length, position: length * 0.12, size: const Size(1920, 1080), isInitialized: true, isPlaying: playing);
  return c;
}

/// The app the link was shared from, under the card: a video page.
class _OtherApp extends StatelessWidget {
  const _OtherApp();

  @override
  Widget build(BuildContext context) {
    final still = _thumb('sintel_max');
    return Material(
      color: const Color(0xFF0F0F0F),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: still == null ? const ColoredBox(color: Color(0xFF333333)) : Image.file(File(still), fit: BoxFit.cover),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sintel',
                    style: TextStyle(fontFamily: fontUi, fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Blender Studio · 14:48',
                    style: TextStyle(fontFamily: fontUi, fontSize: 13, color: Color(0xFFAAAAAA)),
                  ),
                  const SizedBox(height: 18),
                  for (var i = 0; i < 4; i++) ...[
                    Row(
                      children: [
                        Container(width: 120, height: 68, color: const Color(0xFF272727)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(height: 10, color: const Color(0xFF2E2E2E)),
                              const SizedBox(height: 8),
                              Container(height: 10, width: 90, color: const Color(0xFF2A2A2A)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);
  final now = DateTime.now();

  void render(String name, Future<Widget> Function(WidgetTester tester) build, {Future<void> Function(WidgetTester tester)? then}) {
    for (final (size, scale, suffix) in [for (final s in _sizes) (s, 1.0, ''), (const Size(360, 800), 1.3, '_text130')]) {
      testWidgets('$name ${size.width.toInt()}$suffix', (tester) async {
        tester.view
          ..physicalSize = size * 3
          ..devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_frame(const SizedBox()));
        await _precache(tester);
        await tester.pumpWidget(_frame(await build(tester), textScale: scale));
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (then != null) await then(tester);
        await tester.pump(const Duration(milliseconds: 900));
        await _capture(tester, suffix.isEmpty ? '${name}_${size.width.toInt()}x${size.height.toInt()}' : '${name}_text130_360x800');
        await tester.pumpWidget(const SizedBox());
      }, skip: !_enabled);
    }
  }

  Future<AppState> lib({FakeEngineApi? api, List<DownloadRecord>? records}) async {
    final s = await fakeState(api: api, records: records ?? _library(now));
    return s;
  }

  /// Works the thumbnail colours out up front: decoding needs real async.
  Future<void> tint(WidgetTester t, AppState s) => t
      .runAsync(() async {
        for (final r in s.records) {
          await s.tints.load(r);
        }
      })
      .then((_) {});

  // 1. Thumbnail tint --------------------------------------------------------
  Future<Widget> tinted(WidgetTester t, String title, String thumb, {JobState state = JobState.downloading}) async {
    final s = await lib(
      records: [
        _saving(now, title, thumb, state: state),
        ..._library(now).take(4),
      ],
    );
    await tint(t, s);
    return Shell(state: s, readClipboard: false);
  }

  render('tint_cool', (t) => tinted(t, 'Tears of Steel', 'tos_max'));
  render('tint_warm', (t) => tinted(t, 'Agent 327: Operation Barbershop', 'agent'));
  render('tint_paused', (t) => tinted(t, 'Tears of Steel', 'tos_max', state: JobState.paused));
  render('tint_player_video', (t) async {
    final s = await lib();
    await tint(t, s);
    final r = s.records.firstWhere((r) => r.id == 'tos');
    return PlayerScreen(state: s, record: r, controller: _controller(r));
  });
  render('tint_player_audio', (t) async {
    final s = await lib();
    await tint(t, s);
    final r = s.records.firstWhere((r) => r.id == 'theme');
    return PlayerScreen(state: s, record: r, controller: _controller(r, playing: true));
  });

  // 2. Share card -------------------------------------------------------------
  const link = 'https://www.youtube.com/watch?v=eRsGyueVLvQ';
  Widget card(AppState s, String? url, {MediaInfo? info}) => Stack(
    children: [
      const Positioned.fill(child: _OtherApp()),
      Positioned.fill(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: ShareCard(state: s, url: url, preloaded: info, onClose: () {}, onChoose: (_) {}),
        ),
      ),
    ],
  );
  MediaInfo info() {
    final j = sampleInfo();
    final still = _thumb('sintel_max');
    return MediaInfo.fromJson({...j, 'thumbnail': still == null ? null : Uri.file(still).toString()});
  }

  render('share_ready', (t) async => card(await lib(), link, info: info()));
  render('share_remembered', (t) async {
    final s = await lib();
    s.rememberShareChoice('youtube', ShareChoice.audio);
    return card(s, link, info: info());
  });
  render('share_reading', (t) async => card(await lib(api: _SlowApi()), link));
  render(
    'share_error',
    (t) async {
      final api = FakeEngineApi(
        infoError: PlatformException(code: 'engine', message: 'ERROR: [youtube] eRsGyueVLvQ: Private video'),
      );
      final s = await lib(api: api);
      return card(s, link);
    },
    then: (t) async {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 300));
    },
  );
  render('share_nolink', (t) async => card(await lib(), null));

  // 3. Library groups ---------------------------------------------------------
  Future<void> group(WidgetTester t, String chip) async {
    await t.tap(find.byKey(const ValueKey('group-menu')));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text(chip).last);
    await t.pump(const Duration(milliseconds: 500));
  }

  render('library_site', (t) async => Shell(state: await lib(), initialTab: 2, readClipboard: false), then: (t) => group(t, 'Site'));
  render('library_channel', (t) async => Shell(state: await lib(), initialTab: 2, readClipboard: false), then: (t) => group(t, 'Channel'));
  Future<void> ready(WidgetTester t) => group(t, 'Ready to post');

  render('library_ready', (t) async => Shell(state: await lib(), initialTab: 2, readClipboard: false), then: ready);
  render(
    'library_ready_empty',
    (t) async => Shell(
      state: await lib(records: _library(now).where((r) => r.convertPreset == null && r.id != 'charge-teaser').toList()),
      initialTab: 2,
      readClipboard: false,
    ),
    then: ready,
  );
  render(
    'library_search',
    (t) async => Shell(state: await lib(), initialTab: 2, readClipboard: false),
    then: (t) async {
      await group(t, 'Site');
      await t.enterText(find.byType(TextField), 'sintel');
      await t.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump(const Duration(milliseconds: 300));
    },
  );

  // 4. Haptics switch ---------------------------------------------------------
  render(
    'settings_haptics',
    (t) async => Shell(state: await lib(), initialTab: 3, readClipboard: false),
    then: (t) async {
      await t.scrollUntilVisible(find.text('Haptics'), 200, scrollable: find.byType(Scrollable).last);
      // Back down a little, so the Downloads group heading shows above the row.
      await t.drag(find.byType(ListView).last, const Offset(0, 260));
      await t.pump(const Duration(milliseconds: 400));
    },
  );

  // 5. Home-screen widget (a Flutter copy of the native layout) ---------------
  Widget home(Widget w) => Scaffold(body: HomeScreenMock(widget: w));
  render('widget_saving', (t) async => home(WidgetMock(title: 'Agent 327: Operation Barbershop', percent: 62, eta: '0:42', still: _thumb('agent'))));
  render('widget_last', (t) async => home(WidgetMock(lastTitle: 'Sintel', lastSize: '405 MB', lastAgo: '3 days ago', still: _thumb('sintel_max'))));
  render('widget_empty', (t) async => home(const WidgetMock()));

  testWidgets(
    'board',
    (tester) async {
      await tester.runAsync(_composeBoard);
    },
    skip: !_enabled,
    timeout: const Timeout(Duration(minutes: 3)),
  );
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

/// docs/r5/features-board-1.png, -2.png and so on, each under 3000 px tall.
Future<void> _composeBoard() async {
  const gap = 32.0, margin = 56.0, colW = 450.0, labelH = 46.0, headH = 52.0, maxH = 3000.0;
  String f(String name, [String size = '360x800']) => '$_out/${name}_$size.png';
  final rows = <(String, List<(String, String)>)>[
    (
      '1 · Thumbnail tint: the still\'s colour, muted, on the edge and dots only',
      [
        ('Cool still: tinted edge and dots', f('tint_cool')),
        ('Warm still: clamped to neutral', f('tint_warm')),
        ('Paused: yellow wins', f('tint_paused')),
        ('Player: glow from the still', f('tint_player_video')),
        ('Audio cover glow', f('tint_player_audio')),
      ],
    ),
    (
      '2 · One-tap share card over the other app',
      [
        ('First time: Best filled', f('share_ready')),
        ('Remembered: Audio filled', f('share_remembered')),
        ('Reading the link', f('share_reading')),
        ('Could not read it', f('share_error')),
        ('No link shared', f('share_nolink')),
      ],
    ),
    (
      '3 · Library groups and search',
      [
        ('By site', f('library_site')),
        ('By channel', f('library_channel')),
        ('Ready to post', f('library_ready')),
        ('Nothing ready yet', f('library_ready_empty')),
        ('Search across groups', f('library_search')),
      ],
    ),
    (
      '4 · Haptics and 5 · home-screen widget (Flutter mock of the native layout)',
      [
        ('Haptics switch, on by default', f('settings_haptics')),
        ('Widget: saving', f('widget_saving')),
        ('Widget: last saved', f('widget_last')),
        ('Widget: nothing yet', f('widget_empty')),
        ('Widget at 1.3x', f('widget_saving_text130')),
      ],
    ),
    (
      'At 1.3x text',
      [
        ('Share card', f('share_ready_text130')),
        ('Tinted card', f('tint_cool_text130')),
        ('Ready to post', f('library_ready_text130')),
        ('Group chips scroll', f('library_site_text130')),
        ('Haptics row', f('settings_haptics_text130')),
      ],
    ),
    (
      '412 x 915',
      [
        ('Share card', f('share_ready', '412x915')),
        ('Tinted card', f('tint_cool', '412x915')),
        ('Ready to post', f('library_ready', '412x915')),
        ('By channel', f('library_channel', '412x915')),
        ('Widget', f('widget_saving', '412x915')),
      ],
    ),
  ];

  final images = <String, ui.Image>{};
  for (final path in [
    for (final (_, items) in rows)
      for (final (_, p) in items) p,
  ]) {
    if (File(path).existsSync()) images[path] = await _img(path);
  }
  const cols = 5;
  final width = margin * 2 + cols * colW + (cols - 1) * gap;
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
  for (final (n, part) in parts.indexed) {
    final height = titleH + margin + [for (final i in part) blocks[i].$1].fold(0.0, (a, b) => a + b) + margin;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFF0B0B0D));
    _text(canvas, 'New features · part ${n + 1} of ${parts.length}', Offset(margin, margin), size: 40);
    _text(
      canvas,
      'Tint, share card, Library groups, haptics, widget. 360 x 800 unless marked.',
      Offset(margin, margin + 54),
      size: 22,
      color: Tone.text2,
      weight: FontWeight.w400,
    );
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
        canvas.drawRect(
          rect,
          Paint()
            ..color = Tone.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      y += h;
    }
    final board = await recorder.endRecording().toImage(width.round(), height.round());
    final bytes = await board.toByteData(format: ui.ImageByteFormat.png);
    await File('$_out/../features-board-${n + 1}.png').writeAsBytes(bytes!.buffer.asUint8List());
  }
}
