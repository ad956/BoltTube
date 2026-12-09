import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../bridge/engine.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/qualities.dart';
import '../../core/theme.dart';
import '../../data/app_state.dart';
import '../dot_art.dart';
import '../fx.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../widgets.dart';
import 'convert_sheet.dart' show RadioDot;
import 'sheet.dart';

/// Opens what [text] holds: one video goes to the download sheet; a playlist,
/// or several links pasted at once, to the batch sheet.
Future<void> openLinks(BuildContext context, AppState state, String text) {
  final urls = findUrls(text);
  if (urls.isEmpty) return Future.value();
  if (urls.length == 1 && !isPlaylistUrl(urls.first)) return showDownloadSheet(context, state, urls.first);
  return showBatchSheet(context, state, urls);
}

Future<void> showBatchSheet(BuildContext context, AppState state, List<String> urls, {List<PlaylistEntry>? preloaded}) =>
    showAppSheet<void>(context, (_) => BatchSheet(state: state, urls: urls, preloaded: preloaded));

/// Many links, one quality: reads each link (a playlist gives its entries),
/// lets you untick any, and queues the rest together.
class BatchSheet extends StatefulWidget {
  const BatchSheet({super.key, required this.state, required this.urls, this.preloaded, this.failedForTest = const []});

  final AppState state;
  final List<String> urls;

  /// Entries already read: skips the reads (renders and tests).
  final List<PlaylistEntry>? preloaded;
  final List<(String, EngineError)> failedForTest;

  @override
  State<BatchSheet> createState() => _BatchSheetState();
}

class _BatchSheetState extends State<BatchSheet> {
  List<PlaylistEntry>? _entries;
  List<(String, EngineError)> _failed = const [];
  final _off = <int>{};
  int _read = 0;
  final _links = <int, (List<PlaylistEntry>, EngineError?)>{};
  MediaKind _kind = MediaKind.video;
  late final _options = batchOptions();
  late QualityOption _choice;
  bool _starting = false;
  int _burst = 0;

  AppState get s => widget.state;

  bool get _onePlaylist => widget.urls.length == 1;

  @override
  void initState() {
    super.initState();
    _kind = s.settings.defaultKind;
    _pickFor(_kind);
    if (widget.preloaded != null) {
      _entries = widget.preloaded;
      _failed = widget.failedForTest;
    } else {
      unawaited(_load());
    }
  }

  void _pickFor(MediaKind kind) {
    final list = _options.where((o) => o.kind == kind).toList();
    _choice = kind == MediaKind.audio
        ? list.firstWhere((o) => o.key == s.settings.audioKey, orElse: () => list.first)
        : list.firstWhere((o) => (o.height ?? 0) <= s.settings.defaultHeight, orElse: () => list.last);
  }

  Future<void> _load() async {
    final (found, failed) = await s.readLinks(
      widget.urls,
      onRead: (n) {
        if (mounted) setState(() => _read = n);
      },
      onLink: (i, entries, error) {
        if (mounted) setState(() => _links[i] = (entries, error));
      },
    );
    if (!mounted) return;
    setState(() {
      _entries = found;
      _failed = failed;
    });
  }

  List<PlaylistEntry> get _picked => [
    for (final (i, e) in (_entries ?? const <PlaylistEntry>[]).indexed)
      if (!_off.contains(i)) e,
  ];

  Future<void> _start() async {
    final picked = _picked;
    if (picked.isEmpty || _starting) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _starting = true;
      _burst++;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final pause = Duration(milliseconds: reduceMotion(context) ? 0 : 380);
    try {
      await s.startBatch(picked, _choice);
      await Future<void>.delayed(pause);
      navigator.pop();
      messenger?.showSnackBar(SnackBar(content: Text(picked.length == 1 ? 'Saving “${picked.first.title}”' : 'Saving ${picked.length} downloads')));
    } on EngineError catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _failed = [..._failed, ('', e)];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: entries == null
            ? _Reading(key: const ValueKey('reading'), done: _read, urls: widget.urls, links: _links, playlist: _onePlaylist)
            : entries.isEmpty
            ? _Nothing(key: const ValueKey('nothing'), failed: _failed)
            : _content(context, entries),
      ),
    );
  }

  Widget _content(BuildContext context, List<PlaylistEntry> entries) {
    final picked = _picked.length;
    final all = picked == entries.length;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final video = _kind == MediaKind.video;
    final hue = video ? Hue.video : Hue.audio;
    final seconds = _picked.fold<int>(0, (a, e) => a + (e.durationSec ?? 0));
    return Column(
      key: const ValueKey('content'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: CustomScrollView(
            shrinkWrap: true,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.list(
                  children: [
                    Text((_onePlaylist ? 'PLAYLIST' : 'PASTED LINKS'), style: Txt.tag.copyWith(color: Tone.text2)),
                    const SizedBox(height: 6),
                    Text(
                      _onePlaylist ? '${entries.length} ${entries.length == 1 ? 'video' : 'videos'}' : '${entries.length} links',
                      style: Txt.title,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      joinFacts([if (seconds > 0) formatDuration(seconds), 'One quality for all', if (s.settings.parallel > 1) '${s.settings.parallel} at a time']),
                      style: Txt.dataSmall,
                    ),
                    if (_failed.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _FailedNote(failed: _failed),
                    ],
                    const SizedBox(height: 18),
                    Segmented<MediaKind>(
                      items: const [(MediaKind.video, 'Video', Glyph.film, true), (MediaKind.audio, 'Audio', Glyph.music, true)],
                      value: _kind,
                      tints: const {MediaKind.video: Hue.video, MediaKind.audio: Hue.audio},
                      onChanged: (k) => setState(() {
                        _kind = k;
                        _pickFor(k);
                      }),
                    ),
                    const SizedBox(height: 16),
                    RowGroup(
                      children: [
                        for (final o in _options.where((o) => o.kind == _kind))
                          _Choice(
                            title: o.label,
                            detail: o.detail,
                            selected: o.key == _choice.key,
                            colour: hue,
                            onTap: () => setState(() => _choice = o),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(child: Text('$picked of ${entries.length} picked'.toUpperCase(), style: Txt.tag)),
                        TextButton(
                          onPressed: () => setState(() => all ? _off.addAll(List.generate(entries.length, (i) => i)) : _off.clear()),
                          style: TextButton.styleFrom(foregroundColor: Tone.text, minimumSize: const Size(48, 40)),
                          child: Text(all ? 'Pick none' : 'Pick all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: SliverList.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, i) => _EntryRow(
                    entry: entries[i],
                    index: i,
                    kind: _kind,
                    on: !_off.contains(i),
                    onTap: () => setState(() => _off.contains(i) ? _off.remove(i) : _off.add(i)),
                  ),
                ),
              ),
            ],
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
                  label: picked == 1 ? 'Download 1' : 'Download $picked',
                  detail: _choice.label,
                  leading: AnimatedDownloadGlyph(active: _starting, size: 19, color: Tone.onPrimary),
                  onTap: picked == 0 || _starting ? null : _start,
                ),
              ),
              if (s.settings.wifiOnly) ...[
                const SizedBox(height: 8),
                const Text('Starts on Wi-Fi only. Change this in Settings.', style: Txt.caption),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.title, required this.detail, required this.selected, required this.colour, required this.onTap});

  final String title;
  final String detail;
  final bool selected;
  final Color colour;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    inMutuallyExclusiveGroup: true,
    checked: selected,
    child: InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        color: selected ? Tone.surface3 : const Color(0x00212126),
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.fromLTRB(16, 8, 14, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Txt.rowTitle.copyWith(fontWeight: selected ? FontWeight.w600 : FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text(detail, style: Txt.dataSmall),
                ],
              ),
            ),
            RadioDot(on: selected, color: colour),
          ],
        ),
      ),
    ),
  );
}

/// One entry: its number in mono, the still, title and length, and a tick.
class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.index, required this.kind, required this.on, required this.onTap});

  final PlaylistEntry entry;
  final int index;
  final MediaKind kind;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    return Semantics(
      checked: on,
      label: e.title,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Corner.field),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 140),
            opacity: on ? 1 : 0.45,
            child: Row(
              children: [
                SizedBox(width: 28, child: Text('${index + 1}'.padLeft(2, '0'), style: Txt.dataSmall.copyWith(color: Tone.text3))),
                MediaThumb(
                  seed: e.title,
                  kind: kind,
                  url: e.thumbnail != null && e.thumbnail!.startsWith('http') ? e.thumbnail : null,
                  path: e.thumbnail == null || e.thumbnail!.startsWith('http')
                      ? null
                      : (e.thumbnail!.startsWith('file://') ? Uri.parse(e.thumbnail!).toFilePath() : e.thumbnail),
                  width: 64,
                  height: 36,
                  radius: 6,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.rowTitle),
                      const SizedBox(height: 2),
                      Text(
                        joinFacts([formatDuration(e.durationSec), if (e.uploader != null) e.uploader!]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Txt.dataSmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Picking is not saving: the tick stays off-white.
                RadioDot(on: on, color: Tone.text),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The links as they are read: one row each, filled in as its answer comes.
/// The sheet is as tall as its rows.
class _Reading extends StatelessWidget {
  const _Reading({super.key, required this.done, required this.urls, required this.links, required this.playlist});

  final int done;
  final List<String> urls;
  final Map<int, (List<PlaylistEntry>, EngineError?)> links;
  final bool playlist;

  @override
  Widget build(BuildContext context) {
    final total = urls.length;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(playlist ? 'Reading the playlist' : 'Reading ${done < total ? done + 1 : total} of $total links', style: Txt.rowTitle.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(playlist ? 'Listing every video in it' : 'Finding each title and length', style: Txt.caption),
          const SizedBox(height: 16),
          RowGroup(
            children: [
              for (final (i, url) in urls.indexed) _LinkRow(url: url, result: links[i], reading: i == done && links[i] == null),
            ],
          ),
        ],
      ),
    );
  }
}

/// One pasted link: host and the end of the address while waiting, three
/// dots while it is read, then its title and length with a white check, or
/// a pink dot and why it could not be read.
class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.url, required this.result, required this.reading});

  final String url;
  final (List<PlaylistEntry>, EngineError?)? result;
  final bool reading;

  /// "vimeo.com" and a short tail such as "…/76979871".
  static (String, String) parts(String url) {
    final u = Uri.tryParse(url);
    if (u == null || u.host.isEmpty) return (url, '');
    final host = u.host.replaceFirst(RegExp(r'^(www|m)\.'), '');
    var tail = u.path + (u.hasQuery ? '?${u.query}' : '');
    if (tail.length > 22) tail = '…${tail.substring(tail.length - 21)}';
    return (host, tail);
  }

  @override
  Widget build(BuildContext context) {
    final (host, tail) = parts(url);
    final r = result;
    final entries = r?.$1 ?? const <PlaylistEntry>[];
    final error = r?.$2;
    final String title;
    final String detail;
    Widget? trailing;
    if (r == null) {
      title = host;
      detail = reading ? joinFacts([tail, 'Reading']) : tail;
      if (reading) trailing = const DotLoader(colour: Tone.text);
    } else if (error != null) {
      title = host;
      detail = error.message;
      trailing = Container(width: 6, height: 6, decoration: const BoxDecoration(color: Hue.failed, shape: BoxShape.circle));
    } else {
      final one = entries.length == 1;
      title = one ? entries.first.title : '${entries.length} videos';
      detail = joinFacts([host, if (one && entries.first.durationSec != null) formatDuration(entries.first.durationSec)]);
      trailing = const GlyphIcon(Glyph.check, size: 18, color: Tone.text);
    }
    final waiting = r == null && !reading;
    return Opacity(
      opacity: waiting ? 0.45 : 1,
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.rowTitle),
                    const SizedBox(height: 2),
                    Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.dataSmall),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 12), trailing],
            ],
          ),
        ),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing({super.key, required this.failed});

  final List<(String, EngineError)> failed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + MediaQuery.paddingOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: DotArt(DotScene.scatter, width: 168, field: false)),
        const SizedBox(height: 14),
        Text(failed.length == 1 ? failed.first.$2.message : 'None of these links could be read', textAlign: TextAlign.center, style: Txt.heading.copyWith(fontSize: 17)),
        const SizedBox(height: 6),
        const Text('Check the links in the app they came from, then try again.', textAlign: TextAlign.center, style: Txt.body),
        const SizedBox(height: 20),
        SecondaryButton(label: 'Close', onTap: () => Navigator.of(context).pop()),
      ],
    ),
  );
}

/// Links that could not be read, named so you know what was left out.
class _FailedNote extends StatelessWidget {
  const _FailedNote({required this.failed});

  final List<(String, EngineError)> failed;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(color: Tone.surface2, borderRadius: BorderRadius.circular(Corner.field)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 5),
          width: 6,
          height: 6,
          decoration: const BoxDecoration(color: Hue.failed, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            failed.length == 1 ? 'Left out 1 link: ${failed.first.$2.message}' : 'Left out ${failed.length} links that could not be read',
            style: Txt.label,
          ),
        ),
      ],
    ),
  );
}
