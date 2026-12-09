import 'dart:math' show pi;

import 'package:flutter/material.dart';

import '../../bridge/engine.dart';
import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/presets.dart';
import '../../core/theme.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../app.dart' show Shell;
import '../widgets.dart';
import 'sheet.dart';

/// Picks a platform preset for a saved video and queues the conversion.
Future<void> showConvertSheet(BuildContext context, AppState state, DownloadRecord record, {String? presetId}) =>
    showAppSheet<void>(context, (_) => _ConvertSheet(state: state, record: record, initial: presetId, onQueue: Shell.queueOpener(context)));

/// Lists saved videos to convert, for when the tool is opened from Home.
Future<void> showPickVideoSheet(BuildContext context, AppState state, {String? presetId}) async {
  final videos = state.saved.where((r) => r.kind == MediaKind.video && !r.missing).toList();
  final picked = await showAppSheet<DownloadRecord>(
    context,
    (context) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text('Pick a video', style: Txt.title),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              videos.isEmpty
                  ? 'Save a video first. Then you can convert it for Instagram or WhatsApp here.'
                  : '$appName keeps the original and saves the converted copy next to it.',
              style: Txt.body,
            ),
          ),
          const SizedBox(height: 14),
          if (videos.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
              child: SingleChildScrollView(
                child: RowGroup(
                  indent: 92,
                  children: [for (final r in videos) _PickRow(record: r, onTap: () => Navigator.of(context).pop(r))],
                ),
              ),
            ),
        ],
      ),
    ),
  );
  if (picked != null && context.mounted) await showConvertSheet(context, state, picked, presetId: presetId);
}

/// A saved video to pick: the same row as Home's Recent list, with a chevron.
class _PickRow extends StatelessWidget {
  const _PickRow({required this.record, required this.onTap});

  final DownloadRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = record;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            MediaThumb(seed: r.title, kind: r.kind, path: r.thumbPath, url: r.thumbUrl, width: 64, height: 36, radius: 6),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.rowTitle),
                  const SizedBox(height: 3),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '${r.qualityLabel}  ', style: const TextStyle(color: Hue.video)),
                        TextSpan(text: joinFacts([formatBytes(r.sizeBytes), formatRelativeDay(r.finishedAt ?? r.createdAt)])),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.dataSmall,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Tone.text3),
          ],
        ),
      ),
    );
  }
}

class _ConvertSheet extends StatefulWidget {
  const _ConvertSheet({required this.state, required this.record, this.initial, this.onQueue});

  final AppState state;
  final DownloadRecord record;
  final String? initial;
  final VoidCallback? onQueue;

  @override
  State<_ConvertSheet> createState() => _ConvertSheetState();
}

class _ConvertSheetState extends State<_ConvertSheet> {
  late ConvertPreset _choice = presetById(widget.initial) ?? convertPresets.first;
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final job = await widget.state.convertSaved(widget.record, _choice);
    navigator.pop();
    // Worded from the job, so the note and the Home card agree.
    messenger?.showSnackBar(busySnack(
      job.isMoving ? 'Converting' : 'Added to queue',
      detail: _choice.id == 'mp4' ? 'MP4 that plays everywhere' : 'For ${_choice.group} ${_choice.label}',
      action: 'Queue',
      onAction: widget.onQueue,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final note = _choice.lengthNote(r.durationSec);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MediaThumb(seed: r.title, kind: r.kind, path: r.thumbPath, url: r.thumbUrl, width: 96, height: 54, radius: Corner.thumb),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('CONVERT FOR', style: Txt.tag.copyWith(color: Tone.text2)),
                    const SizedBox(height: 4),
                    Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Txt.heading.copyWith(fontSize: 17)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          PresetList(selected: _choice.id, onChanged: (p) => setState(() => _choice = p), durationSec: r.durationSec),
          const SizedBox(height: 14),
          if (note != null) ...[
            Center(child: Text(note, style: Txt.caption.copyWith(color: Tone.text2))),
            const SizedBox(height: 10),
          ],
          PrimaryButton(
            label: 'Convert for ${_choice.label}',
            leading: const GlyphIcon(Glyph.convert, size: 18, color: Tone.onPrimary),
            onTap: _busy ? null : _start,
          ),
        ],
      ),
    );
  }
}

/// Presets grouped by platform, one radio row each. Shared by the download sheet.
class PresetList extends StatelessWidget {
  const PresetList({super.key, required this.selected, required this.onChanged, this.durationSec, this.allowNone = false});

  final String? selected;
  final ValueChanged<ConvertPreset> onChanged;
  final int? durationSec;

  /// Shows "Keep the original" first, which selects nothing.
  final bool allowNone;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      if (allowNone)
        _PresetRow(
          id: '',
          title: 'Keep the original',
          detail: 'No re-encode',
          tag: null,
          on: selected == null,
          onTap: () => onChanged(const ConvertPreset('', '', '', '')),
        ),
      for (final p in convertPresets)
        _PresetRow(
          id: p.id,
          title: p.label,
          detail: p.lengthNote(durationSec) ?? p.detail,
          tag: p.group,
          on: selected == p.id,
          onTap: () => onChanged(p),
        ),
    ];
    return Group(children: rows);
  }
}

/// A tile with each target's own icon, tinted like the empty-state tips: the
/// original in the video colour, converted copies in the converted colour.
class _PresetTile extends StatelessWidget {
  const _PresetTile({required this.id, required this.colour});

  final String id;
  final Color colour;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    // Neutral well; the glyph carries the colour, as everywhere else.
      decoration: BoxDecoration(color: Tone.well, borderRadius: BorderRadius.circular(10)),
    child: id.isEmpty
        ? Center(child: GlyphIcon(Glyph.film, size: 17, color: colour, stroke: 1.8))
        : CustomPaint(painter: _PresetIconPainter(id, colour)),
  );
}

/// Reels: a tall 9:16 frame with a filmstrip edge. Story: a tall frame with
/// three progress segments.
/// Feed: a 4:5 photo. Status: a dashed ring. Chat: a speech bubble.
/// Anywhere: a file with a dot check. No play triangles: they read as a
/// video site's mark.
class _PresetIconPainter extends CustomPainter {
  _PresetIconPainter(this.id, this.colour);

  final String id;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 38);
    final p = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = colour;
    void frame(Rect r) => canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2.6)), p);
    const c = Offset(19, 19);
    switch (id) {
      case 'ig_reels':
        // A tall 9:16 frame with a filmstrip of square holes down its left edge.
        frame(Rect.fromCenter(center: c, width: 12.4, height: 22));
        canvas.drawLine(const Offset(16.6, 8), const Offset(16.6, 30), p);
        for (final y in const [11.5, 15.5, 19.5, 23.5, 27.5]) {
          canvas.drawRect(Rect.fromCenter(center: Offset(14.6, y), width: 1.5, height: 1.5), fill);
        }
      case 'ig_story':
        // A tall 9:16 frame with three progress segments across its top.
        frame(Rect.fromCenter(center: c, width: 12.4, height: 22));
        final bar = Paint()
          ..color = colour
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round;
        for (final x in const [15.4, 19.0, 22.6]) {
          canvas.drawLine(Offset(x - 0.9, 12), Offset(x + 0.9, 12), bar);
        }
      case 'ig_feed':
        frame(Rect.fromCenter(center: c, width: 18, height: 22));
        canvas.drawPath(
          Path()
            ..moveTo(12, 26)
            ..lineTo(17, 20)
            ..lineTo(21, 24)
            ..lineTo(23.5, 21.5)
            ..lineTo(26, 26),
          p,
        );
        canvas.drawCircle(const Offset(23.5, 14.5), 1.8, fill);
      case 'wa_status':
        for (var i = 0; i < 8; i++) {
          canvas.drawArc(Rect.fromCircle(center: c, radius: 11), i * pi / 4 + 0.15, pi / 4 - 0.45, false, p);
        }
        canvas.drawCircle(c, 3, fill);
      case 'wa_chat':
        canvas.drawPath(
          Path()
            ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(8, 9, 22, 16), const Radius.circular(6)))
            ..moveTo(13, 25)
            ..lineTo(11, 30)
            ..lineTo(18, 25),
          p,
        );
      default:
        // A file with a folded corner and a dot check: it opens anywhere.
        canvas.drawPath(
          Path()
            ..moveTo(12, 8)
            ..lineTo(22, 8)
            ..lineTo(27, 13)
            ..lineTo(27, 30)
            ..lineTo(12, 30)
            ..close()
            ..moveTo(22, 8)
            ..lineTo(22, 13)
            ..lineTo(27, 13),
          p,
        );
        for (final d in const [Offset(15.5, 21), Offset(17.8, 23.3), Offset(20.1, 21), Offset(22.4, 18.7)]) {
          canvas.drawCircle(d, 1.4, fill);
        }
    }
  }

  @override
  bool shouldRepaint(_PresetIconPainter old) => old.id != id || old.colour != colour;
}

class _PresetRow extends StatelessWidget {
  const _PresetRow({required this.id, required this.title, required this.detail, required this.tag, required this.on, required this.onTap});

  final String id;
  final String title;
  final String detail;
  final String? tag;
  final bool on;
  final VoidCallback onTap;

  // Neutral: mint means done, and nothing here is done yet.
  Color get _colour => on ? Tone.text : Tone.text2;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      color: on ? Tone.surface3 : const Color(0x00212126),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        children: [
          _PresetTile(id: id, colour: _colour),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tag == null || tag == 'Anywhere' ? title : '$tag $title', style: Txt.rowTitle),
                const SizedBox(height: 2),
                Text(detail, style: Txt.dataSmall),
              ],
            ),
          ),
          RadioDot(on: on, color: _colour),
        ],
      ),
    ),
  );
}

/// The radio used by every option list: an empty ring, or a disc in the media
/// colour (sky for video, lilac for audio) with a dark check.
class RadioDot extends StatelessWidget {
  const RadioDot({super.key, required this.on, this.color = Tone.primary});

  final bool on;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 160),
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: on ? color : null,
      border: on ? null : Border.all(color: Tone.control, width: 2),
    ),
    child: on ? const Center(child: GlyphIcon(Glyph.check, size: 12, color: Tone.onPrimary, stroke: 2.8)) : null,
  );
}
