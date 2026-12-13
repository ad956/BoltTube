// Renders every screen at phone sizes with the real fonts, for visual review.
// Run with: flutter test test/render_screens_test.dart --dart-define=SHOTS=true
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/theme.dart';
import 'package:bolttube/data/app_state.dart';
import 'package:bolttube/ui/app.dart';
import 'package:bolttube/ui/screens/convert_sheet.dart';
import 'package:bolttube/ui/screens/link_sheet.dart';
import 'package:bolttube/ui/screens/onboarding.dart';
import 'package:bolttube/ui/screens/player.dart';
import 'package:bolttube/ui/screens/settings.dart';
import 'package:bolttube/ui/screens/sheet.dart';
import 'package:bolttube/ui/screens/splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _sizes = [Size(360, 800), Size(412, 915)];
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: 'scratch/shots');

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

Future<void> _precacheArt(WidgetTester tester) async {
  final element = tester.element(find.byType(Overlay).first);
  await tester.runAsync(() async {
    for (final name in ['welcome', 'notifications', 'share', 'emptyLibrary', 'emptyQueue', 'error', 'icon']) {
      if (!File('assets/art/$name.png').existsSync()) continue;
      await precacheImage(AssetImage('assets/art/$name.png'), element);
    }
  });
}

Future<void> _shot(WidgetTester tester, String name, Size size) async {
  await tester.pump(const Duration(milliseconds: 900));
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_out/${name}_${size.width.toInt()}x${size.height.toInt()}.png');
    await file.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Widget _frame(Widget child) => RepaintBoundary(
  key: const ValueKey('shot'),
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  Future<void> render(
    String name,
    Future<Widget> Function() build, {
    Future<void> Function(WidgetTester tester)? then,
  }) async {
    for (final size in _sizes) {
      testWidgets('$name ${size.width.toInt()}', (tester) async {
        tester.view
          ..physicalSize = size * 3
          ..devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final widget = await build();
        await tester.pumpWidget(_frame(widget));
        await _precacheArt(tester);
        await tester.pump();
        if (then != null) await then(tester);
        await _shot(tester, name, size);
        await tester.pumpWidget(const SizedBox());
      }, skip: !_enabled);
    }
  }

  final now = DateTime.now();
  Future<AppState> full() => fakeState(records: sampleRecords(now));
  Future<AppState> empty() => fakeState();

  render('home', () async => Shell(state: await full(), readClipboard: false));
  render('home_empty', () async => Shell(state: await empty(), readClipboard: false));
  render('queue', () async => Shell(state: await full(), initialTab: 1, readClipboard: false));
  render('queue_empty', () async => Shell(state: await empty(), initialTab: 1, readClipboard: false));
  render('library', () async => Shell(state: await full(), initialTab: 2, readClipboard: false));
  render('library_empty', () async => Shell(state: await empty(), initialTab: 2, readClipboard: false));
  render('settings', () async => SettingsScreen(state: await full()));
  render('onboarding_1', () async => OnboardingScreen(state: await empty(), onDone: () {}));
  render('onboarding_2', () async => OnboardingScreen(state: await empty(), onDone: () {}, initialPage: 1));
  render('onboarding_3', () async => OnboardingScreen(state: await empty(), onDone: () {}, initialPage: 2));
  render('splash', () async => SplashScreen(onDone: () {}, progress: SplashScreen.length));
  // Beats of the splash: ripple, strike, settle, the name.
  for (final (name, p) in const [('splash_1_ripple', 0.3), ('splash_2_strike', 0.78), ('splash_3_settle', 1.25), ('splash_4_word', 1.7)]) {
    render(name, () async => SplashScreen(onDone: () {}, progress: p));
  }
  render('home_one', () async => Shell(state: await fakeState(records: sampleRecords(now).where((r) => r.id == 'sintel').toList()), readClipboard: false));
  render('library_audio_empty', () async => Shell(state: await fakeState(records: sampleRecords(now).where((r) => r.id == 'sintel').toList()), initialTab: 2, readClipboard: false), then: (t) async {
    await t.tap(find.textContaining('Audio').first);
    await t.pump(const Duration(milliseconds: 300));
  });
  render('library_menu', () async => Shell(state: await full(), initialTab: 2, readClipboard: false), then: (t) async {
    await t.tap(find.text('Sintel').first);
    await t.pump(const Duration(milliseconds: 600));
  });
  render('settings_tab', () async => Shell(state: await full(), initialTab: 3, readClipboard: false));
  render('home_scrolled', () async => Shell(state: await full(), readClipboard: false), then: (t) async {
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -700));
    await t.pump(const Duration(milliseconds: 300));
  });
  render('player_audio', () async {
    final s = await full();
    return PlayerScreen(state: s, record: s.saved.firstWhere((r) => r.kind == MediaKind.audio));
  });

  Future<void> openSheet(WidgetTester tester, AppState s, {bool preload = true}) async {
    final context = tester.element(find.byType(Scaffold).first);
    showAppSheet<void>(
      context,
      (_) => DownloadSheet(
        state: s,
        url: 'https://www.youtube.com/watch?v=eRsGyueVLvQ',
        preloaded: preload ? MediaInfo.fromJson(sampleInfo()) : null,
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  late AppState sheetState;
  render('sheet_video', () async {
    sheetState = await full();
    return Shell(state: sheetState, readClipboard: false);
  }, then: (t) => openSheet(t, sheetState));

  render('sheet_audio', () async {
    sheetState = await full();
    return Shell(state: sheetState, readClipboard: false);
  }, then: (t) async {
    await openSheet(t, sheetState);
    await t.tap(find.text('Audio'));
    await t.pump(const Duration(milliseconds: 400));
  });

  render('sheet_loading', () async {
    sheetState = await fakeState(api: _SlowApi(), records: sampleRecords(now));
    return Shell(state: sheetState, readClipboard: false);
  }, then: (t) => openSheet(t, sheetState, preload: false));

  render('sheet_error', () async {
    sheetState = await fakeState(
      api: FakeEngineApi(
        infoError: PlatformException(code: 'engine', message: 'ERROR: [youtube] eRsGyueVLvQ: Video unavailable'),
      ),
      records: sampleRecords(now),
    );
    return Shell(state: sheetState, readClipboard: false);
  }, then: (t) async {
    await openSheet(t, sheetState, preload: false);
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Details'));
    await t.pump(const Duration(milliseconds: 400));
  });

  render('sheet_options', () async {
    sheetState = await full();
    return Shell(state: sheetState, readClipboard: false);
  }, then: (t) async {
    await openSheet(t, sheetState);
    // Extras are always shown now; nothing to open.
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(milliseconds: 300));
  });

  render('convert_sheet', () async {
    sheetState = await full();
    return Shell(state: sheetState, readClipboard: false);
  }, then: (t) async {
    showConvertSheet(t.element(find.byType(Scaffold).first), sheetState, sheetState.saved.first);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  });

  render('link_sheet', () async => Shell(state: await empty(), readClipboard: false), then: (t) async {
    showLinkSheet(t.element(find.byType(Scaffold).first), initial: 'https://vimeo.com/1084537');
    await t.pump(const Duration(milliseconds: 600));
  });
}

class _SlowApi extends FakeEngineApi {
  @override
  Future<String> fetchInfo(String url) => Completer<String>().future;
}
