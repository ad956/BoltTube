import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/qualities.dart';
import '../../core/tokens.dart';

/// A ruler of the video heights a link really offers, low to high. Tap or drag
/// to a notch; the chosen one turns lilac and its size and codec read out below.
/// Other streams at the same height live in "More formats".
class QualityPicker extends StatelessWidget {
  const QualityPicker({super.key, required this.options, required this.selected, required this.onChanged, this.lastUsed, this.readout = true});

  final List<QualityOption> options;
  final QualityOption? selected;
  final ValueChanged<QualityOption> onChanged;
  final String? lastUsed;

  /// The size and codec box under the ruler; off where there is no real link (Settings).
  final bool readout;

  static const _minSlot = 54.0;

  /// The streams the ruler shows, so "More formats" can list only the rest.
  static List<QualityOption> notchesFor(List<QualityOption> options, {QualityOption? selected, String? lastUsed}) =>
      QualityPicker(options: options, selected: selected, lastUsed: lastUsed, onChanged: (_) {}).notches;

  /// One option per height, lowest first. The chosen option stands in for its height.
  List<QualityOption> get notches {
    final groups = <int, List<QualityOption>>{};
    for (final o in options) {
      groups.putIfAbsent(o.height ?? 0, () => []).add(o);
    }
    QualityOption pickOne(List<QualityOption> g) =>
        g.where((o) => o.key == selected?.key).firstOrNull ??
        g.where((o) => o.key == lastUsed).firstOrNull ??
        // The plain frame rate stands for the height; 60 fps sits in More formats.
        g.where((o) => !o.label.endsWith('60')).firstOrNull ??
        g.first;
    return [for (final h in groups.keys.toList()..sort()) pickOne(groups[h]!)];
  }

  @override
  Widget build(BuildContext context) {
    final items = notches;
    if (items.isEmpty) return const SizedBox();
    final index = items.indexWhere((o) => (o.height ?? 0) == (selected?.height ?? -1));
    final sel = index < 0 ? null : items[index];

    void pick(int i) {
      final next = items[i.clamp(0, items.length - 1)];
      if (next.key != selected?.key) {
        HapticFeedback.selectionClick();
        onChanged(next);
      }
    }

    final ruler = LayoutBuilder(
      builder: (context, box) {
        // Slots grow with the text, so labels never touch; the ruler scrolls instead.
        final minSlot = MediaQuery.textScalerOf(context).scale(_minSlot);
        var slot = (box.maxWidth / items.length).clamp(minSlot, max(minSlot, 96.0)).toDouble();
        final scrolls = slot * items.length > box.maxWidth + 0.5;
        // When it scrolls, a whole number of slots fills the view and the
        // scroll snaps to slot edges, so the end labels are whole, never cut.
        if (scrolls) slot = box.maxWidth / max(1, (box.maxWidth / minSlot).floor());
        final width = slot * items.length;
        Widget strip = SizedBox(
          width: scrolls ? width : box.maxWidth,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _RulerPainter(count: items.length, selected: index, slot: scrolls ? slot : box.maxWidth / items.length)),
              ),
              Row(
                children: [
                  for (final (i, o) in items.indexed)
                    SizedBox(
                      width: scrolls ? slot : box.maxWidth / items.length,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => pick(i),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 38, bottom: 4),
                          child: Column(
                            children: [
                              Text(
                                o.label,
                                maxLines: 1,
                                style: Txt.data.copyWith(
                                  fontSize: 12.5,
                                  color: i == index ? Hue.video : Tone.text2,
                                  fontWeight: i == index ? FontWeight.w500 : FontWeight.w400,
                                ),
                              ),
                              const SizedBox(height: 3),
                              // One word each; at large text it shrinks to its slot rather than clip.
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    o.sizeBytes == null ? (readout ? '—' : o.detail) : formatBytes(o.sizeBytes, approx: false),
                                    maxLines: 1,
                                    style: Txt.dataSmall.copyWith(fontSize: 10.5, color: i == index ? Tone.text2 : Tone.text3),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
        if (scrolls) {
          // Large text: a scroller that keeps the chosen size centred, with
          // the edges fading so a cut label reads as "more this way".
          strip = _CentredScroller(
            centre: index < 0 ? 0 : slot * (index + 0.5),
            slot: slot,
            child: strip,
          );
        } else {
          final s = box.maxWidth / items.length;
          strip = GestureDetector(
            onHorizontalDragUpdate: (d) => pick((d.localPosition.dx / s).floor()),
            child: strip,
          );
        }
        return strip;
      },
    );

    return Semantics(
      slider: true,
      label: 'Video quality',
      value: sel == null ? 'None' : '${sel.label}, ${formatBytes(sel.sizeBytes, approx: sel.approx)}',
      increasedValue: index + 1 < items.length ? items[index + 1].label : null,
      decreasedValue: index > 0 ? items[index - 1].label : null,
      onIncrease: index + 1 < items.length ? () => pick(index + 1) : null,
      onDecrease: index > 0 ? () => pick(index - 1) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Tall enough for both label lines at any text size.
          ExcludeSemantics(
            child: SizedBox(
              height: 52 + MediaQuery.textScalerOf(context).scale(12.5) * 1.25 + MediaQuery.textScalerOf(context).scale(10.5) * 1.25,
              child: ruler,
            ),
          ),
          const SizedBox(height: 10),
          if (sel != null && readout) ExcludeSemantics(child: _Readout(option: sel, lastUsed: sel.key == lastUsed)),
        ],
      ),
    );
  }
}

class _CentredScroller extends StatefulWidget {
  const _CentredScroller({required this.centre, required this.slot, required this.child});

  /// The x of the chosen notch inside [child].
  final double centre;

  /// Scroll stops land on multiples of this.
  final double slot;
  final Widget child;

  @override
  State<_CentredScroller> createState() => _CentredScrollerState();
}

class _CentredScrollerState extends State<_CentredScroller> {
  final _c = ScrollController();

  void _centre({bool animate = false}) {
    if (!_c.hasClients) return;
    final p = _c.position;
    final to = _snap(widget.centre - p.viewportDimension / 2, p.maxScrollExtent);
    animate ? _c.animateTo(to, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic) : _c.jumpTo(to);
  }

  double _snap(double x, double maxExtent) => ((x / widget.slot).round() * widget.slot).clamp(0.0, maxExtent);

  bool _settle(ScrollEndNotification n) {
    final p = _c.position;
    final to = _snap(p.pixels, p.maxScrollExtent);
    if ((to - p.pixels).abs() > 0.5) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_c.hasClients) _c.animateTo(to, duration: const Duration(milliseconds: 160), curve: Curves.easeOutCubic);
      });
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _centre());
  }

  @override
  void didUpdateWidget(_CentredScroller old) {
    super.didUpdateWidget(old);
    if (old.centre != widget.centre) WidgetsBinding.instance.addPostFrameCallback((_) => _centre(animate: true));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ShaderMask(
    // A 32 px fade at each edge says "more this way".
    shaderCallback: (r) {
      final f = r.width <= 0 ? 0.1 : (32 / r.width).clamp(0.0, 0.3);
      return LinearGradient(
        colors: const [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
        stops: [0, f, 1 - f, 1],
      ).createShader(r);
    },
    blendMode: BlendMode.dstIn,
    child: NotificationListener<ScrollEndNotification>(
      onNotification: _settle,
      child: SingleChildScrollView(controller: _c, scrollDirection: Axis.horizontal, child: widget.child),
    ),
  );
}

class _Readout extends StatelessWidget {
  const _Readout({required this.option, required this.lastUsed});

  final QualityOption option;
  final bool lastUsed;

  static List<String> _lines(QualityOption o) {
    final facts = [for (final f in o.detail.split(' · ')) if (f.isNotEmpty) f];
    return [
      joinFacts([o.label, if (facts.isNotEmpty) facts.first]),
      if (facts.length > 1) joinFacts(facts.skip(1).toList()),
    ];
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    decoration: BoxDecoration(color: Tone.surface2, borderRadius: BorderRadius.circular(Corner.field)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('SIZE', style: Txt.tag),
              const SizedBox(height: 4),
              // One line at any text size: it shrinks rather than wrap.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  option.sizeBytes == null ? 'Unknown' : formatBytes(option.sizeBytes, approx: option.approx),
                  maxLines: 1,
                  style: Txt.dataLarge.copyWith(fontSize: 26),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        // The format side takes half and sets its lines flush with the card's right padding.
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(lastUsed ? 'LAST USED' : 'FORMAT', style: Txt.tag.copyWith(color: lastUsed ? Hue.video : Tone.text3)),
              const SizedBox(height: 6),
              // At large text each fact gets its own line, with no dangling "·".
              if (MediaQuery.textScalerOf(context).scale(10) > 11.5)
                for (final f in [option.label, ...option.detail.split(' · ')])
                  Text(f, maxLines: 1, textAlign: TextAlign.end, style: Txt.data.copyWith(fontSize: 14, color: Tone.text))
              else ...[
                // "1080p · H.264" on one line and the frame rate on the next,
                // so no line ends on a separator.
                for (final f in _lines(option))
                  Text(f, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: Txt.data.copyWith(fontSize: 14, color: Tone.text)),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({required this.count, required this.selected, required this.slot});

  final int count;
  final int selected;
  final double slot;

  @override
  void paint(Canvas canvas, Size size) {
    const base = 32.0;
    final minor = Paint()
      ..color = Tone.hairline
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    final major = Paint()
      ..color = Tone.control
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    // Fine marks between the notches, like a lens ring. They carry no value.
    for (var i = 0; i < count; i++) {
      final x0 = slot * i;
      for (var k = 1; k <= 3; k++) {
        if (k == 2) continue;
        final x = x0 + slot * k / 4;
        canvas.drawLine(Offset(x, base - 7), Offset(x, base), minor);
      }
    }
    for (var i = 0; i < count; i++) {
      final x = slot * (i + 0.5);
      if (i == selected) {
        // The chosen notch and its caret in solid sky, the video colour; the
        // lilac-to-sky blend belongs to saving.
        final p = Paint()
          ..color = Hue.video
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(x, base - 26), Offset(x, base), p);
        canvas.drawPath(
          Path()
            ..moveTo(x - 5, 0)
            ..lineTo(x + 5, 0)
            ..lineTo(x, 5)
            ..close(),
          Paint()..color = Hue.video,
        );
      } else {
        // The other notches are neutral grey; only the chosen one is sky.
        canvas.drawLine(Offset(x, base - 14), Offset(x, base), major);
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) => old.count != count || old.selected != selected || old.slot != slot;
}
