import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../bridge/engine.dart';
import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/presets.dart';
import '../../core/theme.dart';
import '../../core/tint.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../dot_art.dart';
import '../matrix.dart';
import '../rows.dart';
import '../widgets.dart';
import 'batch_sheet.dart';
import 'convert_sheet.dart';
import 'link_sheet.dart';
import 'player.dart';
import 'sheet.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.state,
    required this.onOpenQueue,
    required this.onOpenLibrary,
    required this.onOpenSettings,
    this.readClipboard = true,
    this.initialCopied,
  });

  final AppState state;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenSettings;
  final bool readClipboard;

  /// For previews: a link to show as already copied.
  final String? initialCopied;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late String? _copied = widget.initialCopied;

  /// The copied link's title and thumbnail, read once so the prompt can show
  /// what it is and the sheet opens without reading it again.
  MediaInfo? _copiedInfo;
  String? _infoFor;
  final _handled = <String>{};
  String? _finishedId;

  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    s.addListener(_onState);
    s.justFinished.addListener(_onFinished);
    if (widget.readClipboard) WidgetsBinding.instance.addPostFrameCallback((_) => _checkClipboard());
    WidgetsBinding.instance.addPostFrameCallback((_) => _onState());
    unawaited(_lookUp(_copied));
  }

  Future<void> _lookUp(String? url) async {
    // A playlist is listed when it is opened; reading it whole here would be slow.
    if (url == null || _infoFor == url || isPlaylistUrl(url)) return;
    _infoFor = url;
    if (_copiedInfo != null) setState(() => _copiedInfo = null);
    try {
      final info = await s.engine.fetchInfo(url);
      if (mounted && _copied == url) setState(() => _copiedInfo = info);
    } catch (_) {
      // The prompt keeps showing the link; the sheet reads it again and explains any error.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    s.removeListener(_onState);
    s.justFinished.removeListener(_onFinished);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Jobs may have moved while the app was in the background.
    unawaited(s.reconcile());
    // A start that failed or never reached the engine (often while the app was
    // in the background) gets another go.
    if (s.engineError != null || s.engineVersion == null) unawaited(s.retryEngine());
    // Rows the share card added while the app was away.
    unawaited(s.adoptShared());
    // A link shared while the app ran with no screen open waits until now.
    unawaited(s.takeSharedLink());
    unawaited(s.reloadSettings());
    unawaited(s.checkAppUpdate());
    if (widget.readClipboard) _checkClipboard();
  }

  void _onState() {
    final url = s.incomingUrl;
    if (url != null && mounted) {
      s.takeIncomingUrl();
      if (url.startsWith(savedRequestPrefix)) {
        // A tapped "saved" notification: straight to the Library, which marks the file.
        Navigator.of(context).popUntil((route) => route.isFirst);
        widget.onOpenLibrary();
        unawaited(s.showSaved(url.substring(savedRequestPrefix.length)));
        return;
      }
      if (url == pasteLinkRequest) {
        // The widget's Paste link: read the clipboard now the app has focus.
        unawaited(_checkClipboard().then((_) => mounted ? _paste() : null));
        return;
      }
      _handled.add(url);
      openLinks(context, s, url);
    }
  }

  void _onFinished() {
    if (mounted && s.justFinished.value != null) setState(() => _finishedId = s.justFinished.value);
  }

  Future<void> _checkClipboard() async {
    // Android only lets the focused app read the clipboard, which is why this runs on resume.
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final url = findUrl(data?.text);
    if (!mounted) return;
    // A link that is saving already is not offered again; one that is saved
    // shows as "Already saved" with Open.
    final busy = url != null && _savedFor(url) == null && s.records.any((r) => r.url == url);
    setState(() => _copied = url != null && !_handled.contains(url) && !busy ? url : null);
    unawaited(_lookUp(_copied));
  }

  DownloadRecord? _savedFor(String url) => s.saved.where((r) => r.url == url && !r.missing).firstOrNull;

  void _get(String url) {
    _handled.add(url);
    final saved = _savedFor(url);
    if (saved != null) {
      setState(() => _copied = null);
      openPlayer(context, s, saved);
      return;
    }
    final info = _infoFor == url ? _copiedInfo : null;
    setState(() => _copied = null);
    if (isPlaylistUrl(url)) {
      showBatchSheet(context, s, [url]);
    } else {
      showDownloadSheet(context, s, url, preloaded: info);
    }
  }

  /// Starts reading a link pasted in the sheet; opening it then reuses that read.
  void _readEarly(String url) {
    if (isPlaylistUrl(url) || _savedFor(url) != null) return;
    s.engine.fetchInfo(url).ignore();
  }

  Future<void> _paste() async {
    final text = await showLinkSheet(context, initial: _copied, onLink: _readEarly);
    if (text == null || !mounted) return;
    final urls = findUrls(text);
    // One link keeps the copied-link shortcuts (Already saved, the preloaded read).
    if (urls.length == 1) {
      _get(urls.first);
    } else {
      _handled.addAll(urls);
      unawaited(openLinks(context, s, text));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        // Paused downloads stay on Home, after the moving ones.
        final active = [...s.active, ...s.records.where((r) => r.state == JobState.paused)];
        final saved = s.saved;
        final failed = s.queueItems.where((r) => r.state == JobState.failed).toList();
        final copied = _copied;
        // The copied link's "Already saved" card already offers the same file: show it once.
        final finished = _finishedId == null || active.isNotEmpty || (copied != null && _savedFor(copied)?.id == _finishedId)
            ? null
            : saved.where((r) => r.id == _finishedId).firstOrNull;
        // Recent leaves out the file the card above shows, so no row repeats it.
        final recent = saved.where((r) => r.id != finished?.id).take(4).toList();
        final storage = s.storage;
        final videos = saved.where((r) => r.kind == MediaKind.video && !r.missing).length;
        return ColoredBox(
          color: Tone.page,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 40,
                          child: Row(
                            children: [
                              // The bolt strikes once whenever a download starts or lands.
                              MatrixMark(size: 36, pulse: '${active.length}/$_finishedId'),
                              const SizedBox(width: 10),
                              Expanded(child: Text(appName, style: Txt.title)),
                              if (storage != null) Text('${formatBytes(storage.$1)} free', style: Txt.dataSmall),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        LinkField(onTap: _paste),
                        const SizedBox(height: 10),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: copied != null
                              ? ClipboardPrompt(
                                  site: siteLabel(siteOf(copied)),
                                  link: copied.replaceFirst(RegExp(r'^https?://(www\.)?'), ''),
                                  title: _copiedInfo?.title ?? _savedFor(copied)?.title,
                                  saved: _savedFor(copied) != null,
                                  thumb: _copiedInfo == null
                                      ? const ClipRRect(
                                          borderRadius: BorderRadius.all(Radius.circular(6)),
                                          child: ColoredBox(
                                            color: Tone.surface2,
                                            child: SizedBox(width: 64, height: 36, child: MatrixScan(height: 36, rows: 4)),
                                          ),
                                        )
                                      : MediaThumb(
                                          seed: _copiedInfo!.title,
                                          kind: MediaKind.video,
                                          url: _copiedInfo!.thumbnail,
                                          width: 64,
                                          height: 36,
                                          radius: 6,
                                        ),
                                  onGet: () => _get(copied),
                                  onDismiss: () => setState(() {
                                    _handled.add(copied);
                                    _copied = null;
                                  }),
                                )
                              : Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.ios_share_rounded, size: 15, color: Tone.text3),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Or tap Share in any app and pick $appName',
                                          style: Txt.caption,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                        if (s.engineError != null && s.engineVersion == null) ...[const SizedBox(height: 12), _EngineBanner(state: s)],
                      ],
                    ),
                  ),
                ),
              ),
              if (active.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: SectionLabel(
                    active.every((r) => r.state == JobState.paused)
                        ? 'Paused'
                        // Nothing moving yet: the word the Queue uses.
                        : !active.any((r) => r.isMoving)
                        ? 'Up next'
                        : active.length == 1
                        ? 'Saving'
                        : 'Saving ${active.length}',
                    action: 'Queue',
                    onAction: widget.onOpenQueue,
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: PassCard(record: active.first, state: s, onTap: widget.onOpenQueue),
                  ),
                ),
                // The rest as compact rows, split by what they are doing.
                for (final (label, rows) in [
                  ('Also saving', active.skip(1).where((r) => r.state != JobState.queued && r.state != JobState.waitingNetwork).toList()),
                  ('Up next', active.skip(1).where((r) => r.state == JobState.queued || r.state == JobState.waitingNetwork).toList()),
                ])
                  if (rows.isNotEmpty) ...[
                    // The Queue's label style, with the count.
                    SliverToBoxAdapter(child: SectionLabel('$label · ${rows.length}')),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      sliver: SliverList.list(
                        children: [for (final r in rows.take(2)) ActiveRow(record: r, onTap: widget.onOpenQueue)],
                      ),
                    ),
                  ],
              ] else if (finished != null) ...[
                const SliverToBoxAdapter(child: SectionLabel('Just saved')),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: _DoneCard(record: finished, state: s),
                  ),
                ),
              ] else if (failed.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SizedBox(height: 22)),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: _FailedCard(failed: failed, state: s, onOpen: widget.onOpenQueue),
                  ),
                ),
              ],
              if (saved.isEmpty && active.isEmpty)
                // Centred between the share hint and the tab bar: the same
                // space above the art as below the last tip.
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.only(top: 24, bottom: MediaQuery.paddingOf(context).bottom + 24),
                    child: const Center(child: _EmptyHome()),
                  ),
                )
              else if (saved.isNotEmpty) ...[
                if (recent.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    // Closer to a card above than the 28 dp page sections: the
                    // card already ends in its own 14 dp padding and an edge.
                    child: SectionLabel(
                      'Recent',
                      action: 'See all',
                      onAction: widget.onOpenLibrary,
                      padding: EdgeInsets.fromLTRB(20, active.isNotEmpty || finished != null || failed.isNotEmpty || copied != null ? 14 : 28, 8, 0),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    sliver: SliverList.list(
                      children: [for (final r in recent) RecentRow(record: r, state: s)],
                    ),
                  ),
                ],
                if (videos > 0)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                    sliver: SliverToBoxAdapter(child: _ConvertRow(onTap: () => showPickVideoSheet(context, s))),
                  ),
              ],
              // The floating bar's height is the body's bottom padding, plus 16.
              if (saved.isNotEmpty || active.isNotEmpty) SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 16)),
            ],
          ),
        );
      },
    );
  }
}

String _site(DownloadRecord r) => siteLabel(r.site);

/// The top download as a boarding pass: who and what above the tear line,
/// time left, size and speed below it, and a dot progress bar.
class PassCard extends StatelessWidget {
  const PassCard({super.key, required this.record, required this.state, this.onTap});

  final DownloadRecord record;
  final AppState state;
  final VoidCallback? onTap;

  // Progress ticks rebuild this card alone (see DownloadRecord.live).
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: record.live, builder: (context, _) => _card(context));

  Widget _card(BuildContext context) {
    final r = record;
    final running = r.state == JobState.downloading;
    final finishing = r.state == JobState.postprocessing || r.state == JobState.saving;
    final paused = r.state == JobState.paused;
    // Not started: no saving colours and no percent until bytes arrive.
    final waiting = r.isWaiting;
    final total = r.expectedBytes;
    final got = total == null ? null : (total * r.percent / 100).round();
    final eta = running && r.etaSec != null ? formatDuration(r.etaSec) : null;
    // From 1.15x text the three numbers no longer fit on one line.
    final large = MediaQuery.textScalerOf(context).scale(10) > 11.5;
    // "Waiting" and a dash still fit side by side, so a waiting card stays
    // one row and its lower half stays short.
    final stack = large && !waiting;

    final hero = _Field(
      label: paused
          ? 'PAUSED AT'
          : waiting
          ? 'UP NEXT'
          : eta != null
          ? 'LEFT'
          : 'STATUS',
      labelColour: paused
          ? Hue.paused
          : waiting
          ? Tone.text3
          : Tone.text2,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          paused ? '${r.percent.round()}%' : eta ?? (finishing ? 'Finishing' : stateLabel(r)),
          maxLines: 1,
          style: paused || eta != null ? Txt.eta : Txt.dataLarge.copyWith(fontSize: 22, height: 1.6),
        ),
      ),
    );
    final size = _Field(
      label: 'SIZE',
      end: !stack,
      child: Text(total == null ? '—' : formatBytes(total), style: Txt.dataLarge.copyWith(fontSize: 17, color: total == null ? Tone.text3 : null)),
    );
    final speed = _Field(
      label: 'SPEED',
      end: !stack,
      child: Text(formatSpeed(r.speedBps), style: Txt.dataLarge.copyWith(fontSize: 17)),
    );
    final showSpeed = running && r.speedBps != null;
    // The thumbnail's colour, muted, on the edge and the dots only. Paused keeps yellow.
    final tint = paused || waiting ? null : state.tints.of(r);
    final fill = paused
        ? Blend.paused
        : waiting
        ? const [Tone.hairline, Tone.hairline]
        : tint == null
        ? Blend.saving
        : tintBlend(tint);
    final edge = tint == null ? fill : [for (final c in fill) c.withValues(alpha: 0.7)];

    return _Pass(
      onTap: onTap,
      colours: edge,
      top: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The item itself, once: its still at the top left. Smaller at large
          // text, so the title keeps its width.
          MediaThumb(seed: r.title, kind: r.kind, url: r.thumbUrl, path: r.thumbPath, width: large ? 72 : 96, height: large ? 40 : 54, radius: 6),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TagLine(
                    record: r,
                    dot: paused
                        ? Hue.paused
                        : waiting
                        ? Tone.text3
                        : Hue.saving,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    r.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (stack) ...[
            hero,
            const SizedBox(height: 12),
            Row(
              children: [
                size,
                if (showSpeed) ...[const SizedBox(width: 24), speed],
              ],
            ),
          ] else
            Row(
              // Labels on one line, figures under them.
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: hero),
                const SizedBox(width: 12),
                size,
                if (showSpeed) ...[const SizedBox(width: 18), speed],
              ],
            ),
          // Progress rail, then progress words and a round pause control. A
          // waiting item has none of them yet: the half hugs its numbers.
          if (!waiting) ...[
            const SizedBox(height: 16),
            finishing ? const MatrixScan(height: 10, rows: 2) : MatrixProgress(value: r.percent / 100, running: running, colors: fill),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        // Paused already shows its percent in the hero, so the footer only gives the size.
                        if (!paused)
                          TextSpan(
                            text: finishing ? statusLine(r) : '${r.percent.round()}%',
                            style: TextStyle(color: finishing ? Tone.text2 : Hue.saving),
                          ),
                        if (got != null && !finishing) TextSpan(text: '${paused ? '' : ' · '}${formatBytes(got)} saved'),
                      ],
                    ),
                    maxLines: 2,
                    style: Txt.dataSmall.copyWith(color: Tone.text2, fontSize: 12.5),
                  ),
                ),
                if (running || paused) ...[
                  const SizedBox(width: 12),
                  _RoundControl(
                    tooltip: paused ? 'Resume' : 'Pause',
                    glyph: paused ? Glyph.play : Glyph.pause,
                    onTap: () => unawaited(paused ? state.resume(r) : state.pause(r)),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A 40 dp round button with a 3:1 edge, inside a 48 dp tap target.
class _RoundControl extends StatelessWidget {
  const _RoundControl({required this.tooltip, required this.glyph, required this.onTap, this.colour = Tone.text});

  final String tooltip;
  final Glyph glyph;
  final VoidCallback onTap;

  /// The glyph's colour; Play on a saved file is mint.
  final Color colour;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        // The card's control is the largest pause in the app: 48 dp in a 56 dp target.
        child: SizedBox.square(
          dimension: 56,
          child: Center(
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Tone.surface2,
                shape: BoxShape.circle,
                border: Border.all(color: Tone.control),
              ),
              alignment: Alignment.center,
              child: GlyphIcon(glyph, size: 16, color: colour),
            ),
          ),
        ),
      ),
    ),
  );
}

/// "● VIMEO · 1080P  VIDEO". The dot is the card's state colour; the kind word
/// takes the media colour (video sky, audio lilac, converted mint).
class _TagLine extends StatelessWidget {
  const _TagLine({required this.record, required this.dot});

  final DownloadRecord record;
  final Color dot;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final audio = r.kind == MediaKind.audio;
    final preset = presetById(r.convertPreset);
    final converted = r.convertPreset != null;
    // Mint means done: a conversion still to run names its target in grey
    // ("YOUTUBE · FOR REELS") and says CONVERTED only once the file exists.
    final pending = converted && r.state != JobState.done;
    final kindColour = converted
        ? Hue.converted
        : audio
        ? Hue.audio
        : Hue.video;
    final target = preset == null
        ? null
        : preset.id == 'mp4'
        ? 'MP4'
        : 'FOR ${preset.label.toUpperCase()}';
    return Row(
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            [_site(r).toUpperCase(), if (pending && target != null) target else if (!audio && !converted) r.qualityLabel.toUpperCase()].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Txt.tag.copyWith(color: pending ? Tone.text3 : Tone.text2),
          ),
        ),
        if (!pending) ...[
          const SizedBox(width: 8),
          Text(
            converted
                ? 'CONVERTED'
                : audio
                ? 'AUDIO'
                : 'VIDEO',
            style: Txt.tag.copyWith(color: kindColour),
          ),
        ],
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child, this.end = false, this.labelColour = Tone.text2});

  final String label;
  final Widget child;
  final bool end;
  final Color labelColour;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    // text2, not text3: these 10.5 sp labels sit on the tinted card.
    children: [
      Text(label, style: Txt.tag.copyWith(color: labelColour)),
      const SizedBox(height: 6),
      child,
    ],
  );
}

/// Card with a perforated tear line between two halves, like a boarding pass.
/// A flat neutral surface; the state shows only as the 2 px top edge.
class _Pass extends StatelessWidget {
  const _Pass({required this.top, required this.bottom, this.onTap, required this.colours});

  final Widget top;
  final Widget bottom;
  final VoidCallback? onTap;
  final List<Color> colours;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final topH = [60.0, scale.scale(10.5) * 1.35 + 4 + scale.scale(15) * 1.25 * 2 + 6].reduce((a, b) => a > b ? a : b);
    final shape = _PassShape(14 + topH + 14 + 7);
    return Material(
      color: Tone.surface1,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 2,
            child: DecoratedBox(decoration: BoxDecoration(gradient: Blend.edge(colours))),
          ),
          InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
                  child: SizedBox(height: topH, child: top),
                ),
                const SizedBox(height: 14, child: CustomPaint(painter: _TearLine())),
                Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 14), child: bottom),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Rounded card with two notches where the tear line meets the edges.
class _PassShape extends ShapeBorder {
  const _PassShape(this.tearY);

  /// Distance from the card's top to the tear line.
  final double tearY;

  double notchY(Rect r) => r.top + tearY;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  Path _path(Rect r) {
    final card = Path()..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(Corner.card)));
    final y = notchY(r);
    final notches = Path()
      ..addOval(Rect.fromCircle(center: Offset(r.left, y), radius: 8))
      ..addOval(Rect.fromCircle(center: Offset(r.right, y), radius: 8));
    return Path.combine(PathOperation.difference, card, notches);
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    canvas.drawPath(
      _path(rect.deflate(0.5)),
      Paint()
        ..color = Tone.hairline
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  ShapeBorder scale(double t) => this;
}

class _TearLine extends CustomPainter {
  const _TearLine();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Tone.hairline
      ..strokeWidth = 1.2;
    final y = size.height / 2;
    for (var x = 16.0; x < size.width - 16; x += 8) {
      canvas.drawLine(Offset(x, y), Offset(x + 4, y), p);
    }
  }

  @override
  bool shouldRepaint(_TearLine old) => false;
}

/// The download that just landed, as one row: its picture, what it is and
/// Play. Its thumbnail shows once; Recent below leaves this file out.
class _DoneCard extends StatelessWidget {
  const _DoneCard({required this.record, required this.state});

  final DownloadRecord record;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final r = record;
    return Material(
      color: Tone.surface1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Corner.card),
        side: BorderSide(color: Hue.done.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPlayer(context, state, r),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Stack(
                children: [
                  MediaThumb(seed: r.title, kind: r.kind, path: r.thumbPath, url: r.thumbUrl, width: 112, height: 63, radius: Corner.thumb),
                  Positioned(
                    left: 5,
                    bottom: 5,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: const BoxDecoration(color: Hue.done, shape: BoxShape.circle),
                      child: const Center(child: GlyphIcon(Glyph.check, size: 12, color: Tone.onPrimary, stroke: 2.4)),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      joinFacts([formatBytes(r.sizeBytes), _site(r)]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.dataSmall.copyWith(color: Tone.text2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _RoundControl(
                tooltip: r.kind == MediaKind.image ? 'Open' : 'Play',
                glyph: Glyph.play,
                colour: Hue.done,
                onTap: () => openPlayer(context, state, r),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FailedCard extends StatelessWidget {
  const _FailedCard({required this.failed, required this.state, required this.onOpen});

  final List<DownloadRecord> failed;
  final AppState state;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final r = failed.first;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Corner.card),
      child: Container(
        decoration: BoxDecoration(
          color: Tone.surface1,
          borderRadius: BorderRadius.circular(Corner.card),
          border: Border.all(color: Tone.hairline),
        ),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 2,
              child: DecoratedBox(decoration: BoxDecoration(gradient: Blend.edge(Blend.failed))),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const DotBadge(state: DotState.failed, size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          failed.length == 1 ? '1 download stopped' : '${failed.length} downloads stopped',
                          style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          r.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Txt.caption.copyWith(color: Tone.error),
                        ),
                      ],
                    ),
                  ),
                  SecondaryButton(label: 'Open', expand: false, height: 44, onTap: onOpen),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// No saves yet: dots streaming into the tray, one sentence and three tips.
class _EmptyHome extends StatelessWidget {
  const _EmptyHome();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The same drawing as onboarding page 1.
        DotArt(DotScene.inbox, width: 300),
        SizedBox(height: 18),
        Text(
          'Nothing saved yet',
          style: TextStyle(fontFamily: fontUi, fontSize: 19, fontWeight: FontWeight.w600, color: Tone.text),
        ),
        SizedBox(height: 6),
        Text(
          'Copy a video link in any app, then paste it above. Videos go to your gallery, songs to your music app.',
          textAlign: TextAlign.center,
          style: Txt.body,
        ),
        SizedBox(height: 24),
        _Tip(text: 'Downloads keep going after you close the app'),
        SizedBox(height: 8),
        _Tip(text: 'Any size from 360p to 4K, or just the audio'),
      ],
    ),
  );
}

/// One quiet line led by a small off-white pixel.
class _Tip extends StatelessWidget {
  const _Tip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: EdgeInsets.only(top: MediaQuery.textScalerOf(context).scale(14) * 0.7 - 2),
        child: Container(
          width: 4,
          height: 4,
          decoration: BoxDecoration(color: Tone.text3, borderRadius: BorderRadius.circular(1)),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(child: Text(text, style: Txt.body)),
    ],
  );
}

/// A quiet link under Recent, not another card.
class _ConvertRow extends StatelessWidget {
  const _ConvertRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(Corner.field),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        children: [
          const SizedBox(
            width: 64,
            child: Center(child: GlyphIcon(Glyph.convert, size: 18, color: Tone.text2, stroke: 1.9)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text('Convert a video for Reels or Status', style: Txt.label.copyWith(color: Tone.text2)),
          ),
          const Icon(Icons.chevron_right_rounded, color: Tone.text3, size: 20),
        ],
      ),
    ),
  );
}

class _EngineBanner extends StatelessWidget {
  const _EngineBanner({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
    decoration: BoxDecoration(
      color: Tone.surface1,
      borderRadius: BorderRadius.circular(Corner.field),
      border: Border.all(color: Tone.hairline),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Engine not ready',
                style: Txt.label.copyWith(color: Tone.error, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(state.engineError!.message, style: Txt.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        TextButton(
          onPressed: () => unawaited(state.retryEngine()),
          style: TextButton.styleFrom(foregroundColor: Tone.accent, minimumSize: const Size(48, 44)),
          child: const Text('Retry'),
        ),
      ],
    ),
  );
}

/// A saved file as a compact row: 16:9 thumbnail, title, one mono data line.
class RecentRow extends StatelessWidget {
  const RecentRow({super.key, required this.record, required this.state});

  final DownloadRecord record;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final audio = r.kind == MediaKind.audio;
    final quality = audio ? r.fileFormat : r.qualityLabel;
    // Without a still the badge would sit on the film glyph, so the length
    // goes in the data line instead, as it does for songs.
    final still = r.thumbPath != null || r.thumbUrl != null;
    return InkWell(
      borderRadius: BorderRadius.circular(Corner.field),
      onTap: () => r.missing ? state.removeRecord(r) : openPlayer(context, state, r),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            // The same length badge as the Library rows.
            Stack(
              children: [
                MediaThumb(seed: r.title, kind: r.kind, path: r.thumbPath, url: r.thumbUrl, width: 64, height: 36, radius: 6, dim: r.missing),
                // Songs carry no badge, so it never covers the note; their
                // length goes in the data line instead.
                if (formatDuration(r.durationSec).isNotEmpty && !r.missing && !audio && still)
                  Positioned(
                    right: 3,
                    bottom: 3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                      decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(3)),
                      child: Text(formatDuration(r.durationSec), style: Txt.dataSmall.copyWith(fontSize: 9, color: Tone.text)),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.rowTitle.copyWith(color: r.missing ? Tone.text3 : Tone.text),
                  ),
                  const SizedBox(height: 3),
                  if (r.missing)
                    Text('Missing · tap to remove', style: Txt.dataSmall.copyWith(color: Hue.failed))
                  else
                    // One rule: the quality's colour is the media type (video sky,
                    // audio lilac). Healthy rows carry no dot.
                    Text.rich(
                      TextSpan(
                        children: [
                          if (quality.isNotEmpty)
                            TextSpan(
                              text: '$quality  ',
                              style: TextStyle(color: audio ? Hue.audio : Hue.video),
                            ),
                          TextSpan(
                            text: joinFacts([
                              if (audio || !still) formatDuration(r.durationSec),
                              formatBytes(r.sizeBytes),
                              formatRelativeDay(r.finishedAt ?? r.createdAt),
                            ]),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.dataSmall,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A running download as a compact row: thumbnail, title, status and a progress line.
class ActiveRow extends StatelessWidget {
  const ActiveRow({super.key, required this.record, this.onTap, this.trailing});

  final DownloadRecord record;
  final VoidCallback? onTap;

  /// A control at the row's end, such as the Queue's pause button.
  final Widget? trailing;

  // Progress ticks rebuild this row alone (see DownloadRecord.live).
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: record.live, builder: (context, _) => _row(context));

  Widget _row(BuildContext context) {
    final r = record;
    final running = r.state == JobState.downloading;
    final moving = running || r.state == JobState.postprocessing || r.state == JobState.saving;
    return InkWell(
      borderRadius: BorderRadius.circular(Corner.field),
      onTap: onTap,
      child: Padding(
        // In a group (with a control) the row takes the Queue rows' insets.
        padding: trailing != null ? const EdgeInsets.fromLTRB(14, 10, 8, 10) : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            MediaThumb(seed: r.title, kind: r.kind, url: r.thumbUrl, path: r.thumbPath, width: 64, height: 36, radius: 6),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.rowTitle),
                  const SizedBox(height: 3),
                  Text(
                    // Beside a control the speed goes, so the time left is never cut.
                    running && trailing != null
                        ? ['${r.percent.round()}%', formatEta(r.etaSec)].where((s) => s.isNotEmpty).join(' · ')
                        : running
                        ? statusLine(r)
                        : [stateLabel(r), r.qualityLabel, if (r.expectedBytes != null) formatBytes(r.expectedBytes)].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.dataSmall,
                  ),
                  if (moving) ...[
                    const SizedBox(height: 7),
                    // The same dot bar as the pass card, one row of 4 px dots.
                    running
                        ? MatrixProgress(value: r.percent / 100, running: true, rows: 1, height: 4, colors: Blend.saving)
                        : const MatrixScan(height: 4, rows: 1),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          ],
        ),
      ),
    );
  }
}
