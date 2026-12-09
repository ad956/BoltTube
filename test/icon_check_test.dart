// The bolt's icon check sheet: the launcher at 48, 36 and 24 dp on dark and
// light wallpaper and in a row of six app icons, the themed icon dark and
// light, the status bar dark and light, and the Library numerals.
// Run with: flutter test test/icon_check_test.dart --dart-define=SHOTS=true
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bolttube/core/brand.dart';
import 'package:bolttube/core/theme.dart' show buildTheme;
import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/ui/matrix.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/icon_art.dart';

const _enabled = bool.fromEnvironment('SHOTS');
const _out = String.fromEnvironment('SHOTS_DIR', defaultValue: '../docs/r5/2o');
const _res = 'android/app/src/main/res/drawable';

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

Widget _label(String s, [Color c = Tone.text2]) => Padding(
  padding: const EdgeInsets.only(top: 8),
  child: Text(s, style: Txt.tag.copyWith(color: c)),
);

Widget _sizes({required bool light}) => Container(
  padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
  decoration: BoxDecoration(color: light ? const Color(0xFFDAD6E2) : const Color(0xFF1B1A20), borderRadius: BorderRadius.circular(16)),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      for (final s in const [48.0, 36.0, 24.0]) ...[
        Column(children: [AdaptiveIcon(size: s), _label('${s.toInt()} dp', light ? const Color(0xFF3A3842) : Tone.text2)]),
        const SizedBox(width: 22),
      ],
    ],
  ),
);

Widget _themed() => Container(
  padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
  decoration: BoxDecoration(color: const Color(0xFF1B1A20), borderRadius: BorderRadius.circular(16)),
  child: Row(
    children: [
      Column(children: [const AdaptiveIcon(size: 48, themed: true), _label('themed, dark')]),
      const SizedBox(width: 28),
      Column(children: [const AdaptiveIcon(size: 48, themed: true, light: true), _label('themed, light')]),
    ],
  ),
);

Widget _status({required bool light}) {
  final ink = light ? const Color(0xFF1B1A20) : Colors.white;
  return Container(
    width: 300,
    height: 36,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(color: light ? const Color(0xFFF1EEF6) : Colors.black, borderRadius: BorderRadius.circular(10)),
    child: Row(
      children: [
        Text('18:09', style: TextStyle(fontFamily: fontUi, fontSize: 14, fontWeight: FontWeight.w500, color: ink)),
        const SizedBox(width: 8),
        SmallMark(size: 18, colour: ink),
        const SizedBox(width: 4),
        SmallMark(size: 18, colour: ink),
        const Spacer(),
        Icon(Icons.wifi_rounded, size: 16, color: ink),
        const SizedBox(width: 4),
        Icon(Icons.battery_5_bar_rounded, size: 16, color: ink),
      ],
    ),
  );
}

Widget _row() => Container(
  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
  decoration: BoxDecoration(color: const Color(0xFF26252D), borderRadius: BorderRadius.circular(16)),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (icon, back, name) in [
        (Icons.chat_bubble_rounded, const Color(0xFF22C55E), 'Chat'),
        (Icons.photo_camera_rounded, const Color(0xFF3B82F6), 'Camera'),
        (null, Colors.black, appName),
        (Icons.place_rounded, const Color(0xFF0EA5E9), 'Maps'),
        (Icons.sticky_note_2_rounded, const Color(0xFFFFC107), 'Notes'),
        (Icons.settings_rounded, const Color(0xFF71717A), 'Settings'),
      ]) ...[
        Column(children: [icon == null ? const AdaptiveIcon(size: 48) : genericIcon(48, back, icon), const SizedBox(height: 6), Text(name, style: iconLabel(Tone.text))]),
        const SizedBox(width: 18),
      ],
    ],
  ),
);

Future<void> _shot(WidgetTester tester, Size size, Widget child, String file, {double ratio = 2}) async {
  tester.view
    ..physicalSize = size * ratio
    ..devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('shot'),
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: Scaffold(backgroundColor: Tone.page, body: child)),
    ),
  );
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final f = File('$_out/$file.png');
    await f.create(recursive: true);
    await f.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  // The drawables are converted from docs/r5/logo-r3 by hand; this keeps them
  // and the app's own copy of the bolt the same 74 dots.
  test('drawables carry the 74-dot bolt', () {
    int circles(String f) => RegExp(r'a[\d.]+,[\d.]+ 0 1,0 [\d.]+,0').allMatches(File('$_res/$f').readAsStringSync()).length;
    expect(boltDots, hasLength(74));
    expect(circles('ic_launcher_foreground.xml'), 74);
    expect(circles('ic_launcher_monochrome.xml'), 74);
    expect(circles('ic_splash_dim.xml'), 74);
    int squares(String f) => RegExp(r'M[\d.]+ [\d.]+h').allMatches(File('$_res/$f').readAsStringSync()).length;
    expect(squares('ic_stat_bolttube.xml'), 74);
    expect(squares('widget_mark.xml'), 74);
    expect(boltDots.where(boltTip), hasLength(3));
  });

  testWidgets('icon_check', (tester) async {
    await _shot(
      tester,
      const Size(760, 400),
      Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [_sizes(light: false), const SizedBox(width: 16), _sizes(light: true)]),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _themed(),
                const SizedBox(width: 16),
                Column(children: [_status(light: false), const SizedBox(height: 10), _status(light: true)]),
              ],
            ),
            const SizedBox(height: 16),
            _row(),
          ],
        ),
      ),
      'icon_check_760x400',
    );
  }, skip: !_enabled);

  // All ten numerals at Library size, plus the figures Library shows.
  testWidgets('digits_strip', (tester) async {
    await _shot(
      tester,
      const Size(420, 190),
      const Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DotDigits('0123456789', pixel: 4.2, ghost: false),
            SizedBox(height: 18),
            Row(children: [DotDigits('3.6', pixel: 4.2, ghost: false), SizedBox(width: 24), DotDigits('9', pixel: 4.2, ghost: false), SizedBox(width: 24), DotDigits('2.5', pixel: 4.2, ghost: false)]),
            SizedBox(height: 18),
            Row(children: [DotDigits('56', pixel: 4.2, ghost: false), SizedBox(width: 24), DotDigits('5', pixel: 4.2, ghost: false), SizedBox(width: 24), DotDigits('6', pixel: 4.2, ghost: false), SizedBox(width: 24), DotDigits('0:56', pixel: 4.2, ghost: false)]),
          ],
        ),
      ),
      'digits_420x190',
      ratio: 3,
    );
  }, skip: !_enabled);
}
