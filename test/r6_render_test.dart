// Round 6 renders: the player upright and full screen (portrait and
// landscape), the reactive meter, the playlist and pasted-link sheets, the
// parallel setting, the queue with two running, and filmstrips of the two
// dot animations. Then the board, in parts no taller than 3200 px.
// Run with: flutter test test/r6_render_test.dart --dart-define=SHOTS=true
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/errors.dart';
import 'package:bolttube/core/theme.dart' show buildTheme;
import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/data/app_state.dart';
import 'package:bolttube/data/models.dart';
import 'package:bolttube/ui/app.dart';
import 'package:bolttube/ui/dot_art.dart';
import 'package:bolttube/ui/screens/batch_sheet.dart';
import 'package:bolttube/ui/screens/player.dart';
import 'package:bolttube/ui/screens/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

import 'support/fake_engine.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r6');
const _thumbs = 'scratch/thumbs';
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

DownloadRecord _saved(String id, String title, {MediaKind kind = MediaKind.video, int? w, int? h, String thumb = 'tos_max', int secs = 734, String ext = 'mp4', String quality = '720p', String site = 'vimeo', int mb = 365}) =>
    DownloadRecord(
      id: id,
      url: 'https://vimeo.com/$id',
      site: site,
      title: title,
      kind: kind,
      qualityLabel: quality,
      selector: 'b',
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
      finishedAt: DateTime.now().subtract(const Duration(days: 3)),
      uploader: 'Blender Studio',
      durationSec: secs,
      state: JobState.done,
      percent: 100,
      sizeBytes: mb * _mb,
      mediaUri: 'content://media/external/$id',
      fileName: '$title.$ext',
      folder: kind == MediaKind.audio ? 'Music/BoltTube' : 'Movies/BoltTube',
      width: w,
      height: h,
    )..thumbPath = _thumb(thumb);

/// A song-shaped loudness: a verse, a louder chorus with a beat and a hit
/// every two seconds, a quiet break. Scaled as Envelope.levels does on the
/// phone: the 98th percentile at 78 % of the height, hits above it.
Uint8List _envelope(int seconds) {
  final r = Random(7);
  final raw = [
    for (var i = 0; i < seconds * loudnessRate; i++)
      () {
        final s = i / loudnessRate;
        final section = (s % 60) < 25 ? 0.45 : ((s % 60) < 50 ? 0.8 : 0.25);
        final beat = exp(-((s * 2) % 1) * 6);
        final hit = section > 0.5 && (s % 2) < 0.08 ? 0.45 : 0.0;
        return section * (0.55 + 0.45 * beat + hit) + r.nextDouble() * 0.12;
      }(),
  ];
  final sorted = [...raw]..sort();
  final ref = sorted[((sorted.length - 1) * 0.98).toInt()];
  double level(double x) => x <= 1 ? 0.78 * pow(max(0.0, x), 0.7) : 0.78 + 0.22 * min(1.0, (x - 1) / 0.5);
  return Uint8List.fromList([for (final v in raw) (level(v / ref) * 255).toInt()]);
}

VideoPlayerController _controller(DownloadRecord r, {bool playing = false, double at = 0.12, Size? size}) {
  final c = VideoPlayerController.networkUrl(Uri.parse('https://example.org/x.mp4'));
  final length = Duration(seconds: r.durationSec ?? 600);
  c.value = VideoPlayerValue(duration: length, position: length * at, size: size ?? const Size(1280, 720), isInitialized: true, isPlaying: playing);
  return c;
}

Widget _frame(Widget child) => RepaintBoundary(
  key: const ValueKey('shot'),
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: child),
);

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

Future<void> _precache(WidgetTester tester) async {
  final element = tester.element(find.byType(Overlay).first);
  await tester.runAsync(() async {
    for (final t in ['agent', 'bbb', 'elephants', 'sintel_max', 'spring', 'tos_max', 'sintel']) {
      final path = _thumb(t);
      if (path != null) await precacheImage(FileImage(File(path)), element);
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  void shot(String name, Size size, Future<Widget> Function(WidgetTester t) build, {Future<void> Function(WidgetTester t)? then, Size? after}) {
    testWidgets(name, (tester) async {
      tester.view
        ..physicalSize = size * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_frame(const SizedBox()));
      await _precache(tester);
      await tester.pumpWidget(_frame(await build(tester)));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
      if (then != null) await then(tester);
      if (after != null) {
        tester.view.physicalSize = after * 3;
        await tester.pump();
      }
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final s = after ?? size;
      await _capture(tester, '${name}_${s.width.toInt()}x${s.height.toInt()}');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
    }, skip: !_enabled);
  }

  const phone = Size(360, 800), wide = Size(800, 360);
  final wideVideo = _saved('tos', 'Tears of Steel', w: 1280, h: 720);
  // About 20 MB: 0:41 at 720p.
  final tallVideo = _saved('charge', 'Charge, teaser (Short)', w: 720, h: 1280, thumb: 'agent', secs: 41, quality: '720p', mb: 20);
  final song = _saved('theme', 'Sintel, main theme', kind: MediaKind.audio, thumb: 'sintel_max', secs: 192, ext: 'mp4', quality: 'M4A · Original quality', site: 'soundcloud', mb: 6);

  Future<AppState> state([FakeEngineApi? api]) => fakeState(api: api ?? (FakeEngineApi()..envelope = _envelope(192)), records: [wideVideo, tallVideo, song]);

  // 1 · Player
  shot('player_wide_upright', phone, (t) async => PlayerScreen(state: await state(), record: wideVideo, controller: _controller(wideVideo, playing: true)));
  shot('player_tall_upright', phone, (t) async => PlayerScreen(state: await state(), record: tallVideo, controller: _controller(tallVideo, playing: true, size: const Size(720, 1280))));
  shot('player_tall_upright_hidden', phone, (t) async => PlayerScreen(state: await state(), record: tallVideo, controller: _controller(tallVideo, playing: true, size: const Size(720, 1280))),
      then: (t) async => t.pump(const Duration(seconds: 4)));
  shot('player_full_landscape', phone, (t) async => PlayerScreen(state: await state(), record: wideVideo, controller: _controller(wideVideo)),
      then: (t) async {
        await t.tap(find.byTooltip('Full screen').first);
        await t.pump();
      }, after: wide);
  shot('player_full_portrait_tall', phone, (t) async => PlayerScreen(state: await state(), record: tallVideo, controller: _controller(tallVideo, size: const Size(720, 1280))),
      then: (t) async {
        await t.tap(find.byTooltip('Full screen').first);
        await t.pump();
      });
  shot('player_full_lock_landscape', phone, (t) async => PlayerScreen(state: await state(), record: tallVideo, controller: _controller(tallVideo, size: const Size(720, 1280))),
      then: (t) async {
        await t.tap(find.byTooltip('Full screen').first);
        await t.pump();
        // Auto, then portrait, then landscape.
        await t.tap(find.bySemanticsLabel('Rotation: auto'));
        await t.pump();
        await t.tap(find.bySemanticsLabel('Rotation: portrait'));
        await t.pump();
      }, after: wide);
  shot('player_sideways_controls_hidden', wide, (t) async => PlayerScreen(state: await state(), record: wideVideo, controller: _controller(wideVideo, playing: true)),
      then: (t) async {
        await t.tapAt(const Offset(400, 180));
        await t.pump();
      });

  // 2 · The meter reacting: the same song at a quiet verse, the chorus, and paused in the break.
  for (final (name, at, playing) in const [('meter_verse', 0.06, true), ('meter_chorus', 0.18, true), ('meter_paused_break', 0.28, false)]) {
    shot('player_audio_$name', phone, (t) async => PlayerScreen(state: await state(), record: song, controller: _controller(song, playing: playing, at: at)));
  }

  // 3 · Playlists, pasted links and the parallel setting
  final entries = [
    for (final (i, (title, secs, thumb)) in const [
      ('Sintel', 888, 'sintel_max'), ('Big Buck Bunny', 596, 'bbb'), ('Tears of Steel', 734, 'tos_max'), ('Elephants Dream', 654, 'elephants'),
      ('Spring', 464, 'spring'), ('Agent 327: Operation Barbershop', 231, 'agent'), ('Cosmos Laundromat', 730, 'sintel'),
    ].indexed)
      PlaylistEntry(url: 'https://vimeo.com/${1000 + i}', title: title, durationSec: secs, thumbnail: _thumb(thumb), uploader: 'Blender Studio'),
  ];
  Widget sheet(Widget child) => Scaffold(
    backgroundColor: Tone.page,
    body: Align(
      alignment: Alignment.bottomCenter,
      child: DecoratedBox(
        decoration: const BoxDecoration(color: Tone.surface1, borderRadius: BorderRadius.vertical(top: Radius.circular(Corner.sheet)), border: Border(top: BorderSide(color: Tone.hairline))),
        child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 740), child: Padding(padding: const EdgeInsets.only(top: 26), child: child)),
      ),
    ),
  );
  shot('batch_playlist', phone, (t) async {
    final s = await state();
    return sheet(BatchSheet(state: s, urls: const ['https://www.youtube.com/playlist?list=PL1'], preloaded: entries));
  }, then: (t) async {
    await t.tap(find.text('Big Buck Bunny'));
    await t.pump();
  });
  shot('batch_pasted_audio', phone, (t) async {
    final s = await state();
    return sheet(BatchSheet(
      state: s,
      urls: const ['https://vimeo.com/1', 'https://vimeo.com/2', 'https://vimeo.com/3', 'https://bad.example/x'],
      preloaded: entries.take(3).toList(),
      failedForTest: [('https://bad.example/x', mapEngineError("ERROR: Unsupported URL: https://bad.example/x"))],
    ));
  }, then: (t) async {
    await t.tap(find.text('Audio'));
    await t.pump();
  });
  shot('batch_reading', phone, (t) async {
    final s = await fakeState(api: _Reads());
    return sheet(BatchSheet(
      state: s,
      urls: const ['https://vimeo.com/76979871', 'https://vimeo.com/1084537', 'https://vimeo.com/channels/staffpicks/52843511', 'https://soundcloud.com/blender-foundation/sintel-theme'],
    ));
  });
  shot('settings_parallel', phone, (t) async => SettingsScreen(state: await state()), then: (t) async {
    await t.drag(find.byType(ListView), const Offset(0, -300));
    await t.pump();
  });
  shot('queue_parallel', phone, (t) async {
    final now = DateTime.now();
    DownloadRecord job(String id, String title, String thumb, JobState st, double pct, int mb, {String quality = '1080p', int? eta, int? speed}) => DownloadRecord(
      id: id, url: 'https://vimeo.com/$id', site: 'vimeo', title: title, kind: MediaKind.video, qualityLabel: quality, selector: 'b',
      createdAt: now, state: st, percent: pct, etaSec: eta, speedBps: speed, expectedBytes: mb * _mb, paced: true,
    )..thumbPath = _thumb(thumb);
    // Time left is size left ÷ speed. Agent 327 keeps the website's 62 % and
    // 0:42: 38 % of 238 MiB is 94.8 million bytes, at 2.26 million a second
    // while it shares the line. Cosmos: 79 % of 802 MiB at 1.9 million a
    // second is 5:50.
    const agentSpeed = 2258000, cosmosSpeed = 1900000;
    final s = await fakeState(records: [
      job('p1', 'Agent 327: Operation Barbershop', 'agent', JobState.downloading, 62, 238, eta: 42, speed: agentSpeed),
      job('p2', 'Cosmos Laundromat', 'sintel', JobState.downloading, 21, 802, eta: 350, speed: cosmosSpeed),
      job('p3', 'Spring', 'spring', JobState.queued, 0, 480),
      job('p4', 'Elephants Dream', 'elephants', JobState.queued, 0, 515),
    ]);
    // Live numbers arrive as engine events, as on the phone.
    s.engine.onJobUpdate(JobUpdate(jobId: 'p1', state: JobState.downloading, percent: 62, etaSec: 42, speedBps: agentSpeed));
    s.engine.onJobUpdate(JobUpdate(jobId: 'p2', state: JobState.downloading, percent: 21, etaSec: 350, speedBps: cosmosSpeed));
    return Shell(state: s, initialTab: 1, readClipboard: false);
  });

  // 4 · Filmstrips: six frames 1/60 s apart, then six 1/10 s apart.
  for (final scene in [DotScene.inbox, DotScene.flow]) {
    final period = scene == DotScene.inbox ? 2600.0 : 2400.0;
    for (final (label, gapMs) in const [('frames', 1000 / 60), ('tenths', 100.0)]) {
      shot('motion_${scene.name}_$label', const Size(360, 330), (t) async => Scaffold(
        backgroundColor: Tone.page,
        body: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (var i = 0; i < 6; i++) DotArt(scene, width: 164, field: false, frame: (0.3 + i * gapMs / period) % 1)],
          ),
        ),
      ));
    }
  }

  testWidgets('board', (tester) async {
    await tester.runAsync(_composeBoard);
  }, skip: !_enabled, timeout: const Timeout(Duration(minutes: 3)));
}

/// Answers the first link, finds the second private, and holds the rest, so
/// the reading sheet shows a read row, a failed row, one being read and one waiting.
class _Reads extends FakeEngineApi {
  @override
  Future<String> fetchInfo(String url) async {
    if (url.endsWith('1084537')) throw PlatformException(code: 'engine', message: 'ERROR: [vimeo] 1084537: Private video');
    if (url.endsWith('76979871')) return super.fetchInfo(url);
    return Completer<String>().future;
  }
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

/// docs/r6/r6-board-1.png, -2.png and so on, each no taller than 3200 px.
Future<void> _composeBoard() async {
  const gap = 24.0, margin = 48.0, labelH = 40.0, headH = 48.0, maxH = 3200.0, width = 2600.0;
  final blocks = <(String, int, List<(String, String)>)>[
    ('1 · Player upright: real shape, letterboxed; tap shows play and full screen', 4, [
      ('Wide video, just opened', _f('player_wide_upright')), ('Tall video (Short): held to 30 %, pillarboxed', _f('player_tall_upright')),
      ('Tall, playing: the overlay hides after 3 s', _f('player_tall_upright_hidden')), ('Tall, full screen: AUTO keeps portrait', _f('player_full_portrait_tall')),
    ]),
    ('1 · Full screen and sideways', 2, [
      ('Wide video, full screen (AUTO -> landscape)', _f('player_full_landscape', '800x360')), ('Tall video locked to LANDSCAPE: letterboxed', _f('player_full_lock_landscape', '800x360')),
      ('Phone turned, controls hidden by a tap', _f('player_sideways_controls_hidden', '800x360')),
    ]),
    ('2 · The meter follows the song: verse, chorus, paused in the quiet break (label: M4A, was MP4)', 3, [
      ('Verse, playing', _f('player_audio_meter_verse')), ('Chorus, playing', _f('player_audio_meter_chorus')), ('Break, paused: bars still', _f('player_audio_meter_paused_break')),
    ]),
    ('5 · Playlist, pasted links, parallel', 5, [
      ('Playlist: one quality, untick any', _f('batch_playlist')), ('Pasted links, audio, one left out', _f('batch_pasted_audio')), ('Reading links: read, private, reading, waiting', _f('batch_reading')),
      ('Settings: At the same time', _f('settings_parallel')), ('Queue: two running, two waiting', _f('queue_parallel')),
    ]),
    ('3 · Smoothness: six frames 1/60 s apart, then 1/10 s apart (stills cannot show fps)', 4, [
      ('Falling dots, 1/60 s', _f('motion_inbox_frames', '360x330')), ('Falling dots, 1/10 s', _f('motion_inbox_tenths', '360x330')),
      ('Onboarding wave, 1/60 s', _f('motion_flow_frames', '360x330')), ('Onboarding wave, 1/10 s', _f('motion_flow_tenths', '360x330')),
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

  for (final (n, part) in parts.indexed) {
    final height = titleH + margin + [for (final i in part) laid[i].$1].fold(0.0, (a, b) => a + b) + margin;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFF0B0B0D));
    _text(canvas, 'BoltTube, round 6 · player, meter, playlists, smoothness · part ${n + 1} of ${parts.length}', const Offset(margin, margin), size: 40);
    _text(canvas, 'Numbers match the items in app-report.md. Flutter renders with the app fonts at phone size; no phone screenshots. Video frames show the saved still (tests have no decoder).',
        const Offset(margin, margin + 54), size: 22, color: Tone.text2, weight: FontWeight.w400);
    var y = titleH + margin;
    for (final i in part) {
      final (h, cells, title) = laid[i];
      _text(canvas, title.toUpperCase(), Offset(margin, y), size: 22, color: Tone.accent, family: fontMono, weight: FontWeight.w500);
      for (final (label, path, r) in cells) {
        final rect = r.shift(Offset(0, y));
        _text(canvas, label, Offset(rect.left, rect.top - labelH + 8), size: 20, color: Tone.text2, weight: FontWeight.w500);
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
    await File('$_out/r6-board-${n + 1}.png').writeAsBytes(bytes!.buffer.asUint8List());
  }
}
