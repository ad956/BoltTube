import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../bridge/engine.dart';
import '../core/tokens.dart';
import 'glyphs.dart';
import 'widgets.dart';

/// The files of a post, every one ticked to start: a tap leaves one out.
/// [off] holds the left-out items' places in the post (from 1).
///
/// Tiles are 4:5, the shape of a post. A ticked tile wears a lilac ring and a
/// filled check; a left-out one shrinks a touch and dims a little, still clearly
/// tappable. Each tile carries its place in the post, with a play mark on a clip.
class GalleryPicker extends StatelessWidget {
  const GalleryPicker({super.key, required this.post, required this.off, required this.onChanged, this.size = 76, this.strip = false});

  final GalleryPost post;
  final Set<int> off;
  final ValueChanged<Set<int>> onChanged;

  /// Each tile's widest width; its height is a quarter more.
  final double size;

  /// One row, for the share card; otherwise a wrapping grid.
  final bool strip;

  static const _gap = 8.0;

  /// The narrowest a strip tile gets before the row scrolls instead.
  static const minStripTile = 52.0;

  /// A strip tile's width in [width]: every tile when they all fit at
  /// [minStripTile] or wider (up to [max]); otherwise whole tiles plus half of
  /// the next, so the cut tile at the edge shows there is more to scroll to.
  static double stripTileSize(double width, int count, double max) {
    if (count <= 0) return max;
    final fit = (width - (count - 1) * _gap) / count;
    if (fit >= minStripTile) return math.min(fit, max).floorToDouble();
    final whole = ((width - max / 2) / (max + _gap)).ceil().clamp(1, count);
    return math.max(minStripTile, (width - whole * _gap) / (whole + 0.5)).floorToDouble();
  }

  void _toggle(int index) {
    HapticFeedback.selectionClick();
    final next = {...off};
    if (!next.remove(index)) next.add(index);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (!box.maxWidth.isFinite) return _build(size);
      // A strip sizes its tiles to the card's width, so none is hidden past its
      // edge; a grid puts four to a row, filling the width.
      return _build(strip ? stripTileSize(box.maxWidth, post.items.length, size) : ((box.maxWidth - 3 * _gap) / 4).floorToDouble());
    },
  );

  Widget _build(double size) {
    final total = post.items.length;
    final picked = total - off.length;
    final tiles = [
      for (final item in post.items)
        _Tile(item: item, fallback: post.thumbnail, seed: post.title, size: size, on: !off.contains(item.index), onTap: () => _toggle(item.index)),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '$picked', style: Txt.label.copyWith(color: picked == 0 ? Tone.text3 : Tone.text)),
                    TextSpan(text: ' of $total picked'),
                  ],
                ),
                style: Txt.label,
              ),
            ),
            _AllButton(all: off.isEmpty, onTap: () => onChanged(off.isEmpty ? {for (final i in post.items) i.index} : <int>{})),
          ],
        ),
        const SizedBox(height: 10),
        if (strip)
          SizedBox(
            height: size * 1.25,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tiles.length,
              separatorBuilder: (_, _) => const SizedBox(width: _gap),
              itemBuilder: (_, i) => tiles[i],
            ),
          )
        else
          Wrap(spacing: _gap, runSpacing: _gap, children: tiles),
      ],
    );
  }
}

/// "Pick all" or "Clear", as a small pill.
class _AllButton extends StatelessWidget {
  const _AllButton({required this.all, required this.onTap});

  final bool all;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      // 48 dp tall to touch, 30 dp to see.
      child: Container(
        height: 48,
        alignment: Alignment.centerRight,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Tone.surface2, borderRadius: BorderRadius.circular(15), border: Border.all(color: Tone.hairline)),
          child: Text(all ? 'Clear' : 'Pick all', style: Txt.label.copyWith(color: Tone.text)),
        ),
      ),
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.item, required this.fallback, required this.seed, required this.size, required this.on, required this.onTap});

  final GalleryItem item;
  final String? fallback;
  final String seed;
  final double size;
  final bool on;
  final VoidCallback onTap;

  static const _quick = Duration(milliseconds: 160);

  @override
  Widget build(BuildContext context) {
    final height = (size * 1.25).roundToDouble();
    return Semantics(
      button: true,
      checked: on,
      label: '${item.isVideo ? 'Clip' : 'Photo'} ${item.index}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedScale(
          duration: _quick,
          curve: Curves.easeOut,
          scale: on ? 1 : 0.96,
          child: SizedBox(
            width: size,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedOpacity(
                  duration: _quick,
                  opacity: on ? 1 : 0.72,
                  child: MediaThumb(
                    seed: '$seed ${item.index}',
                    kind: MediaKind.image,
                    url: item.still ?? fallback,
                    width: size,
                    height: height,
                    radius: Corner.thumb,
                  ),
                ),
                // The ring sits on the picture's edge, so a ticked tile reads at a glance.
                IgnorePointer(
                  child: AnimatedContainer(
                    duration: _quick,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(Corner.thumb),
                      border: Border.all(color: on ? Tone.accent : Tone.hairline, width: on ? 2 : 1),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: AnimatedContainer(
                    duration: _quick,
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: on ? Tone.accent : const Color(0x8C000000),
                      border: Border.all(color: on ? Tone.accent : Tone.text, width: 1.5),
                    ),
                    child: on ? const Center(child: GlyphIcon(Glyph.check, size: 12, color: Tone.onAccent, stroke: 2.4)) : null,
                  ),
                ),
                // Its place in the post, with a play mark on a clip.
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(6)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.isVideo) ...[const GlyphIcon(Glyph.play, size: 10, color: Tone.text, stroke: 2), const SizedBox(width: 3)],
                        Text('${item.index}', style: Txt.dataSmall.copyWith(fontSize: 10.5, color: Tone.text, height: 1)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Save 3 photos", "Save 2 photos and a clip", "Save photo".
String galleryButtonLabel(GalleryPost post, Set<int> off) {
  final picked = post.items.where((i) => !off.contains(i.index));
  final photos = picked.where((i) => !i.isVideo).length;
  final clips = picked.length - photos;
  String count(int n, String one) => n == 1 ? (post.items.length == 1 ? one : 'a $one') : '$n ${one}s';
  if (photos + clips == 0) return 'Pick something to save';
  final parts = [if (photos > 0) count(photos, 'photo'), if (clips > 0) count(clips, 'clip')];
  return 'Save ${parts.join(' and ')}';
}
