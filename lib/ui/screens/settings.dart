import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../bridge/engine.dart';
import '../../core/brand.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../data/app_state.dart';
import '../../data/app_update.dart';
import '../glyphs.dart';
import '../kit.dart';
import '../matrix.dart';
import '../../core/format.dart';
import '../../core/qualities.dart';
import 'convert_sheet.dart' show RadioDot;
import 'quality_picker.dart';
import 'sheet.dart';

/// The engine's health first, then the two defaults people change most as big
/// tiles, then plain grouped rows for everything else.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.state, this.inTab = false});

  final AppState state;

  /// Shown as a tab: no back button and room for the tab bar.
  final bool inTab;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Tone.page,
    body: ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final st = state.settings;
        Future<void> choose<T>(String title, Color colour, T value, Map<T, String> options, ValueChanged<T> onChanged) async {
          final picked = await showAppSheet<T>(context, (context) => _ChoiceSheet<T>(title: title, colour: colour, value: value, options: options));
          if (picked != null) onChanged(picked);
        }

        const heights = {2160: '4K', 1440: '1440p', 1080: '1080p', 720: '720p', 480: '480p', 360: '360p'};
        const audio = {'am4a': 'M4A', 'amp3320': 'MP3 320', 'amp3128': 'MP3 128'};
        const kinds = {MediaKind.video: 'Video', MediaKind.audio: 'Audio'};
        return SafeArea(
          bottom: false,
          child: ListView(
            // In a tab the floating bar's height is the body's bottom padding.
            padding: EdgeInsets.only(bottom: inTab ? MediaQuery.paddingOf(context).bottom + 24 : 40),
            children: [
              // Pushed: the back arrow shares the title's row, so the card stays near the top.
              PageHead(
                'Settings',
                leading: inTab
                    ? null
                    : IconButton(
                        tooltip: 'Back',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded, size: 22, color: Tone.text),
                      ),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: _EngineCard(state: state)),
              const TagLabel('Defaults', padding: EdgeInsets.fromLTRB(20, 24, 20, 8)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: _DefaultTile(
                        glyph: Glyph.film,
                        colour: Hue.video,
                        label: 'Video quality',
                        value: heights[st.defaultHeight] ?? '${st.defaultHeight}p',
                        onTap: () async {
                          final picked = await showAppSheet<int>(context, (context) => _QualitySheet(value: st.defaultHeight));
                          if (picked != null) state.updateSettings((s) => s.defaultHeight = picked);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _DefaultTile(
                        glyph: Glyph.music,
                        colour: Hue.audio,
                        label: 'Audio format',
                        value: audio[st.audioKey] ?? 'M4A',
                        onTap: () => choose<String>('Audio format', Hue.audio, st.audioKey, audio, (v) => state.updateSettings((s) => s.audioKey = v)),
                      ),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 10),
                child: Text('Picked first when a site has no remembered choice. M4A keeps the original sound; MP3 plays everywhere.', style: Txt.caption),
              ),
              _group([
                _Row(
                  glyph: Glyph.download,
                  title: 'Open links as',
                  trailing: _Value(kinds[st.defaultKind] ?? '', colour: st.defaultKind == MediaKind.audio ? Hue.audio : Hue.video),
                  onTap: () => choose<MediaKind>('Open links as', st.defaultKind == MediaKind.audio ? Hue.audio : Hue.video, st.defaultKind, kinds,
                      (v) => state.updateSettings((s) => s.defaultKind = v)),
                ),
                _Row(
                  icon: Icons.bookmark_outline_rounded,
                  title: 'Remember choice per site',
                  detail: 'Starts on your last pick',
                  value: st.rememberPerSite,
                  onChanged: (v) => state.updateSettings((s) => s.rememberPerSite = v),
                ),
                _Row(
                  icon: Icons.restart_alt_rounded,
                  title: 'Clear remembered choices',
                  detail: st.sitePrefs.isEmpty
                      ? 'Nothing remembered yet'
                      : '${st.sitePrefs.length} ${st.sitePrefs.length == 1 ? 'site' : 'sites'} remembered',
                  action: true,
                  onTap: st.sitePrefs.isEmpty ? null : state.clearRememberedChoices,
                ),
              ]),
              const TagLabel('Downloads', padding: EdgeInsets.fromLTRB(20, 24, 20, 8)),
              _group([
                _Row(
                  glyph: Glyph.wifi,
                  title: 'Wi-Fi only',
                  detail: 'Saves your mobile data',
                  value: st.wifiOnly,
                  onChanged: (v) => state.updateSettings((s) => s.wifiOnly = v),
                ),
                _Row(
                  glyph: Glyph.lanes,
                  title: 'Downloads at once',
                  detail: 'Fewer is gentler on older phones',
                  below: _Slots(value: st.parallel, onChanged: (n) => unawaited(state.setParallel(n))),
                ),
                _Row(
                  icon: Icons.vibration_rounded,
                  title: 'Haptics',
                  detail: 'A tick as a download starts, two when it is saved',
                  value: st.haptics,
                  onChanged: (v) => state.updateSettings((s) => s.haptics = v),
                ),
                const _Row(
                  icon: Icons.folder_outlined,
                  title: 'Saved to',
                  mono: 'Movies/$appName · Music/$appName',
                ),
                if (state.storage != null) _StorageRow(state: state),
              ]),
              const TagLabel('Extras', padding: EdgeInsets.fromLTRB(20, 24, 20, 8)),
              _group([
                _Row(
                  icon: Icons.subtitles_outlined,
                  colour: Hue.video,
                  title: 'Subtitles',
                  detail: 'Your phone’s language, or English',
                  value: st.subtitles,
                  onChanged: (v) => state.updateSettings((s) => s.subtitles = v),
                ),
                _Row(
                  icon: Icons.fast_forward_outlined,
                  colour: Hue.video,
                  title: 'Skip sponsor segments',
                  detail: 'On YouTube, via SponsorBlock',
                  value: st.sponsorBlock,
                  onChanged: (v) => state.updateSettings((s) => s.sponsorBlock = v),
                ),
                _Row(
                  icon: Icons.image_outlined,
                  colour: Hue.audio,
                  title: 'Cover art and details',
                  detail: 'Picture and title in the file',
                  value: st.embedThumbnail,
                  onChanged: (v) => state.updateSettings((s) => s.embedThumbnail = v),
                ),
              ]),
              // The source and the licences as two quiet icons at the foot.
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 28, 32, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _FootLink(
                      mark: Mark.github,
                      label: 'Source code on GitHub',
                      onTap: () => launchUrl(Uri.parse(sourceUrl), mode: LaunchMode.externalApplication),
                    ),
                    const SizedBox(width: 14),
                    _FootLink(
                      mark: Mark.licence,
                      label: 'Licences',
                      onTap: () => showLicensePage(
                        context: context,
                        applicationName: appName,
                        applicationVersion: appBuild > 0 ? '$appVersion (build $appBuild)' : appVersion,
                        applicationIcon: const Padding(padding: EdgeInsets.all(12), child: MatrixMark(size: 48)),
                      ),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(32, 16, 32, 0),
                child: Text('Download only what you have the right to keep.', textAlign: TextAlign.center, style: Txt.caption),
              ),
            ],
          ),
        );
      },
    ),
  );

  static Widget _group(List<Widget> rows) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: RowGroup(indent: 62, children: rows),
  );
}

/// The app and its engine: ready (mint), starting (a scanning dot line) or
/// failed (pink, with the reason and Retry). A flat card with a 2 px state edge, as on Home.
class _EngineCard extends StatelessWidget {
  const _EngineCard({required this.state});

  final AppState state;

  Future<void> _update(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    unawaited(state.checkAppUpdate(force: true));
    try {
      await state.updateEngine();
      messenger.showSnackBar(SnackBar(content: Text('yt-dlp ${state.engineVersion} is ready')));
    } on EngineError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = state.engineVersion != null;
    final failed = !ready && state.engineError != null;
    final busy = state.updatingEngine || (!ready && !failed);
    final noSpace = failed && state.engineError!.code == ErrorCode.noSpace;
    // State shows only as the 2 px top edge (and the status dot): mint ready,
    // pink failed, a neutral scan while starting. The surface stays neutral.
    final edge = failed ? Hue.failed : busy ? Tone.text2 : Hue.done;
    // The card hugs its content in every state, so no empty band opens inside it.
    final status = failed
        ? 'Engine not ready'
        : state.updatingEngine
        ? 'Updating yt-dlp'
        : ready
        ? 'yt-dlp ${state.engineVersion}'
        : 'Starting the engine';
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111111),
        borderRadius: BorderRadius.circular(Corner.card),
        border: Border.all(color: Tone.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 2,
            child: busy ? const MatrixScan(height: 2, rows: 1, neutral: true) : ColoredBox(color: edge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const MatrixMark(size: 44),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$appName $appVersion', style: Txt.heading.copyWith(fontSize: 17)),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Container(width: 6, height: 6, decoration: BoxDecoration(color: edge, shape: BoxShape.circle)),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.dataSmall.copyWith(color: failed ? Hue.failed : Tone.text2)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (state.appUpdate case final u?) ...[
                  _AppUpdateLine(release: u),
                  const SizedBox(height: 2),
                ],
                if (busy) ...[
                  const MatrixScan(height: 10, rows: 2, neutral: true),
                  const SizedBox(height: 10),
                  Text(state.updatingEngine ? 'Fetching the newest yt-dlp. Downloads keep going.' : 'Getting yt-dlp ready. This takes a few seconds the first time.', maxLines: 2, overflow: TextOverflow.ellipsis, style: Txt.caption),
                ] else if (failed) ...[
                  Text(state.engineError!.message, maxLines: 2, overflow: TextOverflow.ellipsis, style: Txt.body.copyWith(color: Tone.text)),
                  const SizedBox(height: 14),
                  // Out of space has a real fix; trying again stays as a quiet link.
                  Row(
                    children: [
                      Expanded(
                        child: PrimaryButton(
                          label: noSpace ? 'Free up space' : 'Try again',
                          height: 44,
                          onTap: noSpace ? () => state.engine.openStorageSettings() : state.retryEngine,
                        ),
                      ),
                      if (noSpace) ...[
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: state.retryEngine,
                          style: TextButton.styleFrom(foregroundColor: Tone.text2, minimumSize: const Size(48, 44)),
                          child: const Text('Try again'),
                        ),
                      ],
                    ],
                  ),
                ] else ...[
                  // No update is waiting until the engine says so; it checks daily on its own.
                  Row(
                    children: [
                      const GlyphIcon(Glyph.check, size: 14, color: Hue.done, stroke: 2.4),
                      const SizedBox(width: 8),
                      // Beside a new BoltTube, say which part is up to date.
                      Expanded(child: Text(state.appUpdate == null ? 'Up to date · checks daily' : 'yt-dlp up to date · checks daily', style: Txt.caption)),
                      TextButton(
                        onPressed: () => _update(context),
                        style: TextButton.styleFrom(foregroundColor: Tone.text, minimumSize: const Size(48, 40), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        child: const Text('Check now'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text('GPL-3.0 · open source', style: Txt.dataSmall),
                ],
                const SizedBox(height: 10),
                // Names the sites as facts elsewhere; says once, here, that none of them stands behind it.
                const Text('Not affiliated with YouTube, Instagram or other sites.', style: Txt.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A default worth seeing at a glance: its kind colour, a label and the value in mono.
class _DefaultTile extends StatelessWidget {
  const _DefaultTile({required this.glyph, required this.colour, required this.label, required this.value, required this.onTap});

  final Glyph glyph;
  final Color colour;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$label, $value',
    excludeSemantics: true,
    child: Material(
      color: Tone.surface2,
      borderRadius: BorderRadius.circular(Corner.field),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _Lead(glyph: glyph, colour: colour),
                  const Spacer(),
                  const Icon(Icons.chevron_right_rounded, color: Tone.text3, size: 20),
                ],
              ),
              const SizedBox(height: 14),
              Text(value, style: Txt.dataLarge.copyWith(fontSize: 22, color: colour)),
              const SizedBox(height: 2),
              Text(label, style: Txt.label),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Lead extends StatelessWidget {
  const _Lead({this.glyph, this.icon, this.colour});

  final Glyph? glyph;
  final IconData? icon;

  /// The glyph's media colour when the row is about video or audio; otherwise neutral.
  final Color? colour;

  @override
  Widget build(BuildContext context) {
    final c = colour ?? Tone.text2;
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        // Neutral like Library and Home: only the glyph carries the media colour.
        color: Tone.well,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Center(child: glyph != null ? GlyphIcon(glyph!, size: 16, color: c, stroke: 1.9) : Icon(icon, size: 17, color: c)),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value(this.text, {required this.colour});

  final String text;
  final Color colour;

  @override
  Widget build(BuildContext context) => Text(text, style: Txt.data.copyWith(color: colour, fontWeight: FontWeight.w500));
}

/// How many downloads run at once, 1 to 3, picked in place: the chosen
/// number is filled white, the others sit on a lifted surface.
class _Slots extends StatelessWidget {
  const _Slots({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final n in const [1, 2, 3]) ...[
        if (n > 1) const SizedBox(width: 6),
        Expanded(
          child: Semantics(
            button: true,
            selected: n == value,
            label: n == 1 ? '1 download at a time' : '$n downloads at a time',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: n == value ? null : () => onChanged(n),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: n == value ? Tone.text : Tone.surface3, borderRadius: BorderRadius.circular(Corner.field - 3)),
                child: Text(
                  '$n',
                  style: Txt.data.copyWith(color: n == value ? Tone.page : Tone.text2, fontWeight: n == value ? FontWeight.w600 : FontWeight.w500),
                ),
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

/// One settings row: a lead tile, a title with an optional detail, and a
/// switch, a value or a chevron.
class _Row extends StatelessWidget {
  const _Row({required this.title, this.glyph, this.icon, this.colour, this.detail, this.mono, this.value, this.onChanged, this.trailing, this.onTap, this.action = false, this.below});

  /// A control under the title, set in place on the row (no page opens).
  final Widget? below;

  final Glyph? glyph;
  final IconData? icon;
  final Color? colour;
  final String title;
  final String? detail;

  /// A detail that is a path or address, shown in mono.
  final String? mono;
  final bool? value;
  final ValueChanged<bool>? onChanged;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// An action row: it keeps its chevron, greyed, while it has nothing to do.
  final bool action;

  @override
  Widget build(BuildContext context) {
    final isSwitch = value != null;
    final enabled = !(action && onTap == null);
    final tap = isSwitch ? () => onChanged!(!value!) : onTap;
    final row = Padding(
      padding: EdgeInsets.fromLTRB(14, 12, isSwitch ? 8 : 10, 12),
      child: Row(
        // A row with a control under its title keeps its icon by the title.
        crossAxisAlignment: below != null ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          _Lead(glyph: glyph, icon: icon, colour: colour),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Txt.rowTitle.copyWith(color: enabled ? Tone.text : Tone.text3)),
                if (detail != null) ...[const SizedBox(height: 2), Text(detail!, style: Txt.caption)],
                if (mono != null) ...[const SizedBox(height: 3), Text(mono!, style: Txt.dataSmall)],
                if (below != null) ...[const SizedBox(height: 12), below!],
              ],
            ),
          ),
          if (isSwitch)
            Switch(value: value!, onChanged: onChanged)
          else if (trailing != null) ...[
            trailing!,
            const Icon(Icons.chevron_right_rounded, color: Tone.text3),
          ] else if (onTap != null || action)
            Icon(Icons.chevron_right_rounded, color: onTap == null ? Tone.hairline : Tone.text3),
        ],
      ),
    );
    if (tap == null) return MergeSemantics(child: row);
    return MergeSemantics(child: InkWell(onTap: tap, child: row));
  }
}

/// Phone storage as a dot meter: the saves in their media colours, everything
/// else on the phone in grey, free space as dim dots.
class _StorageRow extends StatelessWidget {
  const _StorageRow({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final (free, total) = state.storage!;
    final saved = state.saved.where((r) => !r.missing).toList();
    int bytes(MediaKind k) => saved.where((r) => r.kind == k).fold(0, (a, r) => a + (r.sizeBytes ?? 0));
    final video = bytes(MediaKind.video), audio = bytes(MediaKind.audio);
    final other = (total - free - video - audio).clamp(0, total);
    double share(int b) => total == 0 ? 0 : b / total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // At large text the free-space line drops under the title instead of overflowing.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 2,
            children: [
              const Text('Phone storage', style: Txt.rowTitle),
              Text('${formatBytes(free)} free of ${formatBytes(total)}', style: Txt.dataSmall),
            ],
          ),
          const SizedBox(height: 10),
          DotMeter(segments: [(share(video), Hue.video), (share(audio), Hue.audio), (share(other), Tone.text3)], height: 10),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              // A size only once there is one: "Video Size unknown" read as a fault.
              for (final (c, t) in [
                (Hue.video, video > 0 ? 'Video ${formatBytes(video)}' : 'Video'),
                (Hue.audio, audio > 0 ? 'Audio ${formatBytes(audio)}' : 'Audio'),
                (Tone.text3, 'Other apps'),
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 6, height: 6, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(1.5))),
                    const SizedBox(width: 6),
                    Text(t, style: Txt.dataSmall),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The default video quality on the same tick ruler as the download sheet.
class _QualitySheet extends StatefulWidget {
  const _QualitySheet({required this.value});

  final int value;

  @override
  State<_QualitySheet> createState() => _QualitySheetState();
}

class _QualitySheetState extends State<_QualitySheet> {
  // The same sizes as the download sheet's ruler, 360p to 4K.
  static const _steps = [(360, '360p', 'Smallest'), (480, '480p', 'Small'), (720, '720p', 'Phones'), (1080, '1080p', 'Most'), (1440, '1440p', 'Tablets'), (2160, '4K', 'Largest')];
  static final _options = [
    for (final (h, label, note) in _steps) QualityOption(key: 'v${h}p', kind: MediaKind.video, label: label, detail: note, selector: '', height: h),
  ];

  late QualityOption _pick = _options.firstWhere((o) => o.height == widget.value, orElse: () => _options[2]);

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 4), child: Text('Video quality', style: Txt.heading.copyWith(fontSize: 18))),
        const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 18), child: Text('Picked first when a site has no remembered choice.', style: Txt.caption)),
        QualityPicker(options: _options, selected: _pick, readout: false, onChanged: (o) => setState(() => _pick = o)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: Tone.surface2, borderRadius: BorderRadius.circular(Corner.field)),
          child: const Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 17, color: Tone.text2),
              SizedBox(width: 10),
              Expanded(child: Text('$appName picks the closest size when a site doesn’t have this one.', style: Txt.label)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        PrimaryButton(label: 'Use ${_pick.label}', onTap: () => Navigator.pop(context, _pick.height)),
      ],
    ),
  );
}

/// Picks one value; the selected radio takes the setting's media colour.
class _ChoiceSheet<T> extends StatelessWidget {
  const _ChoiceSheet({required this.title, required this.colour, required this.value, required this.options});

  final String title;
  final Color colour;
  final T value;
  final Map<T, String> options;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 14), child: Text(title, style: Txt.heading.copyWith(fontSize: 18))),
        RowGroup(
          children: [
            for (final e in options.entries)
              InkWell(
                onTap: () => Navigator.pop(context, e.key),
                child: Container(
                  color: e.key == value ? Tone.surface3 : null,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  child: Row(
                    children: [
                      Expanded(child: Text(e.value, style: Txt.rowTitle)),
                      RadioDot(on: e.key == value, color: colour),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

/// A newer BoltTube is out: its version and a button to its download page.
class _AppUpdateLine extends StatelessWidget {
  const _AppUpdateLine({required this.release});

  final AppRelease release;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const GlyphIcon(Glyph.download, size: 14, color: Tone.accent, stroke: 2.2),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          '$appName ${release.label(appVersion)} is out',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Txt.caption.copyWith(color: Tone.text),
        ),
      ),
      TextButton(
        onPressed: () => launchUrl(Uri.parse(release.page), mode: LaunchMode.externalApplication),
        style: TextButton.styleFrom(foregroundColor: Tone.accent, minimumSize: const Size(48, 40), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: const Text('Get it'),
      ),
    ],
  );
}

/// A round icon button at the foot of Settings, named for screen readers and on a long press.
class _FootLink extends StatelessWidget {
  const _FootLink({required this.mark, required this.label, required this.onTap});

  final Mark mark;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Tone.surface2,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: Center(child: MarkIcon(mark, size: 21, color: Tone.text2)),
          ),
        ),
      ),
    ),
  );
}
