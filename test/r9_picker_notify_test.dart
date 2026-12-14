// The share card's photo picker, and a tap on a "saved" notification.
// Pictures for review: flutter test test/r9_picker_notify_test.dart --dart-define=SHOTS=true
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/theme.dart';
import 'package:bolttube/data/app_state.dart';
import 'package:bolttube/data/models.dart';
import 'package:bolttube/ui/app.dart';
import 'package:bolttube/ui/gallery_picker.dart';
import 'package:bolttube/ui/screens/share_card.dart';
import 'package:bolttube/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';

const _shots = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: 'scratch/shots');
const _post = 'https://www.instagram.com/p/abc123/';

/// What Pigeon says when the app's screen has not set up its side of the bridge.
PlatformException _noBridge() =>
    PlatformException(code: 'channel-error', message: 'Unable to establish connection on channel: "dev.flutter.pigeon.bolttube.EngineApi.init".');

/// An engine whose bridge is down for the first [downFor] calls of each kind.
class _LateBridgeApi extends FakeEngineApi {
  _LateBridgeApi({this.downFor = 3, super.jobs});

  final int downFor;
  int initCalls = 0;
  int listCalls = 0;

  @override
  Future<String> init() async {
    if (++initCalls <= downFor) throw _noBridge();
    return super.init();
  }

  @override
  Future<List<JobUpdate>> listJobs() async {
    if (++listCalls <= downFor) throw _noBridge();
    return super.listJobs();
  }
}

/// gallery-dl's messages for a post of [n] photos, each a file:// picture when [stills] are given.
List<dynamic> _photos(int n, [List<String>? stills]) => [
  [
    2,
    {'category': 'instagram', 'username': 'artwork.daily', 'description': 'Some things are beyond the understanding of the mind'},
  ],
  for (var i = 1; i <= n; i++)
    [
      3,
      stills == null ? 'https://cdn.example/$i.jpg' : Uri.file(stills[(i - 1) % stills.length]).toString(),
      {'category': 'instagram', 'username': 'artwork.daily', 'extension': 'jpg'},
    ],
];

MediaInfo _postInfo(int n, [List<String>? stills]) => GalleryPost.fromMessages(_photos(n, stills))!.toInfo(_post);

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

/// Plain painted stand-ins for a post's photos: soft gradients, no real art.
Future<List<String>> _paintStills() async {
  final dir = await Directory.systemTemp.createTemp('r9_stills');
  const pairs = [
    (Color(0xFF3B4A6B), Color(0xFFC9A36A)),
    (Color(0xFF2E3B2F), Color(0xFF8FA37A)),
    (Color(0xFF5A3A2E), Color(0xFFD9B08C)),
    (Color(0xFF39414F), Color(0xFF9AA8BF)),
    (Color(0xFF4A2F4F), Color(0xFFB98FC0)),
  ];
  final paths = <String>[];
  for (final (i, (a, b)) in pairs.indexed) {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    const size = Size(240, 300);
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(size.width, size.height), [a, b]));
    canvas.drawCircle(Offset(size.width * (0.3 + 0.1 * i), size.height * 0.4), 60, Paint()..color = b.withValues(alpha: 0.5));
    final image = await rec.endRecording().toImage(size.width.toInt(), size.height.toInt());
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final f = File('${dir.path}/still_$i.png');
    await f.writeAsBytes(png!.buffer.asUint8List());
    paths.add(f.path);
  }
  return paths;
}

/// File pictures decode on real async: give them a moment, then paint.
Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump();
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_out/$name.png');
    await file.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Widget _frame(Widget child) => RepaintBoundary(
  key: const ValueKey('shot'),
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: child),
);

Widget _card(AppState s, MediaInfo info) => Stack(
  children: [
    const Positioned.fill(child: ColoredBox(color: Color(0xFF14161B))),
    Positioned.fill(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: ShareCard(state: s, url: _post, preloaded: info, onClose: () {}, onChoose: (_) {}),
      ),
    ),
  ],
);

void _phone(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

DownloadRecord _queuedPhoto(String id) => DownloadRecord(
  id: id,
  url: _post,
  site: 'instagram',
  title: 'Some things are beyond the understanding of the mind (1/5)',
  kind: MediaKind.image,
  qualityLabel: 'Photo',
  selector: '1',
  createdAt: DateTime.now(),
);

JobUpdate _doneJob(String id) => JobUpdate(
  jobId: id,
  state: JobState.done,
  percent: 100,
  mediaUri: 'content://media/external/images/media/77',
  fileName: 'photo_1.jpg',
  folder: 'Pictures/BoltTube',
  sizeBytes: 412000,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  group('share card photo strip', () {
    test('every tile fits when they can stay a fair size', () {
      // A 360 dp phone leaves the strip about 308 dp.
      final size = GalleryPicker.stripTileSize(308, 5, 72);
      expect(5 * size + 4 * 8, lessThanOrEqualTo(308));
      expect(size, greaterThanOrEqualTo(GalleryPicker.minStripTile));
      // Room to spare: never wider than asked.
      expect(GalleryPicker.stripTileSize(600, 3, 72), 72);
    });

    test('a long post shows whole tiles and half of the next, to say it scrolls', () {
      final size = GalleryPicker.stripTileSize(308, 10, 72);
      final shown = (308 + 8) / (size + 8);
      expect(shown - shown.floor(), inInclusiveRange(0.35, 0.75));
      expect(size, lessThanOrEqualTo(72));
    });

    testWidgets('a 5-photo post on a small phone shows all five, and a plain Save button', (tester) async {
      _phone(tester, const Size(360, 800));
      final s = await fakeState();
      await tester.pumpWidget(_frame(_card(s, _postInfo(5))));
      await tester.pump(const Duration(milliseconds: 400));

      final card = tester.getRect(find.byType(Material).at(1));
      final tiles = find.bySemanticsLabel(RegExp(r'^Photo \d$'));
      expect(tiles, findsNWidgets(5));
      for (var i = 0; i < 5; i++) {
        expect(tester.getRect(tiles.at(i)).right, lessThanOrEqualTo(card.right), reason: 'photo ${i + 1} is inside the card');
      }
      // No grey bar waiting for a size a post never has.
      expect(find.byType(Skeleton), findsNothing);
      expect(find.text('Save 5 photos'), findsOneWidget);

      await tester.tap(tiles.at(1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Save 4 photos'), findsOneWidget);
    });
  });

  group('the engine bridge', () {
    test('a bridge that comes up late is waited for, never reported as a broken engine', () async {
      final api = _LateBridgeApi(downFor: 3);
      final s = await fakeState(api: api);
      await s.retryEngine();
      expect(s.engineError, isNull);
      expect(s.engineVersion, isNotNull);
    });

    test('no bridge at all is not "Engine not ready"; the next look tries again', () async {
      final api = _LateBridgeApi(downFor: 1000);
      final s = await fakeState(api: api);
      await s.retryEngine();
      expect(s.engineError, isNull, reason: 'the screen is not attached yet; the engine has not failed');
      expect(s.engineVersion, isNull);
    }, timeout: const Timeout(Duration(minutes: 1)));
  });

  group('a tap on a "saved" notification', () {
    test('adopts the share card\'s row and shows it saved, even while the bridge comes up', () async {
      // The share card queued a photo and the app's copy had not seen it yet.
      final card = await fakeState();
      // The card has read the link (seconds) before Save, so its start-up checks are done.
      await card.retryEngine();
      await card.reconcile();
      final made = await card.saveGallery(_postInfo(1), fromShareCard: true);
      final id = made.single.id;
      final app = AppState(
        engine: Engine(api: _LateBridgeApi(downFor: 2, jobs: [_doneJob(id)])),
        prefs: card.prefs,
        cacheThumbnails: false,
        haptics: SilentHaptics(),
      );
      await app.load();

      await app.showSaved(id);
      expect(app.focusSaved.value, id);
      final row = app.saved.where((r) => r.id == id);
      expect(row, hasLength(1), reason: 'the new photo is in the Library');
      expect(row.single.mediaUri, isNotNull);
    });

    Future<AppState> tapped(String id) async {
      final s = await fakeState(
        api: FakeEngineApi(jobs: [_doneJob(id)]),
        records: [...sampleRecords(DateTime.now()), _queuedPhoto(id)],
      );
      return s;
    }

    testWidgets('opens the Library and marks the new file', (tester) async {
      _phone(tester, const Size(360, 800));
      const id = 'insta-1';
      final s = await tapped(id);
      await tester.pumpWidget(_frame(Shell(state: s, readClipboard: false)));
      await tester.pump();

      s.incomingUrl = '$savedRequestPrefix$id';
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      s.notifyListeners();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Library'), findsWidgets);
      expect(find.textContaining('Some things are beyond'), findsOneWidget);
      expect(s.saved.any((r) => r.id == id), isTrue);
      if (_shots) await _shot(tester, 'notification_tap_library_360');
      await tester.pump(const Duration(seconds: 9));
    });
  });

  group('pictures', () {
    // Painted inside each test: dart:ui pictures only finish with real async.
    List<String> stills = const [];
    Future<void> paint(WidgetTester tester) async {
      if (stills.isEmpty) stills = (await tester.runAsync(_paintStills))!;
    }

    for (final size in const [Size(360, 800), Size(412, 915)]) {
      testWidgets('share card, 5 photos, ${size.width.toInt()}', (tester) async {
        _phone(tester, size);
        await paint(tester);
        final s = await fakeState();
        await tester.pumpWidget(_frame(_card(s, _postInfo(5, stills))));
        await _settleImages(tester);
        await tester.pump(const Duration(milliseconds: 400));
        // Leave three out, as in the report: one picked of five.
        final tiles = find.bySemanticsLabel(RegExp(r'^Photo \d$'));
        for (final i in [1, 2, 3, 4]) {
          await tester.tap(tiles.at(i));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pump(const Duration(milliseconds: 400));
        await _shot(tester, 'picker_5_photos_${size.width.toInt()}');
      }, skip: !_shots);
    }

    testWidgets('share card, 12 photos, 360', (tester) async {
      _phone(tester, const Size(360, 800));
      await paint(tester);
      final s = await fakeState();
      await tester.pumpWidget(_frame(_card(s, _postInfo(12, stills))));
      await _settleImages(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await _shot(tester, 'picker_12_photos_360');
    }, skip: !_shots);
  });
}
