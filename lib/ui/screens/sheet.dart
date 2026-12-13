import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../bridge/engine.dart';
import '../../core/brand.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/presets.dart';
import '../../core/qualities.dart';
import '../../core/theme.dart';
import '../../data/app_state.dart';
import '../fx.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../dot_art.dart';
import '../matrix.dart';
import '../gallery_picker.dart';
import '../widgets.dart';
import 'convert_sheet.dart';
import 'quality_picker.dart';

/// BoltTube's bottom sheet: surface1, rounded top, a hairline edge and a handle.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  barrierColor: Colors.black.withValues(alpha: 0.72),
  builder: (context) => _SheetFrame(child: builder(context)),
);

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Tone.surface1,
      borderRadius: BorderRadius.vertical(top: Radius.circular(Corner.sheet)),
      border: Border(top: BorderSide(color: Tone.hairline)),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 10),
        Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(color: Tone.control, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(height: 16),
        Flexible(child: child),
      ],
    ),
  );
}

/// [preloaded] skips the read when Home already looked the link up.
Future<void> showDownloadSheet(BuildContext context, AppState state, String url, {MediaInfo? preloaded}) =>
    showAppSheet<void>(context, (_) => DownloadSheet(state: state, url: url, preloaded: preloaded));

class DownloadSheet extends StatefulWidget {
  const DownloadSheet({
    super.key,
    required this.state,
    required this.url,
    this.preloaded,
    this.initialKind,
    this.showOptions = false,
    this.showAllFormats = false,
  });

  final AppState state;
  final String url;

  /// Info already read for this link: skips the network read.
  final MediaInfo? preloaded;
  final MediaKind? initialKind;
  final bool showOptions;
  final bool showAllFormats;

  @override
  State<DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<DownloadSheet> {
  MediaInfo? _info;
  EngineError? _error;
  MediaKind _kind = MediaKind.video;
  List<QualityOption> _video = [];
  List<QualityOption> _audio = [];
  QualityOption? _choice;
  String? _remembered;
  int _burst = 0;
  bool _starting = false;
  bool _details = false;
  late bool _more = widget.showOptions;
  late bool _allFormats = widget.showAllFormats;
  ConvertPreset? _preset;
  RangeValues? _clip;

  /// A post's files left out, by place (from 1); every one is picked to start.
  Set<int> _off = {};

  AppState get s => widget.state;

  int? _clipLength(MediaInfo info) => _clip == null ? info.durationSec : (_clip!.end - _clip!.start).round();

  String _summary(MediaInfo info) {
    final parts = <String>[
      if (_preset != null && _kind == MediaKind.video) 'For ${_preset!.group} ${_preset!.label}',
      if (_clip != null) 'Clip ${formatDuration(_clip!.start.round())}–${formatDuration(_clip!.end.round())}',
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    return _kind == MediaKind.video ? 'Keeps the original, whole video' : 'Keeps the whole song';
  }

  @override
  void initState() {
    super.initState();
    if (widget.preloaded != null) {
      _show(widget.preloaded!);
    } else {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _info = null;
      _error = null;
    });
    try {
      final info = await s.engine.fetchInfo(widget.url);
      if (mounted) setState(() => _show(info));
    } on EngineError catch (e) {
      if (mounted) setState(() => _error = e);
    } catch (e) {
      if (mounted) setState(() => _error = mapEngineError('$e'));
    }
  }

  void _show(MediaInfo info) {
    _info = info;
    final site = info.site.isNotEmpty ? info.site : siteOf(widget.url);
    _video = videoOptions(info.formats, info.durationSec);
    _audio = audioOptions(info.formats, info.durationSec);
    _kind = _video.isEmpty ? MediaKind.audio : widget.initialKind ?? s.rememberedKind(site);
    _remembered = s.settings.rememberPerSite ? s.settings.sitePrefs[site] : null;
    _pickFor(_kind);
  }

  void _pickFor(MediaKind kind) {
    final site = _info!.site.isNotEmpty ? _info!.site : siteOf(widget.url);
    _choice = pickDefault(kind == MediaKind.video ? _video : _audio, rememberedKey: s.rememberedKey(site, kind), defaultHeight: s.settings.defaultHeight);
  }

  Future<void> _start() async {
    final choice = _choice;
    if (choice == null || _starting) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _starting = true;
      _burst++;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final pause = Duration(milliseconds: reduceMotion(context) ? 0 : 380);
    try {
      await s.startDownload(_info!, choice, preset: _kind == MediaKind.video ? _preset : null, clipStart: _clip?.start.round(), clipEnd: _clip?.end.round());
      // Let the burst read before the sheet drops away.
      await Future<void>.delayed(pause);
      navigator.pop();
      messenger?.showSnackBar(SnackBar(content: Text('Saving “${_info!.title}”')));
    } on EngineError catch (e) {
      setState(() {
        _starting = false;
        _error = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = _error != null
        ? _ErrorView(error: _error!, details: _details, onDetails: () => setState(() => _details = !_details), onFix: _fix)
        : _info == null
        ? const _LoadingView()
        : _info!.gallery != null
        ? _galleryContent(context, _info!, _info!.gallery!)
        : _content(context);
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(duration: const Duration(milliseconds: 180), child: body),
    );
  }

  Future<void> _saveGallery() async {
    final post = _info!.gallery!;
    final picked = post.items.length - _off.length;
    if (picked == 0 || _starting) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _starting = true;
      _burst++;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final pause = Duration(milliseconds: reduceMotion(context) ? 0 : 380);
    try {
      await s.saveGallery(_info!, skip: _off);
      await Future<void>.delayed(pause);
      navigator.pop();
      messenger?.showSnackBar(SnackBar(content: Text(picked == 1 ? 'Saving “${_info!.title}”' : 'Saving $picked files')));
    } on EngineError catch (e) {
      setState(() {
        _starting = false;
        _error = e;
      });
    }
  }

  /// A post of photos: its files, each picked to start, and one Save button.
  Widget _galleryContent(BuildContext context, MediaInfo info, GalleryPost post) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final many = post.items.length > 1;
    return Column(
      key: const ValueKey('gallery'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MediaThumb(seed: info.title, kind: MediaKind.image, url: info.thumbnail, width: 58, height: 58, radius: Corner.thumb),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            info.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            joinFacts([if (info.uploader != null) info.uploader!, siteLabel(info.site)]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Txt.dataSmall.copyWith(height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (many) ...[const SizedBox(height: 14), GalleryPicker(post: post, off: _off, onChanged: (v) => setState(() => _off = v))],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottom),
          decoration: const BoxDecoration(
            color: Tone.surface1,
            border: Border(top: BorderSide(color: Tone.hairline)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ImpactBurst(
                trigger: _burst == 0 ? null : _burst,
                size: 200,
                child: PrimaryButton(
                  label: galleryButtonLabel(post, _off),
                  leading: AnimatedDownloadGlyph(active: _starting, size: 19, color: Tone.onPrimary),
                  onTap: _off.length == post.items.length || _starting ? null : _saveGallery,
                ),
              ),
              if (s.settings.wifiOnly) ...[const SizedBox(height: 8), const Text('Starts on Wi-Fi only. Change this in Settings.', style: Txt.caption)],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _fix(ErrorFix fix) async {
    switch (fix) {
      case ErrorFix.retry:
        await _load();
      case ErrorFix.updateEngine:
        setState(() => _error = null);
        try {
          await s.updateEngine();
        } catch (_) {}
        await _load();
      case ErrorFix.openStorage:
        await s.engine.openStorageSettings();
      case ErrorFix.supportedSites:
        await launchUrl(Uri.parse('https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md'), mode: LaunchMode.externalApplication);
      case ErrorFix.none:
        Navigator.of(context).pop();
    }
  }

  /// "2 more: 60 fps", naming only what really differs from the ruler.
  String _moreDetail(List<QualityOption> others) {
    String codec(QualityOption o) => o.detail.split(' · ').first;
    final codecs = {for (final o in others) codec(o)};
    final current = _choice == null ? null : codec(_choice!);
    final facts = [
      if (others.any((o) => o.label.endsWith('60'))) '60 fps',
      if (codecs.length > 1 || (current != null && codecs.any((c) => c != current))) 'other codecs',
    ];
    return facts.isEmpty ? '${others.length} more' : '${others.length} more: ${facts.join(' and ')}';
  }

  Widget _content(BuildContext context) {
    final info = _info!;
    final video = _kind == MediaKind.video;
    final meta = [
      if (info.uploader != null) info.uploader!,
      joinFacts([if (info.durationSec != null) formatDuration(info.durationSec), siteLabel(info.site)]),
    ].join('\n');
    final choice = _choice;
    final hasDuplicates = video && _video.length > {for (final o in _video) o.height}.length;
    final size = choice?.sizeBytes == null || _clip != null || (_preset != null && video) ? null : formatBytes(choice!.sizeBytes, approx: choice.approx);
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Column(
      key: const ValueKey('content'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MediaThumb(seed: info.title, kind: _kind, url: info.thumbnail, width: 104, height: 58, radius: Corner.thumb),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            info.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          // Who on one line, length and site on the next, so no line ends on "·".
                          for (final line in meta.split('\n'))
                            Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.dataSmall.copyWith(height: 1.4)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Segmented<MediaKind>(
                  items: [(MediaKind.video, 'Video', Glyph.film, _video.isNotEmpty), (MediaKind.audio, 'Audio', Glyph.music, true)],
                  value: _kind,
                  tints: const {MediaKind.video: Hue.video, MediaKind.audio: Hue.audio},
                  onChanged: (k) => setState(() {
                    _kind = k;
                    _pickFor(k);
                  }),
                ),
                const SizedBox(height: 20),
                if (video) ...[
                  QualityPicker(options: _video, selected: choice, lastUsed: _remembered, onChanged: (o) => setState(() => _choice = o)),
                  if (hasDuplicates) ...[
                    const SizedBox(height: 4),
                    // Only the streams the ruler does not already show.
                    Builder(
                      builder: (context) {
                        final onRuler = {for (final o in QualityPicker.notchesFor(_video, selected: choice, lastUsed: _remembered)) o.key};
                        final others = [
                          for (final o in _video)
                            if (!onRuler.contains(o.key)) o,
                        ];
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _Disclosure(
                              title: 'More formats',
                              detail: _moreDetail(others),
                              open: _allFormats,
                              onTap: () => setState(() => _allFormats = !_allFormats),
                            ),
                            if (_allFormats) ...[
                              const SizedBox(height: 8),
                              _OptionList(
                                options: others,
                                choice: choice,
                                remembered: _remembered,
                                onTap: (o) => setState(() => _choice = o),
                                colour: Hue.video,
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ] else
                  _OptionList(options: _audio, choice: choice, remembered: _remembered, onTap: (o) => setState(() => _choice = o), colour: Hue.audio),
                const SizedBox(height: 16),
                // The extras are always in view, on both tabs, so no summary row repeats them.
                const _OptionsLabel('Extras'),
                RowGroup(
                  children: [
                    if (video)
                      SwitchRow(
                        title: 'Subtitles',
                        detail: 'Embed when the site has them',
                        value: s.settings.subtitles,
                        onChanged: (v) => setState(() => s.updateSettings((x) => x.subtitles = v)),
                      ),
                    if (info.site == 'youtube')
                      SwitchRow(
                        title: 'Skip sponsors',
                        detail: 'Cuts sponsor segments (SponsorBlock)',
                        value: s.settings.sponsorBlock,
                        onChanged: (v) => setState(() => s.updateSettings((x) => x.sponsorBlock = v)),
                      ),
                    SwitchRow(
                      title: 'Cover art and details',
                      detail: 'Adds the picture and title to the file',
                      value: s.settings.embedThumbnail,
                      onChanged: (v) => setState(() => s.updateSettings((x) => x.embedThumbnail = v)),
                    ),
                  ],
                ),
                // Converting and clipping change the file itself, so they stay folded
                // behind one row, the same row on both tabs.
                if (video || (info.durationSec ?? 0) >= 10) ...[
                  const SizedBox(height: 12),
                  _Disclosure(
                    title: video ? 'Convert or cut a clip' : 'Cut a clip',
                    detail: _summary(info),
                    open: _more,
                    onTap: () => setState(() => _more = !_more),
                  ),
                ],
                if (_more) ...[
                  const SizedBox(height: 12),
                  if (video) ...[
                    const _OptionsLabel('Convert for'),
                    PresetList(
                      selected: _preset?.id,
                      allowNone: true,
                      durationSec: _clipLength(info),
                      onChanged: (p) => setState(() => _preset = p.id.isEmpty ? null : p),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if ((info.durationSec ?? 0) >= 10) ...[
                    const _OptionsLabel('Cut a clip'),
                    _ClipPicker(duration: info.durationSec!, value: _clip, onChanged: (v) => setState(() => _clip = v)),
                  ],
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        // Pinned: always visible however long the options get.
        Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottom),
          decoration: const BoxDecoration(
            color: Tone.surface1,
            border: Border(top: BorderSide(color: Tone.hairline)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ImpactBurst(
                trigger: _burst == 0 ? null : _burst,
                size: 200,
                child: PrimaryButton(
                  label: _preset != null && video ? 'Download for ${_preset!.label}' : 'Download',
                  detail: size,
                  leading: AnimatedDownloadGlyph(active: _starting, size: 19, color: Tone.onPrimary),
                  onTap: choice == null || _starting ? null : _start,
                ),
              ),
              if (s.settings.wifiOnly) ...[const SizedBox(height: 8), const Text('Starts on Wi-Fi only. Change this in Settings.', style: Txt.caption)],
            ],
          ),
        ),
      ],
    );
  }
}

class _OptionList extends StatelessWidget {
  const _OptionList({required this.options, required this.choice, required this.remembered, required this.onTap, required this.colour});

  final List<QualityOption> options;
  final QualityOption? choice;
  final String? remembered;
  final ValueChanged<QualityOption> onTap;

  /// The media colour the selected radio takes.
  final Color colour;

  @override
  Widget build(BuildContext context) => RowGroup(
    children: [
      for (final o in options) _OptionRow(option: o, selected: o.key == choice?.key, lastUsed: o.key == remembered, onTap: () => onTap(o), colour: colour),
    ],
  );
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({required this.option, required this.selected, required this.lastUsed, required this.onTap, required this.colour});

  final QualityOption option;
  final bool selected;
  final bool lastUsed;
  final VoidCallback onTap;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final o = option;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: InkWell(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          color: selected ? Tone.surface3 : const Color(0x00212126),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(o.label, style: Txt.rowTitle.copyWith(fontWeight: selected ? FontWeight.w600 : FontWeight.w500)),
                    const SizedBox(height: 2),
                    Text(lastUsed ? '${o.detail} · last used' : o.detail, style: Txt.dataSmall),
                  ],
                ),
              ),
              Text(
                o.sizeBytes == null ? 'size ?' : formatBytes(o.sizeBytes, approx: o.approx),
                style: Txt.data.copyWith(color: selected ? Tone.text : Tone.text2),
              ),
              const SizedBox(width: 14),
              RadioDot(on: selected, color: colour),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row that opens or closes a section below it.
class _Disclosure extends StatelessWidget {
  const _Disclosure({required this.title, required this.detail, required this.open, required this.onTap});

  final String title;
  final String detail;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    child: Material(
      color: Tone.surface2,
      borderRadius: BorderRadius.circular(Corner.field),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Txt.rowTitle),
                    const SizedBox(height: 2),
                    Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.caption),
                  ],
                ),
              ),
              AnimatedRotation(
                turns: open ? 0.25 : 0,
                duration: const Duration(milliseconds: 180),
                child: const Icon(Icons.chevron_right_rounded, color: Tone.text3),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('loading'),
    padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            // The thumbnail's place, scanned while the link is read. Neutral:
            // reading is not saving yet.
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(Corner.thumb)),
              child: ColoredBox(
                color: Tone.surface2,
                child: SizedBox(width: 104, height: 58, child: MatrixScan(height: 58, rows: 6, neutral: true)),
              ),
            ),
            const SizedBox(width: 14),
            // Where the title will appear.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Reading the link', style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  const Text('Finding every size it comes in', style: Txt.caption),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const Skeleton(height: 48, radius: Corner.field),
        const SizedBox(height: 28),
        // Where the quality ruler will be: a dot field being scanned.
        const MatrixScan(height: 52, rows: 5, neutral: true),
        const SizedBox(height: 24),
        // The size card, then the Download button: the same blocks the sheet
        // will show, so nothing jumps when the sizes arrive.
        const Skeleton(height: 96, radius: Corner.card),
        const SizedBox(height: 24),
        const Skeleton(height: 52, radius: Corner.field),
      ],
    ),
  );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.details, required this.onDetails, required this.onFix});

  final EngineError error;
  final bool details;
  final VoidCallback onDetails;
  final ValueChanged<ErrorFix> onFix;

  String get _fixLabel => switch (error.fix) {
    ErrorFix.retry => 'Try again',
    ErrorFix.updateEngine => 'Update engine and retry',
    ErrorFix.openStorage => 'Open storage settings',
    ErrorFix.supportedSites => 'See supported sites',
    ErrorFix.none => 'Close',
  };

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('error'),
    // The same 24 dp plus the system inset as the Download button, and a little
    // more under open details, so the box never sits on the gesture bar.
    padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + MediaQuery.paddingOf(context).bottom + (details ? 8 : 0)),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: DotArt(DotScene.scatter, width: 168, field: false)),
        const SizedBox(height: 14),
        Text(error.message, textAlign: TextAlign.center, style: Txt.heading.copyWith(fontSize: 17)),
        const SizedBox(height: 6),
        Text(_hint, textAlign: TextAlign.center, style: Txt.body),
        const SizedBox(height: 20),
        // A plain dismiss is never styled as the main action.
        if (error.fix == ErrorFix.none)
          SecondaryButton(label: _fixLabel, onTap: () => onFix(error.fix))
        else
          PrimaryButton(label: _fixLabel, onTap: () => onFix(error.fix)),
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            onPressed: onDetails,
            style: TextButton.styleFrom(foregroundColor: Tone.text2, minimumSize: const Size(48, 44)),
            child: Text(details ? 'Hide details' : 'Details'),
          ),
        ),
        if (details)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 4),
            decoration: BoxDecoration(
              color: Tone.page,
              borderRadius: BorderRadius.circular(Corner.field),
              border: Border.all(color: Tone.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(error.detail, style: Txt.dataSmall.copyWith(height: 1.5, color: Tone.text2)),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Clipboard.setData(ClipboardData(text: error.detail)),
                    style: TextButton.styleFrom(foregroundColor: Tone.text),
                    child: const Text('Copy details'),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  String get _hint => switch (error.code) {
    ErrorCode.botCheck => 'Try again in a few minutes, or switch between Wi-Fi and mobile data.',
    ErrorCode.siteChanged => 'A newer engine usually fixes this.',
    ErrorCode.network => 'Check your connection and try again.',
    ErrorCode.loginRequired => 'Public posts work. Private ones need a signed-in account.',
    ErrorCode.unsupported => 'yt-dlp keeps a list of the sites it can read.',
    ErrorCode.noSpace => 'Free some space, then try again.',
    ErrorCode.drm => '$appName never removes copy protection.',
    ErrorCode.unavailable => 'Check the link in the app it came from.',
    ErrorCode.unknown => 'Tap Details to see what the engine said.',
  };
}

class _OptionsLabel extends StatelessWidget {
  const _OptionsLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(text.toUpperCase(), style: Txt.tag),
  );
}

/// Start and end handles over the video's length. Null means the whole thing.
class _ClipPicker extends StatelessWidget {
  const _ClipPicker({required this.duration, required this.value, required this.onChanged});

  final int duration;
  final RangeValues? value;
  final ValueChanged<RangeValues?> onChanged;

  @override
  Widget build(BuildContext context) {
    final v = value ?? RangeValues(0, duration.toDouble());
    final whole = value == null;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      decoration: BoxDecoration(color: Tone.surface2, borderRadius: BorderRadius.circular(Corner.field)),
      child: Column(
        children: [
          Row(
            children: [
              Text(formatDuration(v.start.round()), style: Txt.data.copyWith(color: Tone.text)),
              Expanded(
                child: Text(
                  whole ? 'Whole video' : '${formatDuration((v.end - v.start).round())} clip',
                  textAlign: TextAlign.center,
                  style: Txt.caption.copyWith(color: whole ? Tone.text3 : Tone.text),
                ),
              ),
              Text(formatDuration(v.end.round()), style: Txt.data.copyWith(color: Tone.text)),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              // Off-white like the player's seek bar: lilac belongs to saving.
              activeTrackColor: Tone.text,
              inactiveTrackColor: Tone.track,
              thumbColor: Tone.text,
              overlayColor: const Color(0x22F3F2F6),
              rangeThumbShape: const RoundRangeSliderThumbShape(enabledThumbRadius: 9),
            ),
            child: RangeSlider(
              values: v,
              max: duration.toDouble(),
              divisions: duration.clamp(1, 600),
              onChanged: (r) {
                if (r.end - r.start < 1) return;
                onChanged(r.start <= 0 && r.end >= duration ? null : r);
              },
            ),
          ),
          if (!whole)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => onChanged(null),
                style: TextButton.styleFrom(foregroundColor: Tone.text),
                child: const Text('Use the whole video'),
              ),
            ),
        ],
      ),
    );
  }
}
