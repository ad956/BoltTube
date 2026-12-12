import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../bridge/engine.dart';
import '../core/brand.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/app_state.dart';
import 'kit.dart';
import 'screens/batch_sheet.dart';
import 'screens/home.dart';
import 'screens/library.dart';
import 'screens/link_sheet.dart';
import 'screens/onboarding.dart';
import 'screens/queue.dart';
import 'screens/settings.dart';
import 'screens/splash.dart';

class BoltTubeApp extends StatefulWidget {
  const BoltTubeApp({super.key, required this.state, this.showSplash = true});

  final AppState state;
  final bool showSplash;

  @override
  State<BoltTubeApp> createState() => _BoltTubeAppState();
}

class _BoltTubeAppState extends State<BoltTubeApp> {
  late bool _splash = widget.showSplash;
  /// Read once, before this run marks the splash seen.
  late final bool _quickSplash;

  @override
  void initState() {
    super.initState();
    _quickSplash = widget.state.splashSeen;
    if (widget.showSplash) widget.state.markSplashSeen();
  }
  late final _shell = Shell(state: widget.state);

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: _splash
            ? SplashScreen(key: const ValueKey('splash'), quick: _quickSplash, onDone: () => setState(() => _splash = false))
            : ListenableBuilder(
                key: const ValueKey('main'),
                listenable: widget.state,
                // The same Shell each time: a change in the state rebuilds only the
                // parts that listen to it, not every tab from the top.
                builder: (context, _) => widget.state.settings.onboarded
                    ? _shell
                    : OnboardingScreen(state: widget.state, onDone: () => setState(() {})),
              ),
      ),
    );
  }
}

/// Home, Queue, Library and Settings behind four flat tabs.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.state, this.initialTab = 0, this.readClipboard = true, this.initialCopied});

  final AppState state;
  final int initialTab;
  final bool readClipboard;

  /// For previews: a link shown as already copied on Home.
  final String? initialCopied;

  /// Switches to the Queue tab from below a Shell; null when [context] has none
  /// (a pushed screen such as the player).
  static VoidCallback? queueOpener(BuildContext context) {
    final shell = context.findAncestorStateOfType<_ShellState>();
    return shell == null ? null : () => shell.mounted ? shell._go(1) : null;
  }

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late int _tab = widget.initialTab;

  void _go(int i) {
    if (i == 3) widget.state.markUpdateSeen();
    setState(() => _tab = i);
  }

  Future<void> _add() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final copied = findUrls(data?.text);
    final text = await showLinkSheet(context, initial: copied.isEmpty ? null : copied.join('\n'));
    if (text != null && mounted) await openLinks(context, widget.state, text);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0);
      },
      child: Scaffold(
        backgroundColor: Tone.page,
        // The bar floats over the page; each tab pads its list by the bar's
        // height (the body's bottom padding), so the last row clears it.
        extendBody: true,
        body: Stack(
          children: [
            IndexedStack(
          index: _tab,
          children: [
            for (final (i, page) in [
              HomeScreen(
                state: s,
                readClipboard: widget.readClipboard,
                initialCopied: widget.initialCopied,
                onOpenQueue: () => _go(1),
                onOpenLibrary: () => _go(2),
                onOpenSettings: () => _go(3),
              ),
              QueueScreen(state: s, onAdd: _add),
              LibraryScreen(state: s, onAdd: _add),
              SettingsScreen(state: s, inTab: true),
            ].indexed)
              // Hidden tabs stop their animations.
              TickerMode(enabled: i == _tab, child: page),
          ],
        ),
            // Rows fade to black under and around the bar instead of showing
            // through its margins.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: MediaQuery.paddingOf(context).bottom + navBarHeight + 34,
              child: const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      stops: [0, 0.55, 1],
                      colors: [Tone.page, Color(0xCC000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: ListenableBuilder(
          listenable: s,
          builder: (context, _) {
            // An update that turns up while Settings is open counts as seen.
            if (_tab == 3 && s.updateUnseen) WidgetsBinding.instance.addPostFrameCallback((_) => s.markUpdateSeen());
            return NavBar(
            index: _tab,
            onTap: _go,
            // The sweep runs only while work is moving; waiting items get
            // the quiet marker and the count.
            busy: s.active.any((r) => r.isMoving),
            count: s.active.where((r) => r.state != JobState.paused).length,
            settingsDot: _tab != 3 && s.updateUnseen,
          );
          },
        ),
      ),
    );
  }
}
