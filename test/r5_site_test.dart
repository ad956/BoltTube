// Website screenshots from the site seed (support/fake_engine.dart
// siteRecords): Home, Library, the notification shade (a MOCK) and the
// widget (a Flutter copy of the RemoteViews), 360 wide.
// Run with: flutter test test/r5_site_test.dart --dart-define=SHOTS=true
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bolttube/core/theme.dart' show buildTheme;
import 'package:bolttube/data/models.dart';
import 'package:bolttube/ui/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';
import 'support/shade_mock.dart';
import 'support/widget_mock.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/2p');
const _thumbs = 'scratch/thumbs';

const _thumbFor = {
  'agent-327': 'agent',
  'sintel': 'sintel_max',
  'big-buck-bunny': 'bbb',
  'tears-of-steel': 'tos_max',
  'elephants-dream': 'elephants',
};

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
  await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}

List<DownloadRecord> _records() {
  final all = siteRecords(DateTime.now());
  for (final r in all) {
    final t = _thumbFor[r.id];
    if (t != null) r.thumbPath = _thumb(t);
  }
  return all;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  void shot(String name, Future<Widget> Function() build, {Future<void> Function(WidgetTester t)? then}) {
    testWidgets(name, (tester) async {
      tester.view
        ..physicalSize = const Size(360, 800) * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      // Decode the stills for real first; a load started inside the fake clock never finishes.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final element = tester.element(find.byType(Overlay).first);
      await tester.runAsync(() async {
        for (final t in {..._thumbFor.values, 'tos_wide'}) {
          final p = _thumb(t);
          if (p != null) await precacheImage(FileImage(File(p)), element);
        }
      });
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: Material(type: MaterialType.transparency, child: await build())),
        ),
      );
      await tester.pump();
      if (then != null) await then(tester);
      await tester.pump(const Duration(milliseconds: 900));
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final f = File('$_out/${name}_360x800.png');
        await f.create(recursive: true);
        await f.writeAsBytes(bytes!.buffer.asUint8List());
      });
      await tester.pumpWidget(const SizedBox());
    }, skip: !_enabled);
  }

  shot('site_home', () async => Shell(state: await fakeState(records: _records()), readClipboard: false));
  shot('site_library', () async => Shell(state: await fakeState(records: _records()), initialTab: 2, readClipboard: false));
  // Its own numbers, so the site never shows the hero card's 62% / 0:42 / 3.1 MB/s twice.
  shot('site_shade', () async => ShadeMock(
    icons: const [sysSaving, sysDone],
    cards: [
      DownloadCardMock(
        colour: sysSaving,
        title: 'Tears of Steel',
        text: '41% · 1:55\u00A0left · 2.4\u00A0MB/s',
        percent: 41,
        still: _thumb('tos_wide'),
        actions: const ['Pause', 'Cancel'],
      ),
      DownloadCardMock(colour: sysDone, title: 'Elephants Dream', text: 'Saved to Movies/BoltTube', still: _thumb('elephants'), actions: const ['Open'], when: '2m'),
    ],
  ));
  // A 4 x 2 widget, 328 dp wide at its natural height, on a plain wallpaper.
  shot('site_widget', () async => ColoredBox(
    color: const Color(0xFF1B1A20),
    // A column gives the widget an open height, as the home screen grid does.
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 328,
          child: WidgetMock(title: 'Agent 327: Operation Barbershop', percent: 62, eta: '0:42', still: _thumb('agent')),
        ),
      ],
    ),
  ));
}
