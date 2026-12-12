import 'dart:io';
import 'dart:math' show max;

import 'package:flutter/material.dart';

import '../bridge/engine.dart';
import '../core/theme.dart';
import 'glyphs.dart';
import 'matrix.dart';

/// A glass card over the backdrop: dark violet glass with a thin lilac rim.
class GlowCard extends StatelessWidget {
  const GlowCard({
    super.key,
    required this.child,
    this.gradient = Gradients.card,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.radius = Radii.card,
  });

  final Widget child;
  final Gradient gradient;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: const BorderSide(color: Palette.outline, width: 1),
    );
    return Material(
      shape: shape,
      clipBehavior: Clip.antiAlias,
      color: Colors.transparent,
      child: Ink(
        decoration: ShapeDecoration(gradient: gradient, shape: shape),
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Rows inside one rounded container, separated by inset hairlines.
class Group extends StatelessWidget {
  const Group({super.key, required this.children, this.dividerIndent = 16});

  final List<Widget> children;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(Divider(height: 1, thickness: 1, indent: dividerIndent, color: Tone.hairline));
      }
      items.add(children[i]);
    }
    return Material(
      color: Tone.surface2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Corner.field)),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: items),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.onTap, this.trailing});

  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
    child: Row(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: TextStyles.section),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right_rounded, color: Palette.textSoft, size: 26),
              ],
            ],
          ),
        ),
        const Spacer(),
        ?trailing,
      ],
    ),
  );
}

/// The dark full-width pill from the reference ("+ Add").
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.label, required this.onTap, this.icon = Glyph.plus});

  final String label;
  final VoidCallback? onTap;
  final Glyph icon;

  @override
  Widget build(BuildContext context) => Material(
    color: Palette.surface,
    shape: const StadiumBorder(side: BorderSide(color: Palette.outline)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 48,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GlyphIcon(icon, size: 18, color: Palette.textSoft),
            const SizedBox(width: 8),
            Text(label, style: TextStyles.button.copyWith(color: Palette.textSoft)),
          ],
        ),
      ),
    ),
  );
}

/// The primary action: a violet gradient pill.
class AccentButton extends StatelessWidget {
  const AccentButton({super.key, required this.label, required this.onTap, this.leading, this.height = 52});

  final String label;
  final VoidCallback? onTap;
  final Widget? leading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: Colors.transparent,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: enabled ? Gradients.accent : null, color: enabled ? null : Palette.surfaceHigh),
        child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 10)],
              Text(label, style: TextStyles.button.copyWith(color: enabled ? Colors.white : Palette.textMuted)),
            ],
          ),
        ),
        ),
      ),
    );
  }
}

/// A quiet secondary action, outlined like the reference's pill.
class GhostButton extends StatelessWidget {
  const GhostButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: Palette.text,
      shape: const StadiumBorder(side: BorderSide(color: Palette.outline)),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      textStyle: TextStyles.button,
    ),
    child: Text(label),
  );
}

class DotLabel extends StatelessWidget {
  const DotLabel(this.text, {super.key, this.color = Palette.accent, this.style});

  final String text;
  final Color color;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 7),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style ?? TextStyles.label.copyWith(color: Palette.text, fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

/// The reference's round icon button (top right of the header).
class RoundButton extends StatelessWidget {
  const RoundButton({super.key, required this.child, required this.onTap, this.size = 40, this.tooltip});

  final Widget child;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      shape: const CircleBorder(side: BorderSide(color: Color(0x33FFFFFF))),
      color: const Color(0x2EFFFFFF),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(dimension: size, child: Center(child: child)),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// A 2 dp progress line, like a scrub bar under a row.
class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, this.height = 3, this.indeterminate = false});

  final double value;
  final double height;
  final bool indeterminate;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height),
    child: LinearProgressIndicator(
      value: indeterminate ? null : value.clamp(0, 1),
      minHeight: height,
      color: Palette.accent,
      backgroundColor: const Color(0x22FFFFFF),
    ),
  );
}

/// A thumbnail: a cached file, a network image, or a tinted placeholder with a kind glyph.
class MediaThumb extends StatelessWidget {
  const MediaThumb({
    super.key,
    required this.seed,
    required this.kind,
    this.path,
    this.url,
    this.width = 48,
    this.height = 48,
    this.radius = Radii.thumb,
    this.dim = false,
    this.fit = BoxFit.cover,
  });

  /// How the picture fills the box; cover by default.
  final BoxFit fit;

  final String seed;
  final MediaKind kind;
  final String? path;
  final String? url;
  final double width;
  final double height;
  final double radius;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    // No picture: a neutral well with a large kind glyph in the media colour,
    // so audio rows never read as blank grey.
    final hue = kind == MediaKind.audio ? Hue.audio : Hue.video;
    final placeholder = ColoredBox(
      color: Tone.well,
      child: Center(
        child: kind == MediaKind.image
            ? Icon(Icons.image_outlined, size: (width < height ? width : height) * 0.55, color: hue)
            : GlyphIcon(
                kind == MediaKind.audio ? Glyph.music : Glyph.film,
                size: (width < height ? width : height) * 0.55,
                color: hue,
                stroke: 1.8,
              ),
      ),
    );
    // While a thumbnail loads, a dot field is scanned in its place.
    final loading = ColoredBox(color: Tone.surface2, child: MatrixScan(height: height, rows: max(2, (height / 9).round()), neutral: true));
    Widget image = placeholder;
    final local = path ?? (url != null && url!.startsWith('file://') ? Uri.parse(url!).toFilePath() : null);
    if (local != null && File(local).existsSync()) {
      image = Image.file(File(local), fit: fit, errorBuilder: (_, _, _) => placeholder);
    } else if (url != null && !url!.startsWith('file://')) {
      image = Image.network(
        url!,
        fit: fit,
        errorBuilder: (_, _, _) => placeholder,
        frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : loading,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: dim
            ? Stack(fit: StackFit.expand, children: [image, const ColoredBox(color: Color(0xB3000000))])
            : image,
      ),
    );
  }
}

/// A thumbnail in the reference's thick pale-lilac frame.
class RimThumb extends StatelessWidget {
  const RimThumb({super.key, required this.thumb, this.radius = 20, this.rim = 3});

  final MediaThumb thumb;
  final double radius;
  final double rim;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(rim),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFEDE3FF), Color(0xFFB89CF0), Color(0xFF8E6BD6)],
      ),
      boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 3))],
    ),
    child: thumb,
  );
}

/// A grey block that pulses gently while content loads.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height = 14, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.45, end: 1.0).animate(_c),
    child: Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(color: Tone.surface3, borderRadius: BorderRadius.circular(widget.radius)),
    ),
  );
}

/// Header for pushed screens: a glass back button, the title and actions.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader(this.title, {super.key, this.actions = const [], this.back = true, this.overline});

  final String title;
  final String? overline;
  final List<Widget> actions;
  final bool back;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (back || actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Row(
              children: [
                if (back)
                  RoundButton(
                    tooltip: 'Back',
                    size: 46,
                    onTap: () => Navigator.of(context).maybePop(),
                    child: const Icon(Icons.arrow_back_rounded, size: 20, color: Palette.text),
                  ),
                const Spacer(),
                ...actions,
              ],
            ),
          ),
        PageTitle(title: title, overline: overline),
      ],
    ),
  );
}

/// The reference's heading pair: a soft overline over a big friendly title.
class PageTitle extends StatelessWidget {
  const PageTitle({super.key, required this.title, this.overline, this.trailing});

  final String title;
  final String? overline;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (overline != null) ...[Text(overline!, style: TextStyles.overline), const SizedBox(height: 6)],
              Text(title, style: TextStyles.hello, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}
/// Illustration, one line of title, one of help and an optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.art, required this.title, required this.body, this.action});

  final Widget art;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        art,
        const SizedBox(height: 20),
        Text(title, textAlign: TextAlign.center, style: TextStyles.title.copyWith(fontSize: 18)),
        const SizedBox(height: 8),
        Text(body, textAlign: TextAlign.center, style: TextStyles.body),
        if (action != null) ...[const SizedBox(height: 20), action!],
      ],
    ),
  );
}
