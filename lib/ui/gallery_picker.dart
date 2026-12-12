import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../bridge/engine.dart';
import '../core/tokens.dart';
import 'glyphs.dart';
import 'widgets.dart';

/// The files of a post, every one ticked to start: a tap leaves one out.
/// [off] holds the left-out items' places in the post (from 1).
class GalleryPicker extends StatelessWidget {
  const GalleryPicker({super.key, required this.post, required this.off, required this.onChanged, this.size = 76, this.strip = false});

  final GalleryPost post;
  final Set<int> off;
  final ValueChanged<Set<int>> onChanged;

  /// Each tile's side.
  final double size;

  /// One scrolling row, for the share card; otherwise a wrapping grid.
  final bool strip;

  void _toggle(int index) {
    HapticFeedback.selectionClick();
    final next = {...off};
    if (!next.remove(index)) next.add(index);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) => strip
      ? _build(size)
      : LayoutBuilder(
          // Four to a row, filling the width.
          builder: (context, box) => _build(box.maxWidth.isFinite ? ((box.maxWidth - 3 * 8) / 4).floorToDouble() : size),
        );

  Widget _build(double size) {
    final picked = post.items.length - off.length;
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
              child: Text('$picked of ${post.items.length} picked', style: Txt.dataSmall.copyWith(color: Tone.text2)),
            ),
            TextButton(
              onPressed: () => onChanged(off.isEmpty ? {for (final i in post.items) i.index} : <int>{}),
              child: Text(off.isEmpty ? 'Clear' : 'Pick all', style: Txt.label.copyWith(color: Tone.text)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (strip)
          SizedBox(
            height: size,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tiles.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => tiles[i],
            ),
          )
        else
          Wrap(spacing: 8, runSpacing: 8, children: tiles),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.item, required this.fallback, required this.seed, required this.size, required this.on, required this.onTap});

  final GalleryItem item;
  final String? fallback;
  final String seed;
  final double size;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      checked: on,
      label: '${item.isVideo ? 'Clip' : 'Photo'} ${item.index}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity: on ? 1 : 0.35,
                child: MediaThumb(
                  seed: '$seed ${item.index}',
                  kind: MediaKind.image,
                  url: item.isVideo ? fallback : item.url,
                  width: size,
                  height: size,
                  radius: Corner.thumb,
                ),
              ),
              if (item.isVideo) const Center(child: GlyphIcon(Glyph.play, size: 18, color: Tone.text)),
              Positioned(
                top: 5,
                right: 5,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? Tone.primary : const Color(0x99000000),
                    border: Border.all(color: on ? Tone.primary : Tone.text2, width: 1.5),
                  ),
                  child: on ? const Center(child: GlyphIcon(Glyph.check, size: 12, color: Tone.onPrimary, stroke: 2.4)) : null,
                ),
              ),
            ],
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
