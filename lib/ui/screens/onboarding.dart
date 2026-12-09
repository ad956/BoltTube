import 'package:flutter/material.dart';

import '../../core/brand.dart';
import '../../core/theme.dart';
import '../../data/app_state.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../dot_art.dart';
import '../matrix.dart';

/// Three short pages, each showing the thing it explains: dots landing in the
/// tray, a download carrying on in a notification, and the share sheet.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.state, required this.onDone, this.initialPage = 0});

  final AppState state;
  final VoidCallback onDone;
  final int initialPage;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _Page {
  const _Page(this.tag, this.colour, this.title, this.body, this.action);

  final String tag;
  final Color colour;
  final String title;
  final String body;
  final String action;
}

const _pages = [
  _Page(
    'Welcome',
    Tone.text3,
    'Save any video or song from a link',
    'Copy a link in any app and come back. Videos go to your gallery, songs to your music app.',
    'Next',
  ),
  _Page(
    'It keeps going',
    Tone.text3,
    'Close the app, it’s fine',
    'Downloads carry on in the background. Allow notifications to see how far along they are.',
    'Allow notifications',
  ),
  _Page(
    'One more way in',
    Tone.text3,
    'Share straight to $appName',
    'In YouTube, Instagram or any app, tap Share and pick $appName. Choose a size and carry on.',
    'Start saving',
  ),
];

class _OnboardingScreenState extends State<OnboardingScreen> {
  late final _pager = PageController(initialPage: widget.initialPage);
  late int _page = widget.initialPage;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _finish() {
    widget.state.updateSettings((s) => s.onboarded = true);
    widget.onDone();
  }

  Future<void> _next() async {
    if (_page == 1) await widget.state.engine.requestNotifications().catchError((_) {});
    if (_page == _pages.length - 1) return _finish();
    await _pager.nextPage(duration: const Duration(milliseconds: 360), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Tone.page,
    body: SafeArea(
      child: Column(
        children: [
          SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 24),
                _Steps(count: _pages.length, index: _page),
                const Spacer(),
                // Kept in layout on the last page, so the header never shifts.
                Visibility(
                  visible: _page < _pages.length - 1,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: TextButton(
                    onPressed: _finish,
                    style: TextButton.styleFrom(foregroundColor: Tone.text2, minimumSize: const Size(48, 44)),
                    child: const Text('Skip'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pager,
              itemCount: _pages.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (context, i) {
                final p = _pages[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // The art sits low, close to its text, so no dead band opens between them.
                      Expanded(
                        child: Stack(
                          children: [
                            // A dot field in the page's colour fills the stage behind the art.
                            Positioned.fill(child: ExcludeSemantics(child: CustomPaint(painter: _StagePainter(p.colour)))),
                            // Close to the middle, so the top of the stage is not left to the dots.
                            Align(
                              alignment: const Alignment(0, 0.3),
                              child: [const DotArt(DotScene.inbox, width: 312, field: false), const _KeepsGoingArt(), const _ShareArt()][i],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Container(width: 6, height: 6, decoration: BoxDecoration(color: p.colour, shape: BoxShape.circle)),
                          const SizedBox(width: 8),
                          Text(p.tag.toUpperCase(), style: Txt.tag.copyWith(color: p.colour)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(p.title, style: Txt.title.copyWith(fontSize: 27, height: 1.15, letterSpacing: -0.6)),
                      const SizedBox(height: 10),
                      Text(p.body, style: Txt.body.copyWith(fontSize: 15, height: 1.45)),
                      const SizedBox(height: 8),
                    ],
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 16, 24, _page == 1 ? 4 : 20),
            child: PrimaryButton(label: _pages[_page].action, onTap: _next),
          ),
          // Refusing notifications still moves on, without skipping the last page.
          if (_page == 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextButton(
                onPressed: () => _pager.nextPage(duration: const Duration(milliseconds: 360), curve: Curves.easeOutCubic),
                style: TextButton.styleFrom(foregroundColor: Tone.text2, minimumSize: const Size(48, 44)),
                child: const Text('Not now'),
              ),
            ),
        ],
      ),
    ),
  );
}

/// The art's stage: a grid of dots, brightest around the art and fading to
/// nothing at the edges, with a few pixels lit in the page's colour.
class _StagePainter extends CustomPainter {
  _StagePainter(this.colour);

  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 14.0;
    final c = Offset(size.width / 2, size.height * 0.55);
    final reach = size.height * 0.75;
    final p = Paint();
    for (var y = step / 2; y < size.height; y += step) {
      for (var x = step / 2; x < size.width; x += step) {
        final d = (Offset(x, y) - c).distance / reach;
        if (d > 1) continue;
        final k = 1 - d;
        // A scattered hash, so lit pixels never line up into diagonal "rain".
        var h = (x ~/ step) * 374761393 + (y ~/ step) * 668265263;
        h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
        final lit = (h >> 8) % 41 < 1 && d > 0.3;
        p.color = lit ? colour.withValues(alpha: 0.55 * k + 0.2) : Tone.text3.withValues(alpha: 0.22 * k);
        final s = lit ? 4.0 : 2.2;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, y), width: s, height: s), const Radius.circular(1)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_StagePainter old) => old.colour != colour;
}

/// Steps as dots, the current one a short bar: the dot bar in miniature.
class _Steps extends StatelessWidget {
  const _Steps({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Step ${index + 1} of $count',
    excludeSemantics: true,
    child: Row(
      children: [
        for (var i = 0; i < count; i++) ...[
          AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            width: i == index ? 22 : 7,
            height: 7,
            decoration: BoxDecoration(
              color: i <= index ? Tone.text : Tone.track,
              borderRadius: BorderRadius.circular(3.5),
            ),
          ),
          if (i < count - 1) const SizedBox(width: 6),
        ],
      ],
    ),
  );
}

/// Page 1 is the dot tray Home's empty state also shows.
///
/// Page 2: a download carrying on as a notification, under a wave of saving dots.
class _KeepsGoingArt extends StatelessWidget {
  const _KeepsGoingArt();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const DotArt(DotScene.flow, width: 280, field: false),
        const SizedBox(height: 20),
        // A phone's notification shade: the status line, then BoltTube's notification.
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: Tone.surface1,
            borderRadius: BorderRadius.circular(Corner.card),
            border: Border.all(color: Tone.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const MatrixMark(size: 18, flat: true),
                  const SizedBox(width: 8),
                  Text('$appName · now', style: Txt.caption.copyWith(color: Tone.text2)),
                  const Spacer(),
                  const Text('0:42 left', style: Txt.dataSmall),
                ],
              ),
              const SizedBox(height: 10),
              Text('Saving Sintel', style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              const Text('62% · 251 MB of 405 MB', style: Txt.dataSmall),
              const SizedBox(height: 10),
              const MatrixProgress(value: 0.62, running: true, rows: 1, height: 5, colors: Blend.saving),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('Pause', style: Txt.label.copyWith(color: Tone.text)),
                  const SizedBox(width: 24),
                  Text('Cancel', style: Txt.label.copyWith(color: Tone.text)),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Page 3: a share sheet's row of apps with BoltTube picked, under a dot check.
class _ShareArt extends StatelessWidget {
  const _ShareArt();

  @override
  Widget build(BuildContext context) {
    Widget app(String label, Widget icon, {bool picked = false}) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: picked ? Tone.page : Tone.surface3,
            borderRadius: BorderRadius.circular(16),
            // The picked tile has a white ring: mint means "done" elsewhere.
            border: Border.all(color: picked ? Tone.text : Tone.hairline, width: picked ? 2 : 1),
          ),
          child: Center(child: icon),
        ),
        const SizedBox(height: 6),
        Text(label, style: Txt.caption.copyWith(color: picked ? Tone.text : Tone.text3)),
      ],
    );
    // The other apps stay neutral grey with white glyphs; only BoltTube carries colour.
    Widget glyph(IconData i) => Icon(i, size: 24, color: Tone.text);
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const DotArt(DotScene.done, width: 280, field: false),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: BoxDecoration(
              color: Tone.surface1,
              borderRadius: BorderRadius.circular(Corner.card),
              border: Border.all(color: Tone.hairline),
            ),
            child: Column(
              children: [
                Container(width: 32, height: 4, decoration: BoxDecoration(color: Tone.control, borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.ios_share_rounded, size: 16, color: Tone.text2),
                    const SizedBox(width: 8),
                    Text('Share with', style: Txt.label.copyWith(color: Tone.text)),
                  ],
                ),
                const SizedBox(height: 14),
                // Scales down rather than overflow when text is large.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    app('Messages', glyph(Icons.chat_bubble_outline_rounded)),
                    const SizedBox(width: 14),
                    app(appName, const MatrixMark(size: 30), picked: true),
                    const SizedBox(width: 14),
                    app('Notes', glyph(Icons.sticky_note_2_outlined)),
                    const SizedBox(width: 14),
                    app('More', const GlyphIcon(Glyph.plus, size: 20, color: Tone.text)),
                  ],
                ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
