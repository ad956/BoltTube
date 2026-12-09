import 'dart:io';
import 'dart:math' as math;

import 'package:bolttube/core/brand.dart';
import 'package:bolttube/core/tokens.dart';
import 'package:flutter/material.dart';

import 'icon_art.dart';

/// Flutter copies of what Android draws for BoltTube's notifications, for the
/// board only: a test cannot render the system shade or the lock screen. The
/// text, buttons, colours and large icon are the values DownloadWorker.kt and
/// lib/data/playback.dart hand to Android; the frame around them follows
/// Android 14's dark shade (system font, card shapes) and is drawn by hand.
/// Everything here is a MOCK.
abstract final class Sys {
  static const card = Color(0xFF1D1E22);
  static const cardHigh = Color(0xFF27282D);
  static const text = Color(0xFFE6E4EA);
  static const text2 = Color(0xFFB4B1BB);
  static const track = Color(0xFF3A3940);
  static const shade = Color(0xFF0D0D10);
}

/// The ids DownloadWorker.kt passes to setColor.
const sysSaving = Tone.sky, sysDone = Tone.mint, sysFailed = Tone.coral, sysPaused = Tone.sun;

TextStyle _t(double size, Color c, {FontWeight w = FontWeight.w400}) => TextStyle(fontFamily: fontUi, fontSize: size, color: c, fontWeight: w, height: 1.25);

/// One download notification card, as Android 12+ lays out a standard
/// template: the small icon on a disc in the state colour, the app line, the
/// title, one status line, the bar, the still on the right and text buttons in
/// the state colour when expanded.
class DownloadCardMock extends StatelessWidget {
  const DownloadCardMock({
    super.key,
    required this.colour,
    required this.title,
    required this.text,
    this.percent,
    this.indeterminate = false,
    this.still,
    this.actions = const [],
    this.expanded = true,
    this.when = 'now',
    this.sub,
    this.top = true,
    this.bottom = true,
  });

  final Color colour;
  final String title;
  final String text;
  final int? percent;
  final bool indeterminate;
  final String? still;
  final List<String> actions;
  final bool expanded;
  final String when;

  /// setSubText: the speed at 1.3x text and up.
  final String? sub;

  /// Rounds the top or bottom corners, as the shade does for the first and last card of a group.
  final bool top, bottom;

  @override
  Widget build(BuildContext context) {
    final showBar = percent != null || indeterminate;
    return Container(
      decoration: BoxDecoration(
        color: Sys.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(top ? 24 : 6), bottom: Radius.circular(bottom ? 24 : 6)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
                child: const SmallMark(size: 18, colour: Color(0xFF101014)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Android puts the sub text between the app name and the time.
                    Text([appName, ?sub, when].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(12, Sys.text2)),
                    const SizedBox(height: 2),
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14.5, Sys.text, w: FontWeight.w500)),
                    const SizedBox(height: 1),
                    // BigTextStyle: two lines when expanded, one when collapsed.
                    Text(text, maxLines: expanded ? 2 : 1, overflow: TextOverflow.ellipsis, style: _t(13.5, Sys.text2)),
                  ],
                ),
              ),
              if (still != null) ...[
                const SizedBox(width: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(File(still!), width: 64, height: 36, fit: BoxFit.cover),
                ),
              ],
            ],
          ),
          if (showBar) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 48),
              child: _Bar(value: indeterminate ? null : percent! / 100, colour: colour),
            ),
          ],
          if (expanded && actions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 40),
              child: Row(
                children: [
                  for (final a in actions)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 16, 2),
                      child: Text(a, style: _t(14, colour, w: FontWeight.w500)),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Android's progress bar: 4 dp, round ends, the state colour on a dim track.
/// Indeterminate is shown mid-sweep.
class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.colour});

  final double? value;
  final Color colour;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth;
      final v = value;
      return SizedBox(
        height: 4,
        child: Stack(
          children: [
            Container(decoration: BoxDecoration(color: Sys.track, borderRadius: BorderRadius.circular(2))),
            Positioned(
              left: v == null ? w * 0.34 : 0,
              width: v == null ? w * 0.3 : w * v,
              top: 0,
              bottom: 0,
              child: Container(decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(2))),
            ),
          ],
        ),
      );
    },
  );
}

/// Android 13+'s media player card: the cover under a dark scrim, the app's
/// small icon, title and channel, a round play/pause, and back / forward with
/// Android's seek bar (a wave while playing). Android tints the card from the
/// cover; here the controls stay neutral.
class MediaCardMock extends StatelessWidget {
  const MediaCardMock({
    super.key,
    required this.title,
    required this.artist,
    required this.cover,
    required this.position,
    required this.length,
    this.playing = true,
    this.height = 184,
  });

  final String title;
  final String artist;
  final String? cover;
  final Duration position;
  final Duration length;
  final bool playing;
  final double height;

  String _clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (cover != null) Image.file(File(cover!), fit: BoxFit.cover) else const ColoredBox(color: Sys.cardHigh),
          const DecoratedBox(decoration: BoxDecoration(color: Color(0xB8000000))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: Hue.audio, shape: BoxShape.circle),
                      child: const SmallMark(size: 14, colour: Color(0xFF101014)),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(14)),
                      child: Row(
                        children: [
                          const Icon(Icons.phone_android_rounded, size: 14, color: Sys.text),
                          const SizedBox(width: 4),
                          Text('This phone', style: _t(12, Sys.text)),
                        ],
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(16, Colors.white, w: FontWeight.w500)),
                          const SizedBox(height: 2),
                          Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13.5, Sys.text2)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: Sys.text, borderRadius: BorderRadius.circular(16)),
                      child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 28, color: const Color(0xFF101014)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.fast_rewind_rounded, size: 22, color: Sys.text),
                    const SizedBox(width: 10),
                    Text(_clock(position), style: _t(11.5, Sys.text2)),
                    const SizedBox(width: 8),
                    Expanded(child: CustomPaint(size: const Size.fromHeight(16), painter: _Squiggle(position.inMilliseconds / length.inMilliseconds, playing))),
                    const SizedBox(width: 8),
                    Text(_clock(length), style: _t(11.5, Sys.text2)),
                    const SizedBox(width: 10),
                    const Icon(Icons.fast_forward_rounded, size: 22, color: Sys.text),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Android 13's seek bar: the played part waves while playing, flat when paused.
class _Squiggle extends CustomPainter {
  _Squiggle(this.value, this.playing);

  final double value;
  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2, x = size.width * value.clamp(0.0, 1.0);
    final played = Paint()
      ..color = Sys.text
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path()..moveTo(0, mid);
    for (var px = 0.0; px <= x; px += 1) {
      path.lineTo(px, mid + (playing ? math.sin(px / 20 * 2 * math.pi) * 2.5 : 0));
    }
    canvas.drawPath(path, played);
    canvas.drawLine(Offset(x + 4, mid), Offset(size.width, mid), Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, mid), width: 4, height: 14), const Radius.circular(2)), Paint()..color = Sys.text);
  }

  @override
  bool shouldRepaint(_Squiggle old) => false;
}

/// The status bar over the shade or the lock screen.
class StatusBarMock extends StatelessWidget {
  const StatusBarMock({super.key, this.icons = const [sysSaving], this.clock = '9:41'});

  /// Colours of BoltTube's small icons in the bar (one per notification).
  final List<Color> icons;
  final String clock;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 32,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Text(clock, style: _t(13.5, Sys.text, w: FontWeight.w500)),
          const SizedBox(width: 8),
          // The bar draws small icons in one system colour; Android ignores setColor here.
          for (final _ in icons) const Padding(padding: EdgeInsets.only(right: 4), child: SmallMark(size: 16, colour: Sys.text)),
          const Spacer(),
          const Icon(Icons.wifi_rounded, size: 16, color: Sys.text),
          const SizedBox(width: 4),
          const Icon(Icons.signal_cellular_alt_rounded, size: 16, color: Sys.text),
          const SizedBox(width: 4),
          const Icon(Icons.battery_5_bar_rounded, size: 16, color: Sys.text),
        ],
      ),
    ),
  );
}

/// The pulled-down shade: status bar, a row of quick tiles, then [cards].
class ShadeMock extends StatelessWidget {
  const ShadeMock({super.key, required this.cards, this.icons = const [sysSaving]});

  final List<Widget> cards;
  final List<Color> icons;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Sys.shade,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatusBarMock(icons: icons),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Row(
            children: [
              for (final (i, icon) in [Icons.wifi_rounded, Icons.bluetooth_rounded, Icons.flashlight_on_rounded, Icons.do_not_disturb_on_outlined].indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    height: 52,
                    decoration: BoxDecoration(color: i == 0 ? const Color(0xFFD9D6E0) : Sys.cardHigh, borderRadius: BorderRadius.circular(26)),
                    child: Icon(icon, size: 22, color: i == 0 ? const Color(0xFF1A1A1E) : Sys.text),
                  ),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(children: [for (final (i, c) in cards.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 3), child: c)]),
        ),
        const Spacer(),
        Center(
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            width: 36,
            height: 4,
            decoration: BoxDecoration(color: Sys.track, borderRadius: BorderRadius.circular(2)),
          ),
        ),
      ],
    ),
  );
}

/// The lock screen: the big clock, the media card and BoltTube's download card
/// collapsed, as the lock screen lists notifications.
class LockMock extends StatelessWidget {
  const LockMock({super.key, required this.media, this.download});

  final Widget media;
  final Widget? download;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(color: Color(0xFF070709)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StatusBarMock(icons: [sysSaving]),
        const SizedBox(height: 40),
        Center(child: Text('9:41', style: _t(84, Sys.text, w: FontWeight.w300).copyWith(height: 1, letterSpacing: -2))),
        const SizedBox(height: 6),
        Center(child: Text('Wednesday, 9 December', style: _t(15, Sys.text2))),
        const SizedBox(height: 36),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: media),
        if (download != null) ...[const SizedBox(height: 8), Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: download)],
        const Spacer(),
        Padding(
          padding: const EdgeInsets.fromLTRB(36, 0, 36, 28),
          child: Row(
            children: [
              _lockButton(Icons.flashlight_on_rounded),
              const Spacer(),
              const Icon(Icons.fingerprint_rounded, size: 40, color: Sys.text2),
              const Spacer(),
              _lockButton(Icons.photo_camera_rounded),
            ],
          ),
        ),
      ],
    ),
  );

  static Widget _lockButton(IconData i) => Container(
    width: 52,
    height: 52,
    decoration: const BoxDecoration(color: Sys.cardHigh, shape: BoxShape.circle),
    child: Icon(i, size: 22, color: Sys.text),
  );
}
