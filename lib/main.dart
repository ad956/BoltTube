import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bridge/engine.dart';
import 'core/theme.dart';
import 'data/app_state.dart';
import 'data/playback.dart';
import 'ui/app.dart';
import 'ui/screens/share_card.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Geist', 'Geist Mono'], await rootBundle.loadString('assets/fonts/Geist-OFL.txt'));
    yield LicenseEntryWithLineBreaks(['yt-dlp'], await rootBundle.loadString('assets/licenses/yt-dlp-Unlicense.txt'));
    yield LicenseEntryWithLineBreaks(['Python'], await rootBundle.loadString('assets/licenses/Python-PSF.txt'));
    yield LicenseEntryWithLineBreaks(['QuickJS'], await rootBundle.loadString('assets/licenses/QuickJS-MIT.txt'));
    // FFmpeg is built with x264 here, which makes the build GPL; youtubedl-android is GPL-3.0.
    final gpl = await rootBundle.loadString('assets/licenses/GPL-3.0.txt');
    yield LicenseEntryWithLineBreaks(['FFmpeg'], 'This build of FFmpeg includes GPL parts (x264) and is licensed under the GNU General Public License, version 2 or later. The version 3 text follows.\n\n$gpl');
    yield LicenseEntryWithLineBreaks(['youtubedl-android'], gpl);
    yield LicenseEntryWithLineBreaks(['gallery-dl'], await rootBundle.loadString('assets/licenses/gallery-dl-GPL-2.0.txt'));
    yield LicenseEntryWithLineBreaks(['requests', 'urllib3', 'idna', 'certifi', 'charset-normalizer'], await rootBundle.loadString('assets/licenses/gallery-dl-deps.txt'));
    yield LicenseEntryWithLineBreaks(['Octicons'], await rootBundle.loadString('assets/licenses/Octicons-MIT.txt'));
  });
  final engine = Engine();
  // Unpacking the runtime takes a few seconds on first launch, so start early.
  engine.init().ignore();
  await Playback.start();
  final state = AppState(engine: engine, prefs: await SharedPreferences.getInstance());
  await state.load();
  unawaited(state.checkAppUpdate());
  runApp(BoltTubeApp(state: state));
}

/// Calls into ShareActivity.kt: `openApp` hands the link to the full app.
const shareChannel = MethodChannel('app/share');

/// The share card, run by ShareActivity in its own see-through window over
/// the app the link came from.
@pragma('vm:entry-point')
Future<void> shareMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  final engine = Engine();
  engine.init().ignore();
  // Taken before load(), which would otherwise queue it for the download sheet.
  final url = await engine.takePendingSharedUrl();
  final state = AppState(engine: engine, prefs: await SharedPreferences.getInstance());
  await state.load();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      color: Colors.transparent,
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: ShareCard(
          state: state,
          url: url,
          onClose: SystemNavigator.pop,
          onChoose: (url) => shareChannel.invokeMethod<void>('openApp', url),
        ),
      ),
    ),
  );
}
