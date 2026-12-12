import 'dart:math' show min;

import 'package:flutter/material.dart';

import '../core/tokens.dart';
import 'glyphs.dart';
import 'dot_art.dart';

/// The main action: flat lilac with a dark label.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onTap, this.leading, this.detail, this.height = 52});

  final String label;
  final VoidCallback? onTap;
  final Widget? leading;

  /// Mono text after the label, e.g. the file size.
  final String? detail;
  final double height;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    final fg = on ? Tone.onPrimary : Tone.text3;
    return Semantics(
      button: true,
      enabled: on,
      label: detail == null ? label : '$label, $detail',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(Corner.field),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(color: on ? Tone.primary : Tone.surface3),
          child: InkWell(
            onTap: onTap,
            splashColor: const Color(0x22140A2E),
            highlightColor: const Color(0x14140A2E),
            child: SizedBox(
              height: height,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 10)],
                  Text(label, style: Txt.button.copyWith(color: fg)),
                  if (detail != null) ...[
                    Container(width: 1, height: 16, margin: const EdgeInsets.symmetric(horizontal: 12), color: fg.withValues(alpha: 0.35)),
                    Text(
                      detail!,
                      style: Txt.data.copyWith(color: fg, fontSize: 14, fontWeight: FontWeight.w500),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet action with a visible edge.
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({super.key, required this.label, required this.onTap, this.leading, this.height = 48, this.expand = true});

  final String label;
  final VoidCallback? onTap;
  final Widget? leading;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) => Material(
    color: Tone.surface2,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Corner.field),
      side: const BorderSide(color: Tone.control),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 8)],
              Text(
                label,
                style: Txt.button.copyWith(color: Tone.text, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The link field: one tappable bar with the paste action inside it.
class LinkField extends StatelessWidget {
  const LinkField({super.key, required this.onTap, this.hint = 'Paste a link'});

  final VoidCallback onTap;
  final String hint;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: hint,
    excludeSemantics: true,
    child: Material(
      color: Tone.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Corner.field),
        side: const BorderSide(color: Tone.control),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              const SizedBox(width: 16),
              const GlyphIcon(Glyph.link, size: 19, color: Tone.text2, stroke: 1.8),
              const SizedBox(width: 12),
              Expanded(
                child: Text(hint, style: Txt.rowTitle.copyWith(color: Tone.text3)),
              ),
              Container(
                width: 44,
                height: 44,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(color: Tone.primary, borderRadius: BorderRadius.circular(10)),
                child: const Center(child: GlyphIcon(Glyph.download, size: 19, color: Tone.onPrimary, stroke: 2.2)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// "Copied from YouTube" under the link field: a ready badge, what the
/// link is (its thumbnail and title once read), Get it and dismiss.
class ClipboardPrompt extends StatelessWidget {
  const ClipboardPrompt({
    super.key,
    required this.site,
    required this.link,
    required this.thumb,
    required this.onGet,
    required this.onDismiss,
    this.title,
    this.saved = false,
  });

  /// The link is in the library already: the card offers Open, not Get it.
  final bool saved;

  final String site;
  final String link;

  /// The link's title; null while it is being read, when the link shows instead.
  final String? title;

  /// The thumbnail, or a scanning dot field while the link is read.
  final Widget thumb;
  final VoidCallback onGet;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 4, 12),
    decoration: BoxDecoration(
      color: Tone.surface1,
      borderRadius: BorderRadius.circular(Corner.field),
      border: Border.all(color: Tone.hairline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            DotBadge(state: saved ? DotState.done : DotState.ready, size: 32),
            const SizedBox(width: 8),
            Expanded(
              child: Text(saved ? 'Already saved · $site' : 'Copied from $site', style: Txt.label.copyWith(color: Tone.text)),
            ),
            SizedBox.square(
              dimension: 36,
              child: IconButton(
                tooltip: 'Dismiss',
                padding: EdgeInsets.zero,
                onPressed: onDismiss,
                icon: const GlyphIcon(Glyph.close, size: 16, color: Tone.text2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Row(
            children: [
              thumb,
              const SizedBox(width: 12),
              Expanded(
                child: title != null
                    ? Text(
                        title!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600, fontSize: 14),
                      )
                    : Text(link, maxLines: 2, overflow: TextOverflow.ellipsis, style: Txt.dataSmall),
              ),
              const SizedBox(width: 10),
              _SmallAccent(label: saved ? 'Open' : 'Get it', onTap: onGet),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SmallAccent extends StatelessWidget {
  const _SmallAccent({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Tone.primary,
    borderRadius: BorderRadius.circular(10),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        child: Text(label, style: Txt.button.copyWith(fontSize: 14, color: Tone.onPrimary)),
      ),
    ),
  );
}

/// Two or three equal segments. The selected one is filled; all have an edge.
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.items, required this.value, required this.onChanged, this.tints = const {}});

  final List<(T, String, Glyph?, bool)> items; // value, label, glyph, enabled

  /// The selected segment's glyph takes its value's colour, e.g. video sky, audio lilac.
  final Map<T, Color> tints;
  final T value;
  final ValueChanged<T> onChanged;

  bool get _tight => items.length >= 4;

  @override
  Widget build(BuildContext context) => Container(
    height: 48,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: Tone.page,
      borderRadius: BorderRadius.circular(Corner.field),
      border: Border.all(color: Tone.control),
    ),
    // Stretched, so the selected segment's pill fills the control's height
    // instead of hugging its label.
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (v, label, glyph, enabled) in items)
          Expanded(
            child: Semantics(
              button: true,
              selected: v == value,
              enabled: enabled,
              label: label,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: enabled ? () => onChanged(v) : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(color: v == value ? Tone.surface3 : const Color(0x00212126), borderRadius: BorderRadius.circular(Corner.field - 3)),
                  // Four or more segments get a smaller icon, gap and label, and
                  // shrink to fit if needed, so every segment sits evenly.
                  padding: EdgeInsets.symmetric(horizontal: _tight ? 6 : 0),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (glyph != null) ...[
                          GlyphIcon(glyph, size: _tight ? 14 : 16, color: v == value ? tints[v] ?? Tone.text : Tone.text3, stroke: 1.8),
                          SizedBox(width: _tight ? 5 : 8),
                        ],
                        Text(
                          _tight ? label.replaceAll('  ', ' ') : label,
                          maxLines: 1,
                          style: Txt.label.copyWith(
                            fontSize: _tight ? 13 : 14,
                            color: !enabled
                                ? Tone.text3.withValues(alpha: 0.5)
                                : v == value
                                ? Tone.text
                                : Tone.text2,
                            fontWeight: v == value ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// A thin solid progress line.
class Progress extends StatelessWidget {
  const Progress({super.key, required this.value, this.height = 3, this.indeterminate = false, this.color = Tone.accent});

  final double value;
  final double height;
  final bool indeterminate;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height),
    child: LinearProgressIndicator(value: indeterminate ? null : value.clamp(0, 1), minHeight: height, color: color, backgroundColor: Tone.track),
  );
}

/// A tab's heading: the title, a mono detail on the right, an optional caption.
class PageHead extends StatelessWidget {
  const PageHead(this.title, {super.key, this.detail, this.caption, this.trailing, this.leading});

  final String title;
  final String? detail;
  final String? caption;
  final Widget? trailing;

  /// A back button on pushed screens, in the title's row.
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 40,
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 4)],
              Expanded(child: Text(title, style: Txt.title)),
              if (detail != null) Text(detail!, style: Txt.dataSmall),
              ?trailing,
            ],
          ),
        ),
        if (caption != null) Text(caption!, style: Txt.caption.copyWith(color: Tone.text2)),
      ],
    ),
  );
}

/// A mono overline between groups of rows, e.g. "TODAY".
class TagLabel extends StatelessWidget {
  const TagLabel(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 4), this.colour = Tone.text2});

  final String text;
  final EdgeInsets padding;
  final Color colour;

  // A dot marker leads each label: three pixels in a row.
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      children: [
        for (var i = 0; i < 3; i++)
          Container(
            width: 3,
            height: 3,
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: colour.withValues(alpha: 0.4 + 0.3 * i),
              borderRadius: BorderRadius.circular(0.8),
            ),
          ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(text.toUpperCase(), style: Txt.tag.copyWith(color: colour)),
        ),
      ],
    ),
  );
}

/// "Recent" with an optional trailing text action.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.title, {super.key, this.action, this.onAction, this.padding = const EdgeInsets.fromLTRB(20, 28, 8, 6)});

  final String title;
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      children: [
        Expanded(child: Text(title, style: Txt.heading)),
        if (action != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(foregroundColor: Tone.text2, minimumSize: const Size(48, 40), textStyle: Txt.label),
            child: Text(action!),
          ),
      ],
    ),
  );
}

/// A plain thumbnail tile when no image is available: neutral, with the kind glyph.
class PlainThumb extends StatelessWidget {
  const PlainThumb({super.key, required this.audio, required this.width, required this.height, this.radius = Corner.thumb});

  final bool audio;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(color: Tone.surface3, borderRadius: BorderRadius.circular(radius)),
    child: Center(
      child: GlyphIcon(audio ? Glyph.music : Glyph.film, size: (width < height ? width : height) * 0.4, color: Tone.text3, stroke: 1.6),
    ),
  );
}

/// A row with a switch, for options.
class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, required this.value, required this.onChanged, this.detail});

  final String title;
  final String? detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Txt.rowTitle),
                  if (detail != null) ...[const SizedBox(height: 2), Text(detail!, style: Txt.caption)],
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    ),
  );
}

/// Grouped rows on surface2, split by hairlines.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children, this.indent = 16});

  final List<Widget> children;
  final double indent;

  @override
  Widget build(BuildContext context) => Material(
    color: Tone.surface2,
    borderRadius: BorderRadius.circular(Corner.field),
    clipBehavior: Clip.antiAlias,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) Divider(height: 1, thickness: 1, indent: indent, color: Tone.hairline), children[i]],
      ],
    ),
  );
}

/// Empty and error states: art, one sentence, one action.
class StateBlock extends StatelessWidget {
  const StateBlock({super.key, required this.art, required this.title, this.body, this.action});

  final Widget art;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      art,
      const SizedBox(height: 16),
      Text(title, textAlign: TextAlign.center, style: Txt.heading.copyWith(fontSize: 17)),
      if (body != null) ...[const SizedBox(height: 6), Text(body!, textAlign: TextAlign.center, style: Txt.body)],
      if (action != null) ...[const SizedBox(height: 18), action!],
    ],
  );
}

/// A floating note for work that carries on in the background: a dark bar
/// with an edge, 12 dp above the tab bar, led by the three-dot loader.
/// The page black fills the 12 dp gap and the side margins, so no list row
/// shows cut in half between the note and the bar.
SnackBar busySnack(String text, {String? detail, String? action, VoidCallback? onAction}) => SnackBar(
  behavior: SnackBarBehavior.floating,
  backgroundColor: Colors.transparent,
  elevation: 0,
  margin: EdgeInsets.zero,
  padding: EdgeInsets.zero,
  shape: const RoundedRectangleBorder(),
  content: DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, 0.2], colors: [Color(0x00000000), Tone.page]),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Container(
        height: 56,
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        decoration: BoxDecoration(
          color: Tone.surface2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Tone.hairline),
        ),
        child: Row(
          children: [
            const DotLoader(),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.body.copyWith(color: Tone.text, height: 1.25),
                  ),
                  if (detail != null) Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.caption),
                ],
              ),
            ),
            if (action != null && onAction != null) SnackBarAction(label: action, textColor: Tone.text, onPressed: onAction),
          ],
        ),
      ),
    ),
  ),
);

/// Three small dots lighting in turn, in the quiet grey.
class DotLoader extends StatefulWidget {
  const DotLoader({super.key, this.colour = Tone.text3});

  final Color colour;

  @override
  State<DotLoader> createState() => _DotLoaderState();
}

class _DotLoaderState extends State<DotLoader> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  /// Dot [i]'s alpha with the light at [head] (0…3, wrapping).
  static double _glow(double head, int i) {
    final d = ((head - i) % 3 + 3) % 3;
    final near = min(d, 3 - d);
    return 0.35 + 0.65 * (1 - near).clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              // The light glides left to right, wrapping round; the others rest at 35%.
              color: widget.colour.withValues(alpha: _glow(_c.value * 3, i)),
              borderRadius: BorderRadius.circular(1.2),
            ),
          ),
        ],
      ],
    ),
  );
}

/// Height of the floating tab bar itself, without its margins.
const navBarHeight = 56.0;

/// Four tabs on a floating near-black bar, lifted off the bottom edge.
/// A row of dots runs along its top edge; five of them are lit over the active
/// tab, and on a tap they hop cell by cell to the new tab, the leading dot first.
/// While something downloads, the Queue tab's five run the saving sweep.
class NavBar extends StatefulWidget {
  const NavBar({super.key, required this.index, required this.onTap, this.busy = false, this.count = 0, this.settingsDot = false});

  final int index;
  final ValueChanged<int> onTap;

  /// Something is downloading: the Queue tab runs the saving sweep.
  final bool busy;

  /// How many downloads are saving or waiting, shown on the Queue icon.
  final int count;

  /// A newer version is out and Settings has not been opened since: a dot on its icon.
  final bool settingsDot;

  static const tabs = [(Glyph.home, 'Home'), (Glyph.queue, 'Queue'), (Glyph.library, 'Library'), (Glyph.gear, 'Settings')];

  @override
  State<NavBar> createState() => _NavBarState();
}

class _NavBarState extends State<NavBar> with TickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 320), value: 1);
  late final _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  late int _from = widget.index;

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NavBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _from = old.index;
      if (_still) {
        _move.value = 1;
      } else {
        _move.forward(from: 0);
      }
    }
    _sync();
  }

  void _sync() {
    final run = widget.busy && !_still;
    if (run && !_sweep.isAnimating) _sweep.repeat();
    if (!run && _sweep.isAnimating) _sweep.stop();
  }

  @override
  void dispose() {
    _move.dispose();
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    // Page black around the bar, its corners and the inset below it, so no
    // row peeks through (under a floating note it showed as a cut thumbnail).
    return ColoredBox(
      color: Tone.page,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 0, 14, 10 + inset),
        child: Container(
          height: navBarHeight,
          decoration: BoxDecoration(
            color: Tone.surface1,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Tone.hairline),
          ),
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 7,
                height: 4,
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_move, _sweep]),
                      builder: (_, _) => CustomPaint(
                        painter: NavDotsPainter(from: _from, to: widget.index, t: _move.value, saving: widget.busy, sweep: _sweep.value),
                      ),
                    ),
                  ),
                ),
              ),
              Row(children: [for (final (i, (glyph, label)) in NavBar.tabs.indexed) Expanded(child: _tab(i, glyph, label))]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(int i, Glyph glyph, String label) {
    final on = i == widget.index;
    return Semantics(
      button: true,
      selected: on,
      label: widget.busy && i == 1 ? '$label, downloading' : label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: () => widget.onTap(i),
        radius: 30,
        child: Padding(
          padding: const EdgeInsets.only(top: 11),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 44,
                height: 20,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    GlyphIcon(glyph, size: 20, color: on ? Tone.text : Tone.text3, stroke: on ? 2.1 : 1.7),
                    // How many are downloading, in mono, on the Queue icon.
                    if (i == 1 && widget.count > 0)
                      Positioned(
                        right: 0,
                        top: -1,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 15),
                          height: 15,
                          padding: const EdgeInsets.symmetric(horizontal: 3.5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Tone.text,
                            borderRadius: BorderRadius.circular(7.5),
                            border: Border.all(color: Tone.surface1, width: 2),
                          ),
                          child: Text(
                            '${widget.count}',
                            style: Txt.dataSmall.copyWith(fontSize: 9, height: 1, color: Tone.onPrimary, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                    if (i == 3 && widget.settingsDot)
                      Positioned(
                        right: 9,
                        top: -1,
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: Tone.accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: Tone.surface1, width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: Txt.caption.copyWith(
                  fontSize: 10.5,
                  height: 1.15,
                  color: on ? Tone.text : Tone.text3,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The nav bar's dot row. Every cell is a faint dot; the marker is five lit
/// cells centred on a tab. During a move ([t] 0 → 1) each lit dot hops whole
/// cells from [from] to [to], one after another, leaving a short dim trail.
class NavDotsPainter extends CustomPainter {
  NavDotsPainter({required this.from, required this.to, required this.t, this.saving = false, this.sweep = 0});

  final int from;
  final int to;
  final double t;
  final bool saving;
  final double sweep;

  static const pitch = 6.0;
  static const marker = 5;
  static const tabs = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final cols = ((size.width - 52) / pitch).floor();
    final ox = (size.width - cols * pitch) / 2;
    final cy = size.height / 2;
    int centre(int tab) => ((size.width * (tab + 0.5) / tabs - ox) / pitch - 0.5).round();
    Offset at(double cell) => Offset(ox + (cell + 0.5) * pitch, cy);

    // Brightness of each cell: 1 for a lit dot, less for its trail.
    final level = List<double>.filled(cols, 0);
    void light(int cell, double v) {
      if (cell >= 0 && cell < cols && v > level[cell]) level[cell] = v;
    }

    final a = centre(from) - marker ~/ 2, b = centre(to) - marker ~/ 2;
    final right = b >= a;
    for (var k = 0; k < marker; k++) {
      // The dot nearest the target leaves first; each starts 45 ms after the last.
      final rank = right ? marker - 1 - k : k;
      final local = ((t - rank * 0.11) / 0.56).clamp(0.0, 1.0);
      final p = Curves.easeInOutCubic.transform(local);
      // Between cells the dot shares its light with both neighbours, so it
      // glides instead of hopping a cell per frame step.
      final pos = (a + k) + (b - a) * p;
      final cell = pos.floor(), part = pos - cell;
      light(cell, 1 - part);
      light(cell + 1, part);
      if (local > 0 && local < 1) {
        final dir = right ? -1 : 1;
        light((pos + dir).round(), 0.42);
        light((pos + dir * 2).round(), 0.18);
      }
    }

    final queue = centre(1) - marker ~/ 2;
    final faint = Paint()..color = const Color(0xFF26252B);
    final dot = Paint();
    for (var x = 0; x < cols; x++) {
      final c = at(x.toDouble());
      // Saving: three lit dots step across the Queue tab's five, lilac to sky.
      final q = x - queue;
      if (saving && q >= 0 && q < marker && t >= 1) {
        // A three-dot light glides across the five and wraps round.
        final head = (sweep * 2 % 1) * marker;
        final d = ((q - head) % marker + marker) % marker;
        final v = (1.5 - min(d, marker - d)).clamp(0.0, 1.0);
        dot.color = Color.lerp(Tone.track, Color.lerp(Blend.saving[0], Blend.saving[1], q / (marker - 1))!, v)!;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: 4, height: 4), const Radius.circular(1.1)), dot);
        continue;
      }
      final v = level[x];
      if (v <= 0) {
        canvas.drawCircle(c, 0.9, faint);
        continue;
      }
      dot.color = Color.lerp(faint.color, Tone.text, v)!;
      final s = 2 + 2 * v;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: s, height: s), Radius.circular(s * 0.28)), dot);
    }
  }

  @override
  bool shouldRepaint(NavDotsPainter old) => old.from != from || old.to != to || old.t != t || old.saving != saving || old.sweep != sweep;
}
