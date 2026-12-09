import 'dart:async';

import 'package:flutter/material.dart';

import '../../bridge/engine.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../backdrop.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../dot_art.dart';
import '../matrix.dart';
import '../rows.dart';
import '../widgets.dart';
import 'home.dart' show ActiveRow, PassCard;

bool _running(DownloadRecord r) => r.isActive && r.state != JobState.queued && r.state != JobState.waitingNetwork;

void cancelWithUndo(BuildContext context, AppState state, DownloadRecord record) {
  final messenger = ScaffoldMessenger.of(context);
  state.hide(record);
  var undone = false;
  messenger.hideCurrentSnackBar();
  messenger
      .showSnackBar(
        SnackBar(
          content: Text('Canceled “${record.title}”'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              undone = true;
              state.restore(record);
            },
          ),
        ),
      )
      .closed
      .then((_) {
        if (!undone) unawaited(state.commitCancel(record));
      });
}

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key, required this.state, this.onAdd});

  final AppState state;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final items = state.queueItems;
        final now = items.where(_running).toList();
        final paused = items.where((r) => r.state == JobState.paused).toList();
        final next = items.where((r) => !_running(r) && r.state != JobState.failed && r.state != JobState.paused).toList();
        final failed = items.where((r) => r.state == JobState.failed).toList();
        final n = state.settings.parallel;
        final pace = n == 1 ? 'One at a time' : '$n at a time';
        final overline = state.settings.wifiOnly ? 'Wi-Fi only · ${pace.toLowerCase()}' : '$pace, in order';
        return PageBackdrop(
          child: SafeArea(
            bottom: false,
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(
                          height: 40,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text('Queue', style: Txt.title),
                          ),
                        ),
                        Text(overline, style: Txt.caption.copyWith(color: Tone.text2)),
                      ],
                    ),
                  ),
                ),
                if (items.isEmpty)
                  // Two quiet lanes, one per download slot, with the queue's
                  // rules. Centred between the subtitle and the tab bar, like
                  // the empty Home: the same space above the art as below the
                  // last rule.
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.only(top: 24, bottom: MediaQuery.paddingOf(context).bottom + 24),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 32),
                              child: StateBlock(
                                art: const DotArt(DotScene.lanes, width: 280),
                                title: 'All quiet',
                                body: 'Links you start wait here until they’re saved. Conversions for Instagram and WhatsApp line up here too.',
                                action: onAdd == null
                                    ? null
                                    : PrimaryButton(
                                        label: 'Paste a link',
                                        height: 48,
                                        leading: const GlyphIcon(Glyph.download, size: 18, color: Tone.onPrimary, stroke: 2.2),
                                        onTap: onAdd,
                                      ),
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.fromLTRB(20, 28, 20, 0),
                              child: Column(
                                children: [
                                  TagLabel('How it works', padding: EdgeInsets.only(bottom: 10)),
                                  _Rule(n: '2', text: 'Two downloads run at once; the rest wait in order'),
                                  SizedBox(height: 10),
                                  _Rule(icon: Icons.wifi_off_rounded, text: 'Nothing is lost if you close the app or lose signal'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                // The first running download gets the boarding pass; any other
                // running one is a compact row, so the screen never stacks two cards.
                if (now.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                    sliver: SliverToBoxAdapter(
                      child: PassCard(record: now.first, state: state),
                    ),
                  ),
                if (now.length > 1) ...[
                  SliverToBoxAdapter(child: SectionLabel('Also saving · ${now.length - 1}')),
                  // In the same group surface as Paused and Up next, with the same
                  // pause control, so every row lines up.
                  _group([
                    for (final r in now.skip(1))
                      ActiveRow(
                        record: r,
                        trailing: r.state == JobState.downloading
                            ? _CircleAction(glyph: Glyph.pause, tooltip: 'Pause', strong: true, onTap: () => unawaited(state.pause(r)))
                            : null,
                      ),
                  ]),
                ],
                // Paused items are their own group: they are not waiting their turn.
                if (paused.isNotEmpty) ...[
                  SliverToBoxAdapter(child: SectionLabel('Paused · ${paused.length}')),
                  _group([for (final r in paused) _QueueRow(record: r, state: state)]),
                ],
                if (next.isNotEmpty) ...[
                  SliverToBoxAdapter(child: SectionLabel('Up next · ${next.length}')),
                  _group([for (final r in next) _QueueRow(record: r, state: state)]),
                ],
                if (failed.isNotEmpty) ...[
                  SliverToBoxAdapter(child: SectionLabel('Needs a look · ${failed.length}')),
                  _group([for (final r in failed) _QueueRow(record: r, state: state)]),
                ],
                if (paused.isNotEmpty || next.isNotEmpty || failed.isNotEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(24, 14, 24, 0),
                      child: Text('Swipe a row left to cancel it.', style: Txt.caption),
                    ),
                  ),
                // The floating bar's height is the body's bottom padding. The
                // empty block already pads itself.
                if (items.isNotEmpty) SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 16)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _group(List<Widget> rows) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    sliver: SliverToBoxAdapter(child: Group(dividerIndent: 80, children: rows)),
  );
}

/// A queue rule with its number in dot-matrix pixels.
class _Rule extends StatelessWidget {
  const _Rule({this.n, this.icon, required this.text});

  /// A figure drawn in pixels, when the rule is a number; otherwise [icon].
  final String? n;
  final IconData? icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: Tone.surface2, borderRadius: BorderRadius.circular(10)),
        child: Center(
          child: n != null ? DotDigits(n!, pixel: 3.2, colour: Tone.text) : Icon(icon, size: 18, color: Tone.text2),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(child: Text(text, style: Txt.label)),
    ],
  );
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({required this.record, required this.state});

  final DownloadRecord record;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final failed = r.state == JobState.failed;
    final error = failed && r.error != null ? mapEngineError(r.error!) : null;
    // A waiting row has nothing to press: it starts on its own, and swipes away.
    final waiting = r.state == JobState.queued || r.state == JobState.waitingNetwork;
    final (glyph, label, action) = switch (r.state) {
      JobState.paused => (Glyph.play, 'Resume', () => state.resume(r)),
      JobState.failed => (Glyph.retry, 'Retry', () => state.retry(r)),
      _ => (Glyph.pause, 'Pause', () => state.pause(r)),
    };
    final canRetry = !failed || (error?.fix != ErrorFix.none);
    return Dismissible(
      key: ValueKey(r.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => cancelWithUndo(context, state, r),
      background: Container(
        color: Tone.surface3,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Cancel',
              style: TextStyle(color: Tone.coral, fontWeight: FontWeight.w600),
            ),
            SizedBox(width: 8),
            GlyphIcon(Glyph.close, size: 18, color: Tone.coral),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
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
                  // Only the state word takes the state colour; the quality keeps
                  // the media colour like every other row.
                  if (error != null)
                    Text(
                      error.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.dataSmall.copyWith(color: Hue.failed),
                    )
                  else
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: stateLabel(r),
                            style: TextStyle(color: r.state == JobState.paused ? Hue.paused : Tone.text2),
                          ),
                          TextSpan(text: ' · '),
                          TextSpan(
                            text: r.qualityLabel,
                            style: TextStyle(color: r.kind == MediaKind.audio ? Hue.audio : Hue.video),
                          ),
                          if (r.expectedBytes != null) TextSpan(text: ' · ${formatBytes(r.expectedBytes)}'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.dataSmall.copyWith(color: Tone.text2),
                    ),
                  if (r.state == JobState.paused && r.percent > 0) ...[
                    const SizedBox(height: 7),
                    MatrixProgress(value: r.percent / 100, rows: 1, height: 4, colors: Blend.paused),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (waiting)
              const SizedBox(width: 8)
            else if (canRetry)
              _CircleAction(glyph: glyph, tooltip: label, onTap: action, strong: true)
            else
              _CircleAction(glyph: Glyph.close, tooltip: 'Remove', onTap: () => state.removeRecord(r)),
          ],
        ),
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({required this.glyph, required this.tooltip, required this.onTap, this.strong = false});

  final Glyph glyph;
  final String tooltip;
  final VoidCallback onTap;
  final bool strong;

  @override
  // shortcut: the tap area is the 40 dp disc; widen it to 48 dp if rows feel hard to hit.
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
    child: Tooltip(
      message: tooltip,
      child: Material(
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Tone.surface3,
            border: Border.all(color: strong ? Tone.control : Tone.hairline),
          ),
          child: InkWell(
            onTap: onTap,
            // 40 dp, under the pass card's 48: a row never out-sizes the hero.
            child: SizedBox.square(
              dimension: 40,
              child: Center(child: GlyphIcon(glyph, size: 16, color: strong ? Tone.text : Tone.text2)),
            ),
          ),
        ),
      ),
    ),
  );
}
