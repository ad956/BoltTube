import 'dart:async';

import 'dart:math' show max, min;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../bridge/engine.dart';
import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/share_ready.dart';
import '../../core/theme.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../dot_art.dart';
import '../fx.dart';
import '../matrix.dart';
import '../widgets.dart';
import 'convert_sheet.dart';
import 'player.dart';
import 'sheet.dart';

/// Everything saved, as a dense searchable list. A row plays on tap; its menu
/// holds play, share, convert and delete. Long-press picks several.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.state, this.onAdd, this.initialQuery = '', this.initialGroup = LibraryGroup.date});

  final AppState state;
  final VoidCallback? onAdd;

  /// For previews: a search already typed.
  final String initialQuery;

  /// For previews: the grouping chip already picked.
  final LibraryGroup initialGroup;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

enum _Filter { all, video, audio, photos }

/// How the rows are grouped. [ready] also hides files that need converting.
enum LibraryGroup { date, site, channel, ready }

class _LibraryScreenState extends State<LibraryScreen> {
  late final _query = TextEditingController(text: widget.initialQuery);
  _Filter _filter = _Filter.all;
  late LibraryGroup _by = widget.initialGroup;
  final _selected = <String>{};

  AppState get s => widget.state;

  static const _gridKey = 'library.grid';

  /// Big pictures two to a row, or the list; kept between visits.
  late bool _grid = s.prefs.getBool(_gridKey) ?? false;

  void _setGrid(bool grid) {
    setState(() => _grid = grid);
    unawaited(s.prefs.setBool(_gridKey, grid));
  }

  /// The file a tapped "saved" notification asked for, marked for a moment.
  String? _focus;
  Timer? _focusTimer;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    s.focusSaved.addListener(_onFocus);
    if (s.focusSaved.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => _onFocus());
  }

  void _onFocus() {
    final id = s.focusSaved.value;
    if (id == null || !mounted) return;
    final r = s.records.where((r) => r.id == id).firstOrNull;
    setState(() {
      _focus = id;
      _selected.clear();
      // Never let a filter, a search or the Ready to post group hide it.
      if (r != null) {
        final kind = switch (_filter) {
          _Filter.video => MediaKind.video,
          _Filter.audio => MediaKind.audio,
          _Filter.photos => MediaKind.image,
          _Filter.all => null,
        };
        if (kind != null && r.kind != kind) _filter = _Filter.all;
        if (!_matches(r)) _query.clear();
        if (!_inGroup(r)) _by = LibraryGroup.date;
      }
    });
    // The newest file sits at the top.
    if (_scroll.hasClients && _scroll.offset > 0) unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic));
    _focusTimer?.cancel();
    // Long enough for a file the app is still catching up on to arrive and be marked.
    _focusTimer = Timer(const Duration(seconds: 8), () {
      if (s.focusSaved.value == id) s.focusSaved.value = null;
      if (mounted) setState(() => _focus = null);
    });
  }

  @override
  void dispose() {
    s.focusSaved.removeListener(_onFocus);
    _focusTimer?.cancel();
    _scroll.dispose();
    _query.dispose();
    super.dispose();
  }

  bool _matches(DownloadRecord r) {
    final q = _query.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    // Search runs over every group's rows, so it finds a channel or site by name too.
    return r.title.toLowerCase().contains(q) ||
        (r.uploader?.toLowerCase().contains(q) ?? false) ||
        r.site.contains(q) ||
        siteLabel(r.site).toLowerCase().contains(q);
  }

  bool _inGroup(DownloadRecord r) => _by != LibraryGroup.ready || postTargets(r).isNotEmpty;

  int _count(MediaKind? kind) => s.saved.where((r) => (kind == null || r.kind == kind) && _inGroup(r) && _matches(r)).length;

  List<DownloadRecord> _visible() => s.saved.where((r) {
    if (_filter == _Filter.video && r.kind != MediaKind.video) return false;
    if (_filter == _Filter.audio && r.kind != MediaKind.audio) return false;
    if (_filter == _Filter.photos && r.kind != MediaKind.image) return false;
    return _inGroup(r) && _matches(r);
  }).toList();

  Future<void> _delete(List<DownloadRecord> items) async {
    final ok = await showAppSheet<bool>(context, (context) => _DeleteConfirm(count: items.length));
    if (ok != true) return;
    final failed = await s.deleteSaved(items);
    setState(_selected.clear);
    if (failed > 0 && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$failed ${failed == 1 ? 'file' : 'files'} could not be deleted. Try from your gallery.')));
    }
  }

  void _toggle(DownloadRecord r) => setState(() {
    if (!_selected.remove(r.id)) _selected.add(r.id);
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (context, _) {
      final all = s.saved;
      final visible = _visible();
      final selecting = _selected.isNotEmpty;
      final chosen = all.where((r) => _selected.contains(r.id)).toList();
      final missing = all.where((r) => r.missing).length;
      return PopScope(
        canPop: !selecting,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(_selected.clear);
        },
        child: ColoredBox(
          color: Tone.page,
          child: SafeArea(
            bottom: false,
            child: RefreshIndicator(
              color: Tone.text,
              backgroundColor: Tone.surface2,
              onRefresh: s.refreshFiles,
              child: CustomScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: selecting
                        ? _SelectionBar(
                            count: _selected.length,
                            onDone: () => setState(_selected.clear),
                            onShare: () => s.engine.shareFiles([
                              for (final r in chosen)
                                if (r.mediaUri != null && !r.missing) r.mediaUri!,
                            ]),
                            onDelete: () => _delete(chosen),
                          )
                        : const PageHead('Library'),
                  ),
                  // While the first check runs, the totals row holds its place
                  // with unlit pixels, so nothing shifts when the counts land.
                  if (!selecting && (all.isNotEmpty || s.checkingFiles))
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                      sliver: SliverToBoxAdapter(child: all.isEmpty ? const _TotalsPlaceholder() : _Totals(state: s)),
                    ),
                  // Kept while the first check runs, so the header does not jump when rows arrive.
                  if (all.isNotEmpty || s.checkingFiles) ...[
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      sliver: SliverToBoxAdapter(
                        child: _SearchField(controller: _query, onChanged: () => setState(() {})),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                      sliver: SliverToBoxAdapter(
                        child: Segmented<_Filter>(
                          // Counts follow the search, so a miss reads 0 everywhere; none while loading.
                          items: [
                            (_Filter.all, all.isEmpty ? 'All' : 'All  ${_count(null)}', null, true),
                            (_Filter.video, all.isEmpty ? 'Video' : 'Video  ${_count(MediaKind.video)}', Glyph.film, true),
                            (_Filter.audio, all.isEmpty ? 'Audio' : 'Audio  ${_count(MediaKind.audio)}', Glyph.music, true),
                            // Only once there are photos, so the tab never sits empty.
                            if (all.any((r) => r.kind == MediaKind.image)) (_Filter.photos, 'Photos  ${_count(MediaKind.image)}', Glyph.photo, true),
                          ],
                          value: _filter,
                          tints: const {_Filter.video: Hue.video, _Filter.audio: Hue.audio, _Filter.photos: Hue.converted},
                          onChanged: (f) => setState(() => _filter = f),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: _ViewBar(group: _by, onGroup: (g) => setState(() => _by = g), grid: _grid, onGrid: _setGrid),
                    ),
                    if (_by == LibraryGroup.ready && all.isNotEmpty)
                      const SliverPadding(
                        padding: EdgeInsets.fromLTRB(20, 2, 20, 0),
                        sliver: SliverToBoxAdapter(child: Text('Videos WhatsApp and Instagram take as they are, with no converting.', style: Txt.caption)),
                      ),
                  ],
                  // Checking that files still exist: a dot line under the filters.
                  if (s.checkingFiles && all.isNotEmpty)
                    const SliverPadding(
                      padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
                      sliver: SliverToBoxAdapter(
                        child: Row(
                          children: [
                            Expanded(child: MatrixScan(height: 4, rows: 1, neutral: true)),
                            SizedBox(width: 10),
                            Text('Checking your files', style: Txt.caption),
                          ],
                        ),
                      ),
                    )
                  else if (missing > 0 && _query.text.isEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      sliver: SliverToBoxAdapter(
                        child: _MissingNote(count: missing, onClear: () => all.where((r) => r.missing).toList().forEach(s.removeRecord)),
                      ),
                    ),
                  if (all.isEmpty && s.checkingFiles)
                    SliverList.list(children: [const SizedBox(height: 14), for (var i = 0; i < 12; i++) const _SkeletonRow()])
                  else if (all.isEmpty)
                    // The same props art and tips as Home's empty state.
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 64, 24, 0),
                        child: Column(
                          children: [
                            const DotArt(DotScene.shelf, width: 300),
                            const SizedBox(height: 22),
                            Text('Your library is empty', style: Txt.heading.copyWith(fontSize: 19)),
                            const SizedBox(height: 6),
                            const Text('Everything you save lands here, and in your gallery and music apps too.', textAlign: TextAlign.center, style: Txt.body),
                            if (widget.onAdd != null) ...[
                              const SizedBox(height: 20),
                              PrimaryButton(
                                label: 'Paste a link',
                                height: 48,
                                leading: const GlyphIcon(Glyph.download, size: 18, color: Tone.onPrimary, stroke: 2.2),
                                onTap: widget.onAdd,
                              ),
                            ],
                            const SizedBox(height: 26),
                            const _Tip(glyph: Glyph.film, colour: Hue.video, text: 'Videos show here and in your gallery'),
                            const SizedBox(height: 12),
                            const _Tip(glyph: Glyph.music, colour: Hue.audio, text: 'Songs show here and in your music app'),
                            const SizedBox(height: 12),
                            const _Tip(icon: Icons.ios_share_rounded, colour: Tone.text, text: 'Share from any app and pick $appName'),
                          ],
                        ),
                      ),
                    )
                  else if (visible.isEmpty && _by == LibraryGroup.ready && _query.text.trim().isEmpty)
                    SliverToBoxAdapter(
                      child: _ReadyEmpty(
                        audioOnly: _filter == _Filter.audio,
                        videos: all.where((r) => r.kind == MediaKind.video && !r.missing).length,
                        onConvert: () => showPickVideoSheet(context, s),
                        onShowAll: () => setState(() {
                          _by = LibraryGroup.date;
                          _filter = _Filter.all;
                        }),
                      ),
                    )
                  else if (visible.isEmpty)
                    SliverToBoxAdapter(
                      child: _NoMatch(
                        query: _query.text.trim(),
                        filter: _filter,
                        onClear: () => setState(() {
                          _query.clear();
                          _filter = _Filter.all;
                        }),
                      ),
                    )
                  else
                    ..._grouped(visible, selecting),
                  if (visible.isNotEmpty && !selecting)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
                        child: Text('Long-press to pick several.', style: Txt.caption),
                      ),
                    ),
                  // The floating bar's height is the body's bottom padding.
                  SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 16)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  /// Rows under "Today", "Yesterday", "This week" and "Earlier", by calendar
  /// day, the same way Home's Recent rows word it.
  ///
  /// The other chips group by site, by channel, or by where a file can be
  /// posted as it is. Groups keep the order of their newest save.
  List<Widget> _grouped(List<DownloadRecord> rows, bool selecting) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    String byDate(DownloadRecord r) {
      final t = r.finishedAt ?? r.createdAt;
      final days = today.difference(DateTime(t.year, t.month, t.day)).inDays;
      return days <= 0
          ? 'Today'
          : days == 1
          ? 'Yesterday'
          : days < 7
          ? 'This week'
          : 'Earlier';
    }

    String byPost(DownloadRecord r) {
      final t = postTargets(r);
      return t.length == 2
          ? _fitsBoth
          : t.contains(PostTarget.whatsapp)
          ? 'WhatsApp'
          : 'Instagram';
    }

    final bucket = switch (_by) {
      LibraryGroup.date => byDate,
      LibraryGroup.site => (DownloadRecord r) => siteLabel(r.site),
      LibraryGroup.channel => (DownloadRecord r) => r.uploader ?? 'No channel',
      LibraryGroup.ready => byPost,
    };
    final groups = <String, List<DownloadRecord>>{};
    if (_by == LibraryGroup.ready) {
      for (final k in const [_fitsBoth, 'WhatsApp', 'Instagram']) {
        groups[k] = [];
      }
    }
    for (final r in rows) {
      groups.putIfAbsent(bucket(r), () => []).add(r);
    }
    groups.removeWhere((_, v) => v.isEmpty);
    return [
      for (final MapEntry(key: label, value: items) in groups.entries) ...[
        SliverToBoxAdapter(child: TagLabel('$label · ${items.length}', padding: const EdgeInsets.fromLTRB(20, 14, 20, 2))),
        if (label == _fitsBoth)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 2),
              child: Text('Post these to WhatsApp or Instagram as they are', style: Txt.caption),
            ),
          ),
        if (_grid)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            sliver: SliverGrid.count(
              crossAxisCount: 2,
              mainAxisSpacing: 14,
              crossAxisSpacing: 12,
              childAspectRatio: 0.98,
              children: [
                for (final r in items)
                  _Spotlight(
                    key: ValueKey('spot ${r.id}'),
                    on: r.id == _focus,
                    child: _LibraryTile(
                      record: r,
                      selected: selecting ? _selected.contains(r.id) : null,
                      onTap: selecting ? () => _toggle(r) : () => r.missing ? s.removeRecord(r) : openPlayer(context, s, r),
                      onLongPress: () => _toggle(r),
                      onMenu: () => _actions(r),
                    ),
                  ),
              ],
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            sliver: SliverList.list(
              children: [
                for (final r in items)
                  _Spotlight(
                    key: ValueKey('spot ${r.id}'),
                    on: r.id == _focus,
                    child: _LibraryRow(
                      record: r,
                      selected: selecting ? _selected.contains(r.id) : null,
                      onTap: selecting ? () => _toggle(r) : () => r.missing ? s.removeRecord(r) : openPlayer(context, s, r),
                      onLongPress: () => _toggle(r),
                      onMenu: () => _actions(r),
                    ),
                  ),
              ],
            ),
          ),
      ],
    ];
  }

  Future<void> _actions(DownloadRecord r) async {
    final action = await showAppSheet<String>(context, (context) => _RowMenu(record: r));
    if (!mounted || action == null) return;
    final messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case 'play':
        await openPlayer(context, s, r);
      case 'convert':
        await showConvertSheet(context, s, r);
      case 'share':
        await s.engine.shareFiles([r.mediaUri!]);
      case 'open':
        await s.engine.openFile(r.mediaUri!);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: r.url));
        messenger.showSnackBar(const SnackBar(content: Text('Link copied')));
      case 'again':
        await s.downloadAgain(r);
        messenger.showSnackBar(SnackBar(content: Text('Downloading “${r.title}” again')));
      case 'remove':
        s.removeRecord(r);
      case 'delete':
        await _delete([r]);
    }
  }
}

/// A lilac wash and ring that fade out, on the file a tapped notification
/// asked for, so the eye finds it among the rows.
class _Spotlight extends StatelessWidget {
  const _Spotlight({super.key, required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!on) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      // Holds for a moment, then fades; no fade when motion is reduced.
      duration: Duration(milliseconds: reduceMotion(context) ? 2400 : 3000),
      curve: reduceMotion(context) ? const Threshold(1) : const Interval(0.45, 1, curve: Curves.easeOut),
      builder: (context, t, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          color: Tone.accent.withValues(alpha: 0.14 * t),
          borderRadius: BorderRadius.circular(Corner.field),
          border: Border.all(color: Tone.accent.withValues(alpha: t), width: 1.5),
        ),
        child: child,
      ),
      child: child,
    );
  }
}

/// The Ready to post group for files both apps take.
const _fitsBoth = 'Fits both';

String _quality(DownloadRecord r) {
  if (r.kind != MediaKind.audio) return r.qualityLabel;
  final ext = r.fileFormat;
  return ext.isEmpty ? 'AUDIO' : ext;
}

/// One saved file: 16:9 thumbnail with its length, title, one mono line and a menu.
class _LibraryRow extends StatelessWidget {
  const _LibraryRow({required this.record, required this.onTap, required this.onLongPress, required this.onMenu, this.selected});

  final DownloadRecord record;
  final bool? selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final audio = r.kind == MediaKind.audio;
    final length = formatDuration(r.durationSec);
    final on = selected ?? false;
    final large = MediaQuery.textScalerOf(context).scale(10) > 11.5;
    // Without a still the badge would sit on the film glyph, so the length
    // goes in the line instead, as it does for songs.
    final still = r.thumbPath != null || r.thumbUrl != null;
    return Semantics(
      selected: on,
      child: Material(
        color: on ? Tone.surface2 : Colors.transparent,
        borderRadius: BorderRadius.circular(Corner.field),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            // About 12 px between rows at any text size.
            padding: EdgeInsets.fromLTRB(12, large ? 8 : 4, 4, large ? 8 : 4),
            child: Row(
              children: [
                if (selected != null) ...[_Check(on: on), const SizedBox(width: 12)],
                Stack(
                  children: [
                    MediaThumb(seed: r.title, kind: r.kind, path: r.thumbPath, url: r.thumbUrl, width: 64, height: 36, radius: 6, dim: r.missing),
                    // Songs keep their note clear; their length goes in the line instead.
                    if (length.isNotEmpty && !r.missing && !audio && still)
                      Positioned(
                        right: 3,
                        bottom: 3,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                          decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(3)),
                          child: Text(length, style: Txt.dataSmall.copyWith(fontSize: 9, color: Tone.text)),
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
                        Text(
                          'Missing · tap to remove',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Txt.dataSmall.copyWith(color: Hue.failed),
                        )
                      else
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${_quality(r)}  ',
                                style: TextStyle(color: audio ? Hue.audio : Hue.video),
                              ),
                              // At large text the site drops off so the line is never cut mid-word.
                              TextSpan(
                                text: [
                                  if ((audio || !still) && length.isNotEmpty) length,
                                  formatBytes(r.sizeBytes),
                                  // Songs show their length instead of the site, so the line fits.
                                  // A converted file's label ("Instagram Reels") already fills the line.
                                  if (!large && !audio && r.convertPreset == null) siteLabel(r.site),
                                ].join(' · '),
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
                if (selected == null)
                  // 44 x 44 keeps the tap target while the row stays 52 dp tall.
                  IconButton(
                    tooltip: 'More for ${r.title}',
                    onPressed: onMenu,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                    icon: const Icon(Icons.more_vert_rounded, size: 20, color: Tone.text2),
                  )
                else
                  const SizedBox(width: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 160),
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: on ? Tone.primary : null,
      border: on ? null : Border.all(color: Tone.control, width: 2),
    ),
    child: on ? const Center(child: GlyphIcon(Glyph.check, size: 12, color: Tone.onPrimary, stroke: 2.8)) : null,
  );
}

/// A row's place while files are checked: a scanning thumbnail and two bars.
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          child: ColoredBox(
            color: Tone.surface2,
            child: SizedBox(width: 64, height: 36, child: MatrixScan(height: 36, rows: 4, neutral: true)),
          ),
        ),
        SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Skeleton(height: 13, width: 180, radius: 4), SizedBox(height: 7), Skeleton(height: 10, width: 120, radius: 4)],
          ),
        ),
      ],
    ),
  );
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.count, required this.onDone, required this.onShare, required this.onDelete});

  final int count;
  final VoidCallback onDone;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
    child: SizedBox(
      height: 40,
      child: Row(
        children: [
          IconButton(
            tooltip: 'Done',
            onPressed: onDone,
            icon: const GlyphIcon(Glyph.close, size: 18, color: Tone.text),
          ),
          const SizedBox(width: 4),
          Expanded(child: Text('$count selected', style: Txt.heading.copyWith(fontSize: 17))),
          IconButton(
            tooltip: 'Share',
            onPressed: onShare,
            icon: const Icon(Icons.ios_share_rounded, size: 19, color: Tone.text),
          ),
          IconButton(
            tooltip: 'Delete',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline_rounded, size: 21, color: Hue.failed),
          ),
        ],
      ),
    ),
  );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder edge(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Corner.field),
      borderSide: BorderSide(color: c),
    );
    return SizedBox(
      height: 48,
      child: TextField(
        controller: controller,
        onChanged: (_) => onChanged(),
        textInputAction: TextInputAction.search,
        style: Txt.rowTitle,
        cursorColor: Tone.text,
        decoration: InputDecoration(
          hintText: 'Search your library',
          hintStyle: Txt.rowTitle.copyWith(color: Tone.text3),
          prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Tone.text2),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: () {
                    controller.clear();
                    onChanged();
                  },
                  icon: const GlyphIcon(Glyph.close, size: 16, color: Tone.text2),
                ),
          filled: true,
          fillColor: Tone.surface2,
          contentPadding: EdgeInsets.zero,
          enabledBorder: edge(Tone.control),
          focusedBorder: edge(Tone.text),
        ),
      ),
    );
  }
}

/// Files deleted outside the app, with a way to clear them from the list.
class _MissingNote extends StatelessWidget {
  const _MissingNote({required this.count, required this.onClear});

  final int count;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 0, 4, 0),
    decoration: BoxDecoration(
      color: Tone.surface1,
      borderRadius: BorderRadius.circular(Corner.field),
      border: Border.all(color: Tone.hairline),
    ),
    child: Row(
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(color: Hue.failed, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(count == 1 ? '1 file was deleted outside $appName' : '$count files were deleted outside $appName', style: Txt.label)),
        TextButton(
          onPressed: onClear,
          style: TextButton.styleFrom(foregroundColor: Tone.text, minimumSize: const Size(48, 44), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          child: const Text('Clear'),
        ),
      ],
    ),
  );
}

/// Search or filter with nothing to show.
class _NoMatch extends StatelessWidget {
  const _NoMatch({required this.query, required this.filter, required this.onClear});

  final String query;
  final _Filter filter;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final (title, body) = query.isNotEmpty
        ? ('Nothing matches “$query”', 'Search looks at titles, channels and sites.')
        : filter == _Filter.audio
        ? ('No songs yet', 'Pick Audio in the download sheet to save a link as M4A or MP3.')
        : ('No videos yet', 'Pick Video in the download sheet. Videos land here and in your gallery.');
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
      child: StateBlock(
        art: DotArt(query.isNotEmpty ? DotScene.search : DotScene.shelf, width: 260),
        title: title,
        body: body,
        action: SecondaryButton(label: query.isNotEmpty ? 'Clear search' : 'Show everything', expand: false, onTap: onClear),
      ),
    );
  }
}

/// The library at a glance: file count and size as dot-matrix figures, and a
/// dot meter of how much of the phone storage the saves take, video off-white and audio grey.
class _Totals extends StatelessWidget {
  const _Totals({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final all = state.saved.where((r) => !r.missing).toList();
    // The lit length is the saves' share of the phone, the same number Settings
    // uses; inside it, off-white video and grey audio. The rest stays unlit.
    int bytes(MediaKind k) => all.where((r) => r.kind == k).fold(0, (a, r) => a + (r.sizeBytes ?? 0));
    final v = bytes(MediaKind.video), a = bytes(MediaKind.audio);
    final total = v + a;
    final phone = state.storage?.$2 ?? 0;
    // shortcut: small libraries keep a few lit dots and audio keeps one, so the
    // split stays visible; the meter is exact only once saves pass about 5%.
    final lit = phone == 0 || total == 0 ? 0.0 : min(max(total / phone, 0.05), 1.0);
    final audioShare = a == 0 ? 0.0 : lit * max(a / total, 0.25);
    final videoShare = v == 0 ? 0.0 : lit - audioShare;
    final size = formatBytes(state.savedBytes); // e.g. "4.1 GB"
    final parts = size.split(' ');
    Widget figure(String value, String unit) => Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Scales with the text size, like the labels beside it; at 3 px the
        // pixels are big enough that "4.1" reads cleanly.
        // Big enough that each dot reads on its own (a cell of about 4 dp),
        // with no unlit dots, so the figure is a grid of dots, not an outline.
        DotDigits(value, pixel: MediaQuery.textScalerOf(context).scale(4.2), ghost: false),
        const SizedBox(width: 5),
        Padding(
          padding: const EdgeInsets.only(bottom: 1),
          child: Text(unit, style: Txt.tag.copyWith(color: Tone.text2)),
        ),
      ],
    );
    // One slim strip, so the list still shows eight rows.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            figure('${state.saved.length}', state.saved.length == 1 ? 'FILE' : 'FILES'),
            const SizedBox(width: 16),
            if (parts.length == 2) figure(parts[0], parts[1]),
            const SizedBox(width: 16),
            if (lit > 0)
              // Neutral like the player's seek bar: lilac to sky means saving, and nothing here is.
              // A caption says what the strip measures, so it never reads as a stray line.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      total / phone < 0.01 ? 'UNDER 1% OF PHONE' : '${(total / phone * 100).round()}% OF PHONE',
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      style: Txt.tag.copyWith(color: Tone.text3),
                    ),
                    const SizedBox(height: 6),
                    DotMeter(
                      segments: [(videoShare, const Color(0xFFEDEDED)), (audioShare, const Color(0xFF8E8C96))],
                      off: const Color(0xFF2A2A2A),
                      height: 6,
                      rows: 2,
                    ),
                  ],
                ),
              )
            else
              const Spacer(),
          ],
        ),
      ],
    );
  }
}

/// The totals row before the counts are known: the same figures as unlit pixels.
class _TotalsPlaceholder extends StatelessWidget {
  const _TotalsPlaceholder();

  @override
  Widget build(BuildContext context) {
    final px = MediaQuery.textScalerOf(context).scale(4.2);
    Widget figure(String shape, String unit) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        DotDigits(shape, pixel: px, colour: Tone.surface3, ghost: false),
        const SizedBox(width: 5),
        Text(unit, style: Txt.tag.copyWith(color: Tone.text3)),
      ],
    );
    return Semantics(
      label: 'Counting your files',
      child: Row(
        children: [
          figure('88', 'FILES'),
          const SizedBox(width: 16),
          figure('8.8', 'GB'),
          const SizedBox(width: 16),
          const Expanded(child: MatrixScan(height: 6, rows: 2, neutral: true)),
        ],
      ),
    );
  }
}

/// "Group by Date" as one button that opens the choices, so nothing is cut
/// off at the edge, and the list or grid switch beside it.
class _ViewBar extends StatelessWidget {
  const _ViewBar({required this.group, required this.onGroup, required this.grid, required this.onGrid});

  final LibraryGroup group;
  final ValueChanged<LibraryGroup> onGroup;
  final bool grid;
  final ValueChanged<bool> onGrid;

  static const _labels = {LibraryGroup.date: 'Date', LibraryGroup.site: 'Site', LibraryGroup.channel: 'Channel', LibraryGroup.ready: 'Ready to post'};

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 10, 0),
    child: Row(
      children: [
        PopupMenuButton<LibraryGroup>(
          key: const ValueKey('group-menu'),
          tooltip: 'Group by',
          initialValue: group,
          color: Tone.surface2,
          position: PopupMenuPosition.under,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Corner.field),
            side: const BorderSide(color: Tone.hairline),
          ),
          onSelected: onGroup,
          itemBuilder: (_) => [
            for (final MapEntry(key: g, value: label) in _labels.entries)
              PopupMenuItem(
                value: g,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: Txt.body.copyWith(color: Tone.text, fontWeight: g == group ? FontWeight.w600 : FontWeight.w400),
                      ),
                    ),
                    if (g == group) const GlyphIcon(Glyph.check, size: 14, color: Tone.text),
                  ],
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Group by ', style: Txt.label.copyWith(color: Tone.text3)),
                Text(
                  _labels[group]!,
                  style: Txt.label.copyWith(color: Tone.text, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.expand_more_rounded, size: 18, color: Tone.text2),
              ],
            ),
          ),
        ),
        const Spacer(),
        _ViewToggle(icon: Icons.view_agenda_outlined, label: 'Show as a list', on: !grid, onTap: () => onGrid(false)),
        _ViewToggle(icon: Icons.grid_view_rounded, label: 'Show as a grid', on: grid, onTap: () => onGrid(true)),
      ],
    ),
  );
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.icon, required this.label, required this.on, required this.onTap});

  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: on,
    child: IconButton(
      tooltip: label,
      onPressed: onTap,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      icon: Icon(icon, size: 20, color: on ? Tone.text : Tone.text3),
    ),
  );
}

/// One saved file in the grid: a big picture with its length, then the title
/// and one mono line, with the menu beside them.
class _LibraryTile extends StatelessWidget {
  const _LibraryTile({required this.record, required this.onTap, required this.onLongPress, required this.onMenu, this.selected});

  final DownloadRecord record;
  final bool? selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final audio = r.kind == MediaKind.audio;
    final length = formatDuration(r.durationSec);
    final on = selected ?? false;
    return Semantics(
      selected: on,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 10,
              child: LayoutBuilder(
                builder: (context, box) => Stack(
                  fit: StackFit.expand,
                  children: [
                    MediaThumb(
                      seed: r.title,
                      kind: r.kind,
                      path: r.thumbPath,
                      url: r.thumbUrl,
                      width: box.maxWidth,
                      height: box.maxHeight,
                      radius: Corner.thumb + 2,
                      dim: r.missing,
                    ),
                    if (length.isNotEmpty && !r.missing)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(4)),
                          child: Text(length, style: Txt.dataSmall.copyWith(fontSize: 10, color: Tone.text)),
                        ),
                      ),
                    if (selected != null)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: on ? Tone.primary : const Color(0x99000000),
                            border: Border.all(color: on ? Tone.primary : Tone.text2, width: 1.5),
                          ),
                          child: on ? const Center(child: GlyphIcon(Glyph.check, size: 13, color: Tone.onPrimary, stroke: 2.4)) : null,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Txt.label.copyWith(color: r.missing ? Tone.text3 : Tone.text, height: 1.25),
                      ),
                      const SizedBox(height: 3),
                      if (r.missing)
                        Text(
                          'Missing · tap to remove',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Txt.dataSmall.copyWith(color: Hue.failed),
                        )
                      else
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${_quality(r)}  ',
                                style: TextStyle(color: audio ? Hue.audio : Hue.video),
                              ),
                              TextSpan(text: formatBytes(r.sizeBytes)),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Txt.dataSmall,
                        ),
                    ],
                  ),
                ),
                if (selected == null)
                  SizedBox(
                    width: 28,
                    height: 32,
                    child: IconButton(
                      tooltip: 'More for ${r.title}',
                      onPressed: onMenu,
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.more_vert_rounded, size: 18, color: Tone.text2),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ready to post with nothing ready: what the apps take, and Convert.
class _ReadyEmpty extends StatelessWidget {
  const _ReadyEmpty({required this.audioOnly, required this.videos, required this.onConvert, required this.onShowAll});

  final bool audioOnly;
  final int videos;
  final VoidCallback onConvert;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 40, 32, 0),
    child: StateBlock(
      art: const DotArt(DotScene.search, width: 240),
      title: audioOnly ? 'Songs are not posted as they are' : 'Nothing is ready to post yet',
      body: audioOnly
          ? 'Ready to post lists videos only.'
          : 'WhatsApp takes H.264 up to 720p and 64\u00A0MB. Instagram wants a tall 9:16 or 4:5 frame. Convert a video to make one.',
      action: audioOnly || videos == 0
          ? SecondaryButton(label: 'Show everything', expand: false, onTap: onShowAll)
          : PrimaryButton(label: 'Convert a video', height: 48, onTap: onConvert),
    ),
  );
}

/// A neutral icon well and one line, as on Home's empty state; only the glyph has colour.
class _Tip extends StatelessWidget {
  const _Tip({this.glyph, this.icon, required this.colour, required this.text});

  final Glyph? glyph;
  final IconData? icon;
  final Color colour;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: Tone.well, borderRadius: BorderRadius.circular(10)),
        child: Center(
          child: icon != null ? Icon(icon, size: 18, color: colour) : GlyphIcon(glyph!, size: 17, color: colour, stroke: 1.9),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(child: Text(text, style: Txt.label)),
    ],
  );
}

/// A row's menu: the file at the top, the four main actions, then the rest.
class _RowMenu extends StatelessWidget {
  const _RowMenu({required this.record});

  final DownloadRecord record;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final canConvert = r.kind == MediaKind.video && !r.missing && r.mediaUri != null;
    void pick(String a) => Navigator.pop(context, a);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MediaThumb(seed: r.title, kind: r.kind, path: r.thumbPath, url: r.thumbUrl, width: 96, height: 54, radius: Corner.thumb, dim: r.missing),
              const SizedBox(width: 14),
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
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${_quality(r)}  ',
                            style: TextStyle(color: r.kind == MediaKind.audio ? Hue.audio : Hue.video),
                          ),
                          TextSpan(text: '${formatBytes(r.sizeBytes)} · ${siteLabel(r.site)}'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.dataSmall,
                    ),
                    if (r.folder != null) ...[const SizedBox(height: 2), Text(r.folder!, style: Txt.dataSmall)],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (!r.missing) ...[
            Row(
              children: [
                _MenuTile(glyph: Glyph.play, label: 'Play', strong: true, onTap: () => pick('play')),
                const SizedBox(width: 8),
                _MenuTile(icon: Icons.ios_share_rounded, label: 'Share', colour: Tone.text, onTap: () => pick('share')),
                const SizedBox(width: 8),
                _MenuTile(glyph: Glyph.convert, label: 'Convert', colour: Tone.text2, onTap: canConvert ? () => pick('convert') : null),
                const SizedBox(width: 8),
                _MenuTile(icon: Icons.delete_outline_rounded, label: 'Delete', colour: Hue.failed, onTap: () => pick('delete')),
              ],
            ),
            const SizedBox(height: 12),
          ],
          RowGroup(
            children: [
              if (!r.missing) _MenuRow(icon: Icons.open_in_new_rounded, label: 'Open with another app', onTap: () => pick('open')),
              _MenuRow(glyph: Glyph.link, label: 'Copy link', onTap: () => pick('copy')),
              _MenuRow(glyph: Glyph.retry, label: 'Download again', onTap: () => pick('again')),
              if (r.missing) _MenuRow(glyph: Glyph.close, label: 'Remove from list', onTap: () => pick('remove')),
            ],
          ),
        ],
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.label, required this.onTap, this.glyph, this.icon, this.colour = Tone.text, this.strong = false});

  final Glyph? glyph;
  final IconData? icon;
  final String label;
  final VoidCallback? onTap;
  final Color colour;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    final fg = strong ? Tone.onPrimary : (on ? colour : Tone.text3);
    return Expanded(
      child: Semantics(
        button: true,
        enabled: on,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: strong ? Tone.primary : Tone.surface2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Corner.field),
            side: strong ? BorderSide.none : const BorderSide(color: Tone.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 72,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (glyph != null) GlyphIcon(glyph!, size: 20, color: fg, stroke: 2) else Icon(icon, size: 21, color: fg),
                  const SizedBox(height: 7),
                  Text(
                    label,
                    style: Txt.label.copyWith(color: strong ? Tone.onPrimary : (on ? Tone.text : Tone.text3), fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.label, required this.onTap, this.glyph, this.icon});

  final Glyph? glyph;
  final IconData? icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        children: [
          if (glyph != null) GlyphIcon(glyph!, size: 18, color: Tone.text2) else Icon(icon, size: 19, color: Tone.text2),
          const SizedBox(width: 14),
          Expanded(child: Text(label, style: Txt.rowTitle)),
        ],
      ),
    ),
  );
}

/// Deleting removes the file from the phone, so it asks once, with Keep as the safe default.
class _DeleteConfirm extends StatelessWidget {
  const _DeleteConfirm({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.paddingOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(count == 1 ? 'Delete this file?' : 'Delete $count files?', style: Txt.heading.copyWith(fontSize: 18)),
        const SizedBox(height: 6),
        const Text('It is removed from your phone, not just from $appName.', style: Txt.body),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: SecondaryButton(label: 'Keep', onTap: () => Navigator.pop(context, false)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Material(
                color: Hue.failed,
                borderRadius: BorderRadius.circular(Corner.field),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.pop(context, true),
                  child: SizedBox(
                    height: 48,
                    child: Center(
                      child: Text('Delete', style: Txt.button.copyWith(color: Tone.onPrimary)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
