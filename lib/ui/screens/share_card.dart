import 'dart:async';

import 'package:flutter/material.dart';

import '../../bridge/engine.dart';
import '../../core/brand.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/qualities.dart';
import '../../core/theme.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../gallery_picker.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../dot_art.dart';
import '../matrix.dart';
import '../widgets.dart';

/// The card that opens over the app a link was shared from: Best quality,
/// Audio only, or Choose for the full sheet. Best and Audio queue the download
/// and close at once; it carries on in the background service.
///
/// The button used last on the link's site is the filled one.
class ShareCard extends StatefulWidget {
  const ShareCard({super.key, required this.state, required this.url, required this.onClose, required this.onChoose, this.preloaded});

  final AppState state;

  /// The link found in the shared text, or null when there was none.
  final String? url;
  final VoidCallback onClose;

  /// Opens the app's download sheet for the link.
  final ValueChanged<String> onChoose;

  /// For previews: the link already read.
  final MediaInfo? preloaded;

  @override
  State<ShareCard> createState() => _ShareCardState();
}

class _ShareCardState extends State<ShareCard> {
  late MediaInfo? _info = widget.preloaded;
  EngineError? _error;
  ShareChoice? _starting;

  /// A post's files left out, by place (from 1).
  Set<int> _off = {};

  AppState get s => widget.state;
  String get _site => siteOf(widget.url ?? '');

  @override
  void initState() {
    super.initState();
    final url = widget.url;
    if (url != null && isPlaylistUrl(url)) {
      // A playlist opens in the app, where every video is listed to pick from.
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onChoose(url));
      return;
    }
    if (url != null && _info == null) unawaited(_read());
  }

  Future<void> _read() async {
    setState(() => _error = null);
    try {
      final info = await s.engine.fetchInfo(widget.url!);
      if (mounted) setState(() => _info = info);
    } on EngineError catch (e) {
      if (mounted) setState(() => _error = e);
    } catch (e) {
      if (mounted) setState(() => _error = mapEngineError('$e'));
    }
  }

  QualityOption? get _best {
    final info = _info;
    if (info == null) return null;
    final video = videoOptions(info.formats, info.durationSec);
    return video.isNotEmpty ? video.first : _audio;
  }

  QualityOption? get _audio {
    final info = _info;
    if (info == null) return null;
    final audio = audioOptions(info.formats, info.durationSec);
    return audio.where((o) => o.key == s.settings.audioKey).firstOrNull ?? audio.firstOrNull;
  }

  Future<void> _start(ShareChoice choice) async {
    final info = _info, url = widget.url;
    if (url == null) return;
    if (info?.gallery == null) s.rememberShareChoice(_site, choice);
    if (choice == ShareChoice.choose || info == null) {
      widget.onChoose(url);
      return;
    }
    if (info.gallery != null) {
      setState(() => _starting = choice);
      try {
        await s.saveGallery(info, skip: _off, fromShareCard: true);
        widget.onClose();
      } on EngineError catch (e) {
        if (mounted) {
          setState(() {
            _error = e;
            _starting = null;
          });
        }
      }
      return;
    }
    final option = choice == ShareChoice.audio ? _audio : _best;
    if (option == null) {
      widget.onChoose(url);
      return;
    }
    setState(() => _starting = choice);
    try {
      await s.startDownload(info, option, fromShareCard: true);
      widget.onClose();
    } on EngineError catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _starting = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Stack(
      children: [
        // The app behind stays visible under a light scrim; a tap on it closes the card.
        Positioned.fill(
          child: GestureDetector(
            onTap: widget.onClose,
            child: const ColoredBox(color: Color(0x8C000000)),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            // 24 dp plus the gesture inset under the card, like the download sheet.
            padding: EdgeInsets.fromLTRB(10, 0, 10, 24 + bottom),
            child: Material(
              color: Tone.surface1,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Corner.sheet),
                side: const BorderSide(color: Tone.hairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 6, 16),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.bottomCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const MatrixMark(size: 22),
                          const SizedBox(width: 10),
                          Expanded(child: Text('Save with $appName', style: Txt.heading)),
                          IconButton(
                            tooltip: 'Close',
                            onPressed: widget.onClose,
                            icon: const GlyphIcon(Glyph.close, size: 16, color: Tone.text2),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Padding(padding: const EdgeInsets.only(right: 10), child: _body()),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body() {
    final url = widget.url;
    if (url == null) {
      return _Problem(
        title: 'No link in what you shared',
        body: 'Share a video or song page, or copy its link and paste it in $appName.',
        primary: ('Close', widget.onClose),
        pose: DotState.looking,
      );
    }
    final error = _error;
    if (error != null) {
      // Trying again only helps when the network failed; a private or removed
      // video stays that way, so that card offers Close instead.
      final retry = error.code == ErrorCode.network;
      return _Problem(
        title: error.message,
        body: retry ? 'Check your connection, then try again.' : 'Open it in $appName to see the details and try another way.',
        primary: ('Open in $appName', () => widget.onChoose(url)),
        secondary: retry ? ('Try again', _read) : ('Close', widget.onClose),
      );
    }
    final info = _info;
    final last = s.shareChoiceFor(_site);
    // The first time on a site, Best is the filled button.
    final lead = last ?? ShareChoice.best;
    final best = _best, audio = _audio;
    String? detail(QualityOption? o) => o == null ? null : [o.label, if (o.sizeBytes != null) formatBytes(o.sizeBytes, approx: o.approx)].join(' · ');
    final busy = _starting != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            info == null
                ? const ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(Corner.thumb)),
                    child: ColoredBox(
                      color: Tone.surface2,
                      child: SizedBox(width: 88, height: 50, child: MatrixScan(height: 50, rows: 5, neutral: true)),
                    ),
                  )
                : MediaThumb(seed: info.title, kind: MediaKind.video, url: info.thumbnail, width: 88, height: 50, radius: Corner.thumb),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info?.title ?? 'Reading the link',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600, color: info == null ? Tone.text2 : Tone.text),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    joinFacts([siteLabel(_site), if (info?.durationSec != null) formatDuration(info!.durationSec)]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.dataSmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (info?.gallery case final post?) ...[
          if (post.items.length > 1) ...[
            GalleryPicker(post: post, off: _off, strip: true, size: 72, onChanged: (v) => setState(() => _off = v)),
            const SizedBox(height: 10),
          ],
          // One plain button, the download sheet's: a post has no size to wait for,
          // so the tall Best and Audio tile only showed an empty bar here.
          PrimaryButton(
            label: galleryButtonLabel(post, _off),
            leading: AnimatedDownloadGlyph(active: _starting == ShareChoice.best, size: 19, color: Tone.onPrimary),
            onTap: busy || _off.length == post.items.length ? null : () => _start(ShareChoice.best),
          ),
        ] else
          Row(
            children: [
              Expanded(
                child: _ChoiceTile(
                  filled: lead == ShareChoice.best,
                  glyph: Glyph.film,
                  label: 'Best quality',
                  detail: detail(best),
                  busy: _starting == ShareChoice.best,
                  onTap: info == null || busy ? null : () => _start(ShareChoice.best),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ChoiceTile(
                  filled: lead == ShareChoice.audio,
                  glyph: Glyph.music,
                  label: 'Audio only',
                  detail: detail(audio),
                  busy: _starting == ShareChoice.audio,
                  onTap: info == null || busy ? null : () => _start(ShareChoice.audio),
                ),
              ),
            ],
          ),
        if (info?.gallery == null) ...[
          const SizedBox(height: 10),
          _ChooseRow(filled: lead == ShareChoice.choose, onTap: busy ? null : () => _start(ShareChoice.choose)),
        ],
        if (last != null && info?.gallery == null) ...[
          const SizedBox(height: 10),
          Text('The filled button is your last pick on ${siteLabel(_site)}', textAlign: TextAlign.center, style: Txt.caption),
        ],
      ],
    );
  }
}

/// Best or Audio: a glyph, the label and the size it will save, in mono.
/// The filled one is solid off-white with black text, the primary-button look.
class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({required this.filled, required this.glyph, required this.label, required this.detail, required this.busy, required this.onTap});

  final bool filled;
  final Glyph glyph;
  final String label;
  final String? detail;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final waiting = onTap == null && !busy;
    // While the link is read the lead tile is a dark tile with an off-white
    // ring, never a half-faded white one; it fills once the link is ready.
    final solid = filled && !waiting;
    final fg = solid ? Tone.onPrimary : Tone.text;
    final sub = solid ? const Color(0xFF3A3842) : Tone.text2;
    // The other tiles dim while the link is read, so they do not look ready to tap.
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: waiting && !filled ? 0.5 : 1,
      child: _tile(context, fg, sub, solid: solid, ring: filled && waiting),
    );
  }

  Widget _tile(BuildContext context, Color fg, Color sub, {required bool solid, required bool ring}) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: detail == null ? label : '$label, $detail',
      excludeSemantics: true,
      child: Material(
        color: solid
            ? Tone.primary
            : ring
            ? Tone.surface3
            : Tone.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Corner.field),
          side: solid
              ? BorderSide.none
              : ring
              ? const BorderSide(color: Tone.text, width: 2)
              : const BorderSide(color: Tone.control),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // On the filled tile the glyph is black too, so it never sits
                // as a coloured mark on white.
                // Off-white on an open tile: lilac would read as saving before anything saves.
                GlyphIcon(glyph, size: 18, color: solid ? Tone.onPrimary : Tone.text, stroke: 2),
                const SizedBox(height: 10),
                Text(label, style: Txt.button.copyWith(color: fg)),
                const SizedBox(height: 3),
                ConstrainedBox(
                  // Grows with the text size; holds its place while the size loads.
                  constraints: BoxConstraints(minHeight: MediaQuery.textScalerOf(context).scale(16)),
                  child: busy
                      ? const Align(
                          alignment: Alignment.centerLeft,
                          child: SizedBox(width: 60, child: MatrixScan(height: 6, rows: 1, neutral: true)),
                        )
                      : detail == null
                      ? const Align(alignment: Alignment.centerLeft, child: Skeleton(height: 9, width: 72, radius: 3))
                      : Text(
                          detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Txt.dataSmall.copyWith(color: sub, fontSize: 12),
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

/// "Choose quality and format": the full download sheet in the app.
class _ChooseRow extends StatelessWidget {
  const _ChooseRow({required this.filled, required this.onTap});

  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: filled ? Tone.primary : Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Corner.field),
      side: filled ? BorderSide.none : const BorderSide(color: Tone.control),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            const SizedBox(width: 14),
            Icon(Icons.tune_rounded, size: 18, color: filled ? Tone.onPrimary : Tone.text2),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Choose quality and format',
                  style: Txt.button.copyWith(color: filled ? Tone.onPrimary : Tone.text, fontWeight: FontWeight.w500),
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: filled ? Tone.onPrimary : Tone.text3),
            const SizedBox(width: 8),
          ],
        ),
      ),
    ),
  );
}

/// No link or a link that could not be read: a state badge, one line, two actions.
class _Problem extends StatelessWidget {
  const _Problem({required this.title, required this.body, required this.primary, this.secondary, this.pose = DotState.failed});

  final DotState pose;

  final String title;
  final String body;
  final (String, VoidCallback) primary;
  final (String, VoidCallback)? secondary;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          DotBadge(state: pose, size: 52),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(body, style: Txt.caption.copyWith(color: Tone.text2)),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          if (secondary != null) ...[
            Expanded(
              child: SecondaryButton(label: secondary!.$1, onTap: secondary!.$2),
            ),
            const SizedBox(width: 10),
          ],
          // A lone Close is a dismiss, never styled as the main action.
          Expanded(
            child: secondary == null ? SecondaryButton(label: primary.$1, onTap: primary.$2) : PrimaryButton(label: primary.$1, height: 48, onTap: primary.$2),
          ),
        ],
      ),
    ],
  );
}
