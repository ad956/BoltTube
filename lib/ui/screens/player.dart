import 'dart:async';
import 'dart:io' show File;
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../bridge/engine.dart';
import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/playback.dart';
import '../fx.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../dot_art.dart';
import '../matrix.dart';
import '../widgets.dart';
import 'convert_sheet.dart';

Future<void> openPlayer(BuildContext context, AppState state, DownloadRecord record) async {
  // A photo (or a post's clip) opens in the phone's own viewer.
  if (record.kind == MediaKind.image && record.mediaUri != null && !record.missing) {
    try {
      return await state.engine.openFile(record.mediaUri!);
    } catch (_) {
      // No app takes it: fall through to the screen, which says what went wrong.
    }
  }
  if (!context.mounted) return;
  return _push(context, state, record);
}

Future<void> _push(BuildContext context, AppState state, DownloadRecord record) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => PlayerScreen(state: state, record: record),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ),
);

/// Video: the picture edge to edge with controls that fade away. Audio: a
/// listening screen with the cover, the title and a dot-matrix level meter.
/// Either way the media colour (sky video, lilac audio) marks the scrubber.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.state, required this.record, this.controller});

  final AppState state;
  final DownloadRecord record;

  /// For previews and tests.
  final VideoPlayerController? controller;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  MediaPort? _c;

  /// The picture's controller; null for audio on the media session.
  VideoPlayerController? _video;
  bool _failed = false;
  bool _controls = true;
  double _speed = 1;
  Timer? _hide;

  DownloadRecord get r => widget.record;
  bool get _audio => r.kind == MediaKind.audio;
  Color get _hue => _audio ? Hue.audio : Hue.video;

  @override
  void initState() {
    super.initState();
    _video = widget.controller;
    final playable = r.mediaUri != null && !r.missing;
    final session = Playback.instance;
    if (_video == null && playable && _audio && session != null) {
      // Audio goes through the media session, so it keeps playing in the background.
      widget.state.engine.requestNotifications().catchError((_) {});
      _c = AudioPort(session, r);
    } else if (_video == null && playable) {
      _video = VideoPlayerController.contentUri(Uri.parse(r.mediaUri!));
      _c = VideoPort(_video!);
      _video!
          .initialize()
          .then((_) {
            if (!mounted) return;
            setState(() {});
            _video!.play();
            _scheduleHide();
          })
          .catchError((Object _) {
            if (mounted) setState(() => _failed = true);
          });
    } else if (_video != null) {
      _c = VideoPort(_video!);
      _scheduleHide();
    } else {
      _failed = true;
    }
    _c?.addListener(_tick);
    // The thumbnail tint lands a moment after the screen opens.
    widget.state.addListener(_tick);
    // The meter's loudness: kept since the download, or made now (a few seconds) for older songs.
    if (_audio && playable) {
      unawaited(
        widget.state.engine.loudness(r.id, r.mediaUri!).then((env) {
          if (mounted && env != null && env.isNotEmpty) setState(() => _envelope = env);
        }),
      );
    }
  }

  Uint8List? _envelope;

  /// The player's own position (not the last published one), for the meter's frame clock.
  Duration _livePosition() {
    final c = _c;
    if (c is AudioPort) return c.livePosition;
    return c?.value.position ?? Duration.zero;
  }

  Object? _shape;

  /// Rebuilds the screen only when what it shows changes (opened, playing,
  /// failed, looping, the picture's shape); the position alone moves the
  /// controls, which listen for themselves.
  void _tick() {
    final v = _c?.value;
    final shape = (v?.isInitialized, v?.isPlaying, v?.hasError, v?.isLooping, v?.aspectRatio, widget.state.tints.of(r));
    if (!mounted || shape == _shape) return;
    _shape = shape;
    setState(() {});
  }

  void _scheduleHide() {
    _hide?.cancel();
    if (_audio) return;
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && (_c?.value.isPlaying ?? false)) setState(() => _controls = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    _c?.removeListener(_tick);
    widget.state.removeListener(_tick);
    if (widget.controller == null) _c?.dispose();
    // Leaving from full screen (or any way out): bars back, the phone free to turn.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  void _toggle() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    c.value.isPlaying ? c.pause() : c.play();
    _scheduleHide();
  }

  void _cycleSpeed() {
    const speeds = [1.0, 1.25, 1.5, 2.0, 0.75];
    _speed = speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
    _c?.setPlaybackSpeed(_speed);
    setState(() {});
  }

  void _seek(Duration d) {
    _c?.seekTo(d);
    _scheduleHide();
  }

  void _skip(int seconds) {
    final v = _c?.value;
    if (v == null || !v.isInitialized) return;
    final to = v.position + Duration(seconds: seconds);
    _seek(to < Duration.zero ? Duration.zero : (to > v.duration ? v.duration : to));
  }

  bool _full = false;

  /// How full screen turns the phone; auto follows the video's own shape.
  Turn _turn = Turn.auto;

  double get _ratio {
    final v = _c?.value;
    if (v != null && v.isInitialized && v.aspectRatio > 0) return v.aspectRatio;
    final w = r.width, h = r.height;
    return w != null && h != null && w > 0 && h > 0 ? w / h : 16 / 9;
  }

  List<DeviceOrientation> get _orientations => switch (_turn.resolve(_ratio)) {
    Turn.portrait => const [DeviceOrientation.portraitUp],
    _ => const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
  };

  /// Video: the picture alone, system bars hidden, turned as [_turn] says; and back.
  Future<void> _toggleFull() => _setFull(!_full);

  Future<void> _setFull(bool full) async {
    setState(() {
      _full = full;
      _controls = true;
    });
    await SystemChrome.setEnabledSystemUIMode(full ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(full ? _orientations : const []);
    _scheduleHide();
  }

  /// Auto, then portrait, then landscape.
  Future<void> _cycleTurn() async {
    setState(() => _turn = Turn.values[(_turn.index + 1) % Turn.values.length]);
    if (_full) await SystemChrome.setPreferredOrientations(_orientations);
    _scheduleHide();
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  /// Audio: play the song again when it ends.
  void _toggleRepeat() {
    final c = _c;
    if (c == null) return;
    c.setLooping(!c.value.isLooping);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    final shown = _controls || _audio || _failed || !ready;
    final gone = r.missing || r.mediaUri == null;
    // Nothing can play: name the file instead of "Now playing", as for a missing one.
    final broken = _failed || (c?.value.hasError ?? false);
    final top = _TopBar(
      record: r,
      // Upright, the screen names the file in its body, so the bar stays bare;
      // in full screen the title rides over the picture.
      bare: (_audio || !_full) && !broken,
      onShare: gone ? null : () => widget.state.engine.shareFiles([r.mediaUri!]),
    );
    final controls = _Controls(
      controller: c,
      speed: _speed,
      colour: _hue,
      audio: _audio,
      full: _full,
      onToggle: _toggle,
      onSpeed: _cycleSpeed,
      onSeek: _seek,
      onSkip: _skip,
      onEnd: _audio ? _toggleRepeat : _toggleFull,
      ready: ready,
      // Until the file opens, the length comes from the saved record.
      known: Duration(seconds: r.durationSec ?? 0),
    );

    if (broken) {
      return Scaffold(
        backgroundColor: Tone.page,
        body: Column(
          children: [
            top,
            Expanded(
              child: _Failed(record: r, state: widget.state),
            ),
          ],
        ),
      );
    }
    final tint = widget.state.tints.of(r);
    if (_audio) {
      return Scaffold(
        backgroundColor: Tone.page,
        body: _TintWash(
          tint: tint,
          child: Column(
            children: [
              top,
              Expanded(
                child: _Listening(
                  record: r,
                  playing: c?.value.isPlaying ?? false,
                  ready: ready,
                  tint: tint,
                  envelope: _envelope,
                  position: _livePosition,
                ),
              ),
              if (ready) controls else const _Opening(audio: true),
            ],
          ),
        ),
      );
    }
    final ratio = _ratio;
    // The thumbnail holds the frame until the first picture arrives.
    // MediaThumb needs a finite size: it scales its glyph and dot scan to it.
    Widget frame(double w, double h) => Stack(
      fit: StackFit.expand,
      children: [
        MediaThumb(seed: r.title, kind: r.kind, path: r.thumbPath, url: r.thumbUrl, width: w, height: h, radius: 0, dim: !ready),
        if (ready && _video != null) VideoPlayer(_video!),
        if (!ready) const Center(child: _Opening(audio: false)),
      ],
    );
    final turn = _TurnButton(turn: _turn, resolved: _turn.resolve(ratio), onTap: _cycleTurn);
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;

    // Upright: the picture under the header at its own shape, never cropped. A
    // tall (portrait) video is held to 30 % of the screen's height (as tall as
    // a wide one) and pillarboxed in black, so the controls stay in view; full
    // screen shows it big. Tapping it shows play
    // and full screen over it for a moment.
    if (!_full && !landscape) {
      final w = size.width;
      final h = min(w / ratio, size.height * 0.3);
      final pw = min(w, h * ratio);
      final uprightPicture = SizedBox(
        width: w,
        height: h,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: ready ? _toggleControls : null,
          child: ColoredBox(
            color: Colors.black,
            child: Center(
              child: SizedBox(
                width: pw,
                height: h,
                child: Stack(
                  children: [
                    Positioned.fill(child: frame(pw, h)),
                    if (ready)
                      Positioned.fill(
                        child: _Fade(
                          shown: _controls,
                          child: _PictureOverlay(playing: c.value.isPlaying, onToggle: _toggle, onFull: _toggleFull),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      List<Widget> gap(double min, int share) => [SizedBox(height: min), Expanded(flex: share, child: const SizedBox.shrink())];

      return Scaffold(
        backgroundColor: Tone.page,
        body: _TintWash(
          tint: tint,
          // The seek bar sits 24 dp under the buttons. Spare height goes into
          // every gap by share (most above the picture and under the
          // controls), so no single band opens; a short screen scrolls.
          child: Column(
            children: [
              top,
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...gap(8, 2),
                          uprightPicture,
                          ..._details(context, r, widget.state, gap),
                          const SizedBox(height: 16),
                          // Shown while opening too, so the screen keeps its shape when the picture arrives.
                          if (c != null) IgnorePointer(ignoring: !ready, child: controls),
                          ...gap(0, 2),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    // Full screen, or the phone turned sideways: the picture letterboxed on
    // black at its real shape. Tap shows or hides the controls; they hide by
    // themselves after 3 s of playing.
    final picture = AspectRatio(
      aspectRatio: ratio,
      child: LayoutBuilder(builder: (context, box) => frame(box.maxWidth, box.maxHeight)),
    );
    final bar = _TopBar(
      record: r,
      onShare: gone ? null : () => widget.state.engine.shareFiles([r.mediaUri!]),
      extra: _full ? turn : null,
      overPicture: true,
    );
    // Upright full screen with black bands of 72 dp or more (a Short): the
    // bar and the controls get bands of their own and the picture fits
    // between them, so nothing sits on the picture. Otherwise they ride over
    // it on scrims.
    final pad = MediaQuery.paddingOf(context);
    final banded = !landscape && size.height - size.width / ratio >= 72;
    final barH = _TopBar.height + pad.top, controlsH = _Controls.bandHeight + pad.bottom;
    final inBand = _Controls(
      controller: c,
      speed: _speed,
      colour: _hue,
      audio: false,
      full: true,
      banded: true,
      onToggle: _toggle,
      onSpeed: _cycleSpeed,
      onSeek: _seek,
      onSkip: _skip,
      onEnd: _toggleFull,
      ready: ready,
      known: Duration(seconds: r.durationSec ?? 0),
    );
    return PopScope(
      // Back leaves full screen first, then the player.
      canPop: !_full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _full) unawaited(_setFull(false));
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: banded ? EdgeInsets.only(top: barH, bottom: controlsH) : EdgeInsets.zero,
                child: Center(child: picture),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: _Fade(shown: shown, child: bar),
              ),
              if (ready)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _Fade(
                    shown: shown,
                    slide: true,
                    child: banded ? inBand : controls,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The thumbnail's colour as a faint glow from the top of the screen, like a
/// room lit by the picture. The page under it stays black; nothing reads on it.
class _TintWash extends StatelessWidget {
  const _TintWash({required this.tint, required this.child});

  final Color? tint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = tint;
    if (t == null) return child;
    return Stack(
      children: [
        // The whole screen, so the glow fades to nothing instead of ending at an edge.
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -1.15),
                  radius: 1.7,
                  colors: [t.withValues(alpha: 0.26), t.withValues(alpha: 0.12), t.withValues(alpha: 0)],
                  stops: const [0, 0.55, 1],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Under an upright video: what the file is, in the boarding-pass language of
/// Home: a tag line, the title, then mono fields across a dotted tear line.
/// The rows are returned flat so the screen's spare height can go into the
/// gaps between them ([gap] takes a minimum and a share).
List<Widget> _details(BuildContext context, DownloadRecord r, AppState state, List<Widget> Function(double min, int share) gap) {
  Widget field(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Txt.tag.copyWith(color: Tone.text2)),
      const SizedBox(height: 6),
      Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.dataLarge.copyWith(fontSize: 17)),
    ],
  );
  Widget row(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: child);
  return [
    const SizedBox(height: 20),
    row(
      Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(color: Hue.video, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text([siteLabel(r.site).toUpperCase(), r.qualityLabel.toUpperCase()].join(' · '), style: Txt.tag.copyWith(color: Tone.text2)),
          const SizedBox(width: 8),
          Text('VIDEO', style: Txt.tag.copyWith(color: Hue.video)),
        ],
      ),
    ),
    const SizedBox(height: 8),
    row(Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Txt.title)),
    if (r.uploader != null) ...[const SizedBox(height: 4), row(Text(r.uploader!, style: Txt.label))],
    ...gap(16, 1),
    row(const DotRule()),
    ...gap(16, 1),
    row(
      Row(
        children: [
          Expanded(child: field('LENGTH', formatDuration(r.durationSec).isEmpty ? '—' : formatDuration(r.durationSec))),
          Expanded(child: field('SIZE', formatBytes(r.sizeBytes))),
          Expanded(child: field('SAVED', formatRelativeDay(r.finishedAt ?? r.createdAt))),
        ],
      ),
    ),
    if (r.folder != null || r.fileName != null) ...[
      ...gap(16, 1),
      row(Text('IN', style: Txt.tag.copyWith(color: Tone.text2))),
      const SizedBox(height: 6),
      row(
        Text(
          [r.folder, r.fileName].whereType<String>().join('/'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Txt.dataSmall.copyWith(color: Tone.text2),
        ),
      ),
    ],
    if (r.mediaUri != null && !r.missing) ...[
      ...gap(20, 1),
      row(
        Row(
          children: [
            Expanded(
              child: SecondaryButton(
                label: 'Convert',
                height: 44,
                leading: const GlyphIcon(Glyph.convert, size: 16, color: Tone.text2),
                onTap: () => showConvertSheet(context, state, r),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SecondaryButton(
                label: 'Open with',
                height: 44,
                leading: const Icon(Icons.open_in_new_rounded, size: 16, color: Tone.text2),
                onTap: () => state.engine.openFile(r.mediaUri!),
              ),
            ),
          ],
        ),
      ),
    ],
  ];
}

class _Fade extends StatelessWidget {
  const _Fade({required this.shown, required this.child, this.slide = false});

  final bool shown;
  final bool slide;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !shown,
    child: AnimatedSlide(
      offset: shown || !slide ? Offset.zero : const Offset(0, 0.3),
      duration: const Duration(milliseconds: 180),
      child: AnimatedOpacity(opacity: shown ? 1 : 0, duration: const Duration(milliseconds: 180), child: child),
    ),
  );
}

/// Back, the title with its quality and size in mono, and share.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.record, required this.onShare, this.bare = false, this.extra, this.overPicture = false});

  /// The bar's height under the status bar, without the scrim's tail.
  static const height = 72.0;

  final DownloadRecord record;

  /// Full screen: the bar may sit on the picture, so it carries a 60 % scrim
  /// about 88 dp deep and its mono line is 80 % white.
  final bool overPicture;

  /// A control before share, such as full screen's turn button.
  final Widget? extra;

  /// Null hides share, e.g. for a file that no longer exists.
  final VoidCallback? onShare;

  /// Back and share only, with no title.
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final audio = r.kind == MediaKind.audio;
    final quality = audio ? r.fileFormat : r.qualityLabel;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: overPicture ? const [Color(0x99000000), Color(0x99000000), Color(0x00000000)] : const [Color(0xCC000000), Color(0xCC000000), Color(0x00000000)],
          stops: const [0, 0.55, 1],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(4, 6, 4, overPicture ? 34 : 18),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded, size: 22, color: Tone.text),
              ),
              const SizedBox(width: 4),
              if (bare)
                Expanded(
                  child: Text(
                    'NOW PLAYING',
                    textAlign: TextAlign.center,
                    style: Txt.tag.copyWith(color: Tone.text2),
                  ),
                )
              else
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          children: [
                            if (quality.isNotEmpty)
                              TextSpan(
                                text: '$quality  ',
                                style: TextStyle(color: audio ? Hue.audio : Hue.video),
                              ),
                            TextSpan(text: [formatBytes(r.sizeBytes), siteLabel(r.site)].join(' · ')),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Txt.dataSmall.copyWith(color: overPicture ? _onPicture : Tone.text2),
                      ),
                    ],
                  ),
                ),
              ?extra,
              if (onShare != null)
                IconButton(
                  tooltip: 'Share',
                  onPressed: onShare,
                  icon: const Icon(Icons.ios_share_rounded, size: 20, color: Tone.text),
                )
              else
                const SizedBox(width: 48),
            ],
          ),
        ),
      ),
    );
  }
}

/// How full screen turns the phone.
enum Turn {
  /// Follows the video: a tall one (Shorts, Reels) stays upright, a wide one turns.
  auto,
  portrait,
  landscape;

  Turn resolve(double ratio) => this == auto ? (ratio < 1 ? portrait : landscape) : this;

  String get label => switch (this) {
    auto => 'AUTO',
    portrait => 'PORTRAIT',
    landscape => 'LANDSCAPE',
  };
}

/// Full screen's turn control: a phone outline the way it will sit, and the
/// mode in mono. Tapping steps auto, portrait, landscape.
class _TurnButton extends StatelessWidget {
  const _TurnButton({required this.turn, required this.resolved, required this.onTap});

  final Turn turn;
  final Turn resolved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Rotation: ${turn.name}',
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        // A solid fill, so a title burnt into the picture never shows through.
        decoration: BoxDecoration(color: Tone.surface1, borderRadius: BorderRadius.circular(10), border: Border.all(color: Tone.control)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              turn == Turn.auto ? Icons.screen_rotation_rounded : (resolved == Turn.portrait ? Icons.stay_current_portrait_rounded : Icons.stay_current_landscape_rounded),
              size: 18,
              color: Tone.text,
            ),
            const SizedBox(width: 6),
            Text(turn.label, style: Txt.tag.copyWith(color: Tone.text)),
          ],
        ),
      ),
    ),
  );
}

/// Over the upright picture after a tap: a round play or pause in the middle
/// and full screen in the corner, on a light shade so the picture still reads.
class _PictureOverlay extends StatelessWidget {
  const _PictureOverlay({required this.playing, required this.onToggle, required this.onFull});

  final bool playing;
  final VoidCallback onToggle;
  final VoidCallback onFull;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0x55000000),
    child: Stack(
      children: [
        Center(
          child: Semantics(
            button: true,
            label: playing ? 'Pause' : 'Play',
            excludeSemantics: true,
            child: Material(
              color: const Color(0xB3000000),
              shape: const CircleBorder(side: BorderSide(color: Color(0x33F3F2F6))),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onToggle,
                child: SizedBox.square(
                  dimension: 56,
                  child: Center(child: GlyphIcon(playing ? Glyph.pause : Glyph.play, size: 22, color: Tone.text, stroke: 2.6)),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 4,
          bottom: 4,
          child: IconButton(
            tooltip: 'Full screen',
            onPressed: onFull,
            icon: const Icon(Icons.fullscreen_rounded, size: 26, color: Tone.text),
          ),
        ),
      ],
    ),
  );
}

/// The scrubber in the media colour, times in mono, speed and a big round play.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.controller,
    required this.speed,
    required this.colour,
    required this.audio,
    required this.full,
    required this.onToggle,
    required this.onSpeed,
    required this.onSeek,
    required this.onSkip,
    required this.onEnd,
    this.ready = true,
    this.known = Duration.zero,
    this.banded = false,
  });

  /// Full screen in a black band of their own under the picture: no scrim.
  final bool banded;

  /// The controls' height in their own band (padding, seek, times, buttons).
  static const bandHeight = 152.0;

  /// Over the picture: full screen, not in a band.
  bool get _over => full && !banded;

  /// False while the file opens: play shows off-white at 40 %.
  final bool ready;

  /// The length to show before the player reports one.
  final Duration known;

  final MediaPort? controller;
  final double speed;
  final Color colour;
  final bool audio;
  final bool full;
  final VoidCallback onToggle;
  final VoidCallback onSpeed;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<int> onSkip;

  /// Fullscreen for video, repeat for audio.
  final VoidCallback onEnd;

  // The position moves several times a second: only the controls rebuild for it.
  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c == null) return _body(context, null);
    return ValueListenableBuilder<VideoPlayerValue>(valueListenable: c, builder: (context, v, _) => _body(context, v));
  }

  Widget _body(BuildContext context, VideoPlayerValue? v) {
    final looping = v?.isLooping ?? false;
    final reported = v?.duration ?? Duration.zero;
    final total = reported > Duration.zero ? reported : known;
    final pos = v?.position ?? Duration.zero;
    final playing = v?.isPlaying ?? false;
    final max = total.inMilliseconds.toDouble();
    final speedText = '${speed == speed.roundToDouble() ? speed.toInt() : speed}×';
    final over = _over;
    return DecoratedBox(
      // Over the picture: a scrim that reaches 70 % black by the seek row and
      // holds under it, so times and unlit dots read on a bright frame.
      decoration: BoxDecoration(
        gradient: over
            ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB3000000), Color(0xCC000000)], stops: [0, 0.22, 1])
            : const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xE6000000)]),
      ),
      child: Padding(
        // Over the picture (full screen) the controls need room for their fade;
        // upright and in a band they sit close, so no gap opens above the seek bar.
        padding: EdgeInsets.fromLTRB(12, over ? 36 : 8, 12, 18 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: _DotSeek(
                off: over ? _unplayedOnPicture : _unplayed,
                value: max <= 0 ? 0 : pos.inMilliseconds / max,
                onSeek: max <= 0 ? null : (f) => onSeek(Duration(milliseconds: (f * max).round())),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Text(formatDuration(pos.inSeconds).isEmpty ? '0:00' : formatDuration(pos.inSeconds), style: Txt.dataSmall.copyWith(color: Tone.text)),
                  const Spacer(),
                  Text('-${formatDuration((total - pos).inSeconds)}', style: Txt.dataSmall.copyWith(color: full ? _onPicture : Tone.text2)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // Five even slots: speed, back 10 s, play, forward 10 s, then
            // fullscreen (video) or repeat (audio).
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Semantics(
                  button: true,
                  label: 'Speed $speedText',
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: onSpeed,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 52,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Tone.control),
                      ),
                      child: Text(
                        speedText,
                        style: Txt.data.copyWith(color: Tone.text, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ),
                _Skip(back: true, onTap: () => onSkip(-10)),
                Semantics(
                  button: true,
                  label: playing ? 'Pause' : 'Play',
                  excludeSemantics: true,
                  // Not ready yet: an outline ring and glyph at 40 %, never a grey disc.
                  child: Material(
                    color: ready ? Tone.primary : Colors.transparent,
                    shape: ready ? const CircleBorder() : CircleBorder(side: BorderSide(color: Tone.text.withValues(alpha: 0.4), width: 1.5)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onToggle,
                      child: SizedBox.square(
                        dimension: 64,
                        child: Center(child: GlyphIcon(playing ? Glyph.pause : Glyph.play, size: 24, color: ready ? Tone.onPrimary : Tone.text.withValues(alpha: 0.4), stroke: 2.6)),
                      ),
                    ),
                  ),
                ),
                _Skip(back: false, onTap: () => onSkip(10)),
                IconButton(
                  tooltip: audio ? (looping ? 'Repeat is on' : 'Repeat') : (full ? 'Exit full screen' : 'Full screen'),
                  isSelected: audio && looping,
                  onPressed: onEnd,
                  icon: Icon(audio ? Icons.repeat_rounded : (full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded), size: 24, color: audio && looping ? colour : Tone.text),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Played dots in off-white, the rest in dark grey: a saved file is not
/// saving, so playback never takes the saving colours.
const _played = Color(0xFFEDEDED), _unplayed = Color(0xFF2A2A2A);

/// On a picture: unlit dots as 35 % white so they never sink into the frame,
/// and secondary text as 80 % white.
const _unplayedOnPicture = Color(0x59FFFFFF), _onPicture = Color(0xCCFFFFFF);

/// The seek bar as Home's dot bar, neutral, with a round white thumb. Tap or
/// drag anywhere along it to seek.
class _DotSeek extends StatelessWidget {
  const _DotSeek({required this.value, required this.onSeek, this.off = _unplayed});

  final double value;
  final Color off;
  final ValueChanged<double>? onSeek;

  // A fixed 28 dp height, so the upright layout can measure it.
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 28,
    child: LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        // Snap to whole cells (MatrixProgress's own grid), so no half-lit dot
        // sits in front of the head.
        final cols = (w / 4.5).floor().clamp(8, 10000);
        final cell = w / cols;
        final lit = (value.clamp(0.0, 1.0) * cols).round();
        final v = lit / cols;
        void at(double dx) => onSeek?.call((dx / w).clamp(0.0, 1.0));
        return Semantics(
          slider: true,
          label: 'Position',
          value: '${(v * 100).round()}%',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: onSeek == null ? null : (d) => at(d.localPosition.dx),
            onHorizontalDragUpdate: onSeek == null ? null : (d) => at(d.localPosition.dx),
            child: SizedBox(
              height: 28,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  MatrixProgress(value: v, rows: 2, height: 9, colors: const [_played, _played], off: off),
                  // The head: one large off-white cell centred on the last lit column.
                  Positioned(
                    left: (cell * (max(lit, 1) - 0.5) - 6.5).clamp(0.0, w - 13),
                    child: Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: Tone.text,
                        borderRadius: BorderRadius.circular(3.5),
                        border: Border.all(color: Tone.page, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Back or forward 10 seconds: a round arrow with "10" in mono inside.
class _Skip extends StatelessWidget {
  const _Skip({required this.back, required this.onTap});

  final bool back;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: back ? 'Back 10 seconds' : 'Forward 10 seconds',
    excludeSemantics: true,
    child: InkResponse(
      onTap: onTap,
      radius: 26,
      child: SizedBox.square(
        dimension: 48,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Transform(
              alignment: Alignment.center,
              transform: back ? Matrix4.identity() : (Matrix4.identity()..scaleByDouble(-1, 1, 1, 1)),
              child: const Icon(Icons.replay_rounded, size: 34, color: Tone.text),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('10', style: Txt.dataSmall.copyWith(fontSize: 9, color: Tone.text)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The audio screen's centre: the cover on a card with the audio edge and wash,
/// the tag line, the title and a dot-matrix level meter that moves while playing.
class _Listening extends StatelessWidget {
  const _Listening({required this.record, required this.playing, required this.ready, this.tint, this.envelope, this.position});

  final DownloadRecord record;
  final Color? tint;
  final bool playing;
  final Uint8List? envelope;
  final Duration Function()? position;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final ext = r.fileFormat;
    return LayoutBuilder(
      builder: (context, c) {
        // A square cover as large as the screen allows; a wide one at the
        // content width, with the height it frees going to the meter.
        final side = min(c.maxWidth - 48, c.maxHeight - 260).clamp(140.0, 364.0);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            children: [
              const SizedBox(height: 8),
              const Spacer(),
              _CoverArt(record: r, width: c.maxWidth - 48, side: side),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(color: Hue.audio, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text([siteLabel(r.site).toUpperCase(), if (ext.isNotEmpty) ext].join(' · '), style: Txt.tag.copyWith(color: Tone.text2)),
                  const SizedBox(width: 8),
                  Text('AUDIO', style: Txt.tag.copyWith(color: Hue.audio)),
                ],
              ),
              const SizedBox(height: 8),
              Text(r.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: Txt.title),
              if (r.uploader != null) ...[const SizedBox(height: 4), Text(r.uploader!, style: Txt.label)],
              // The meter takes most of what is left (up to 224 dp); the rest
              // is three even gaps: above the cover, above and below the meter.
              const SizedBox(height: 20),
              const Spacer(),
              Expanded(
                flex: 6,
                child: LayoutBuilder(
                  builder: (context, box) => Center(child: _meter(box.maxWidth, min(box.maxHeight, 224))),
                ),
              ),
              const Spacer(),
            ],
          ),
        );
      },
    );
  }

  // The thumbnail's tint only as a faint glow behind the neutral meter.
  Widget _meter(double width, double height) => Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      // A round fade stretched wide, reaching zero inside its own box, so it has no edge.
      if (tint != null)
        Positioned(
          left: -60,
          right: -60,
          top: -54,
          bottom: -54,
          child: IgnorePointer(
            child: Center(
              child: Transform.scale(
                scaleX: 2.2,
                child: Container(
                  width: 180,
                  height: 180,
                  decoration: BoxDecoration(gradient: RadialGradient(colors: [tint!.withValues(alpha: 0.3), tint!.withValues(alpha: 0)])),
                ),
              ),
            ),
          ),
        ),
      _DotMeter(playing: playing && ready, envelope: envelope, position: position, size: Size(width, height)),
    ],
  );
}

/// A song's cover in its own shape: a square cover as a square of [side], a
/// wide still (a video's frame) at [width] in its own ratio, never letterboxed.
/// Until the picture's size is known it is taken as 16:9, the common case.
class _CoverArt extends StatefulWidget {
  const _CoverArt({required this.record, required this.width, required this.side});

  final DownloadRecord record;
  final double width;
  final double side;

  @override
  State<_CoverArt> createState() => _CoverArtState();
}

class _CoverArtState extends State<_CoverArt> {
  double _ratio = 16 / 9;
  ImageStream? _stream;
  late final _listener = ImageStreamListener((info, _) {
    final ratio = info.image.width / info.image.height;
    if (mounted && ratio != _ratio) setState(() => _ratio = ratio);
  }, onError: (_, _) {});

  ImageProvider? get _provider {
    final r = widget.record;
    final local = r.thumbPath ?? (r.thumbUrl != null && r.thumbUrl!.startsWith('file://') ? Uri.parse(r.thumbUrl!).toFilePath() : null);
    if (local != null) return FileImage(File(local));
    if (r.thumbUrl != null) return NetworkImage(r.thumbUrl!);
    return null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stream = _provider?.resolve(createLocalImageConfiguration(context));
    if (stream?.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream?..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    // Within 10 % of square counts as a square cover.
    final square = _stream == null || (_ratio - 1).abs() < 0.1;
    final w = square ? widget.side : widget.width;
    final h = square ? widget.side : widget.width / _ratio;
    return MediaThumb(seed: r.title, kind: MediaKind.audio, path: r.thumbPath, url: r.thumbUrl, width: w, height: h, radius: 16);
  }
}

/// 28 columns of dots driven by the song itself: each column is a moment
/// around the playhead (left is just played, right is coming), lit as loud as
/// the song is there, read from the loudness envelope computed once per file.
/// Columns rise fast and fall slowly, with a held peak dot, and the top dot of
/// each lights in part, so the bars glide instead of stepping. A frame clock
/// reads the live position every frame; paused, the bars stand still.
class _DotMeter extends StatefulWidget {
  const _DotMeter({required this.playing, this.envelope, this.position, this.size = const Size(300, 72)});

  final bool playing;

  /// One byte per 1/[loudnessRate] s; null until it is read (or if it can't be).
  final Uint8List? envelope;

  /// The live playback position, read once a frame.
  final Duration Function()? position;
  final Size size;

  @override
  State<_DotMeter> createState() => _DotMeterState();
}

class _DotMeterState extends State<_DotMeter> with SingleTickerProviderStateMixin {
  static const cols = 28;

  /// Each column is this many seconds of the song; the playhead sits at [_head].
  static const _slice = 1 / 12;
  static const _head = 18;

  late final Ticker _ticker = createTicker(_onTick);
  final levels = Float64List(cols);
  final peaks = Float64List(cols);
  final _hold = Float64List(cols);

  /// Bumped each frame; the painter repaints on it without a rebuild.
  final repaint = ValueNotifier<int>(0);
  Duration _last = Duration.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_DotMeter old) {
    super.didUpdateWidget(old);
    if (old.envelope != widget.envelope) _snap();
    _sync();
  }

  bool get _run => widget.playing && widget.envelope != null && !reduceMotion(context);

  void _sync() {
    if (_run && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!_run && _ticker.isActive) {
      _ticker.stop();
      // Paused or reduced motion: the bars show where the song is, still.
      _snap();
    } else if (!_ticker.isActive) {
      _snap();
    }
  }

  /// Sets every column to the song's level at once (no glide).
  void _snap() {
    _fill(0, instant: true);
    repaint.value++;
  }

  void _onTick(Duration elapsed) {
    final dt = _last == Duration.zero ? 1 / 60 : (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _fill(dt.clamp(0.0, 0.1));
    repaint.value++;
  }

  void _fill(double dt, {bool instant = false}) {
    final env = widget.envelope;
    final at = (widget.position?.call() ?? Duration.zero).inMicroseconds / 1e6;
    // Attack within a frame or two; release over about half a second.
    final rise = 1 - exp(-dt * 28);
    for (var x = 0; x < cols; x++) {
      final target = env == null ? _rest(x) : _sample(env, at + (x - _head) * _slice);
      final l = levels[x];
      final next = instant ? target : (target > l ? l + (target - l) * rise : max(target, l - dt * 1.6));
      levels[x] = next;
      if (instant || next >= peaks[x]) {
        peaks[x] = next;
        _hold[x] = 0.4;
      } else if ((_hold[x] -= dt) <= 0) {
        peaks[x] = max(next, peaks[x] - dt * 0.8);
      }
    }
  }

  /// Before the envelope arrives: a low, still hump, never a fake dance.
  static double _rest(int x) => 0.12 + 0.1 * sin(x / (cols - 1) * pi);

  /// The envelope at [seconds], interpolated between its samples, 0 to 1.
  static double _sample(Uint8List env, double seconds) {
    if (seconds < 0 || env.isEmpty) return 0.04;
    final f = seconds * loudnessRate;
    final i = f.floor();
    if (i >= env.length - 1) return i < env.length ? env[i] / 255 : 0.04;
    final t = f - i;
    // A floor of 4 % keeps one dot lit, so silence still reads as the meter.
    return max(0.04, (env[i] * (1 - t) + env[i + 1] * t) / 255);
  }

  @override
  void dispose() {
    _ticker.dispose();
    repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(size: widget.size, painter: _MeterPainter(this)),
    ),
  );
}

/// Draws [_DotMeterState]'s columns. The unlit grid is recorded once per size;
/// each frame adds the lit dots to one path and draws it once, plus the part-lit
/// top dots and peaks. Paints and the path are reused, so a frame allocates
/// next to nothing.
class _MeterPainter extends CustomPainter {
  _MeterPainter(this.s) : super(repaint: s.repaint);

  final _DotMeterState s;

  static final _litPaint = Paint()..color = _played;

  /// 70 % of [_played] on black.
  static const _coming = Color(0xFFA6A6A6);
  static final _dotPaint = Paint();
  static final _offPaint = Paint()..color = _unplayed;
  static final _path = Path();
  static ui.Picture? _grid;
  static Size? _gridSize;

  static const _side = 4.6, _radius = Radius.circular(1.4);

  static int rowsFor(Size size) => max(6, (size.height / 8).round());

  @override
  void paint(Canvas canvas, Size size) {
    const cols = _DotMeterState.cols;
    // Cells stay about 8 dp: a taller meter has more rows, not bigger dots.
    final rows = rowsFor(size);
    final dx = size.width / cols, dy = size.height / rows;
    RRect cell(int x, int y) => RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(dx * (x + 0.5), dy * (y + 0.5)), width: _side, height: _side), _radius);

    if (_grid == null || _gridSize != size) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      final p = Path();
      for (var x = 0; x < cols; x++) {
        for (var y = 0; y < rows; y++) {
          p.addRRect(cell(x, y));
        }
      }
      c.drawPath(p, _offPaint);
      _grid?.dispose();
      _grid = rec.endRecording();
      _gridSize = size;
    }
    canvas.drawPicture(_grid!);

    // Columns right of the playhead are still to come: lit at 70 %, so
    // "just played -> coming" reads across the meter.
    for (final coming in const [false, true]) {
      _path.reset();
      final lit = coming ? _coming : _played;
      for (var x = coming ? _DotMeterState._head + 1 : 0; x < (coming ? cols : _DotMeterState._head + 1); x++) {
        final v = s.levels[x].clamp(0.0, 1.0) * rows;
        final full = v.floor();
        for (var i = 0; i < full; i++) {
          _path.addRRect(cell(x, rows - 1 - i));
        }
        // The next dot up lights in part, so a rising bar glides between rows.
        final part = v - full;
        if (full < rows && part > 0.02) {
          _dotPaint.color = Color.lerp(_unplayed, lit, part)!;
          canvas.drawRRect(cell(x, rows - 1 - full), _dotPaint);
        }
        // The held peak: a dimmer dot that waits, then falls.
        final peak = (s.peaks[x].clamp(0.0, 1.0) * rows).floor();
        if (peak > full && peak < rows) {
          _dotPaint.color = Color.lerp(_unplayed, lit, 0.55)!;
          canvas.drawRRect(cell(x, rows - 1 - peak), _dotPaint);
        }
      }
      _litPaint.color = lit;
      canvas.drawPath(_path, _litPaint);
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) => old.s != s;
}

/// Opening a local file: a neutral dot scan and one line. No character, since
/// its saving pose means a download, and nothing sits over the poster but this.
class _Opening extends StatelessWidget {
  const _Opening({required this.audio});

  final bool audio;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(48, 0, 48, audio ? 40 + MediaQuery.paddingOf(context).bottom : 0),
    child: Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(Corner.field)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 140, child: MatrixScan(height: 10, rows: 2, neutral: true)),
          const SizedBox(height: 10),
          Text(audio ? 'Opening the song' : 'Opening the video', style: Txt.label.copyWith(color: Tone.text)),
        ],
      ),
    ),
  );
}

class _Failed extends StatelessWidget {
  const _Failed({required this.record, required this.state});

  final DownloadRecord record;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final missing = r.missing || r.mediaUri == null;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 48),
        child: StateBlock(
          // Can't decode is a failure; a file gone missing is something to look for.
          art: DotArt(missing ? DotScene.gone : DotScene.scatter, width: 280),
          title: missing ? 'This file is gone' : '$appName can’t play this file',
          body: missing
              ? 'It was moved or deleted outside $appName. You can download it again.'
              : r.kind == MediaKind.video
              ? 'This phone can’t decode its format, such as AV1. Another player may manage it.'
              : 'This phone can’t decode it. Another player may manage it.',
          action: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (r.fileName != null) ...[Text(r.fileName!, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.dataSmall), const SizedBox(height: 18)],
              if (missing)
                PrimaryButton(
                  label: 'Download again',
                  onTap: () async {
                    final navigator = Navigator.of(context);
                    await state.downloadAgain(r);
                    navigator.maybePop();
                  },
                )
              else
                PrimaryButton(label: 'Open in another app', onTap: () => state.engine.openFile(r.mediaUri!)),
              const SizedBox(height: 28),
              const DotRule(),
              const SizedBox(height: 18),
              // One line on what the action does, so the screen explains itself.
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: Tone.surface2, borderRadius: BorderRadius.circular(10)),
                    child: Icon(missing ? Icons.restart_alt_rounded : Icons.open_in_new_rounded, size: 18, color: Tone.text2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(missing ? 'Download again uses the same link and quality as before.' : 'Your phone asks which player to use; $appName keeps the file where it is.', style: Txt.label),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
