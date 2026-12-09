import 'package:flutter/material.dart';

import '../bridge/engine.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import 'glyphs.dart';
import 'screens/player.dart';
import 'widgets.dart';

String stateLabel(DownloadRecord r) => switch (r.state) {
  JobState.queued => r.wifiOnly ? 'Waiting for Wi-Fi' : 'Waiting',
  JobState.waitingNetwork => 'Waiting for Wi-Fi',
  JobState.downloading => 'Downloading',
  JobState.postprocessing => 'Finishing',
  JobState.saving => 'Saving',
  JobState.done => 'Saved',
  JobState.paused => 'Paused',
  JobState.failed => 'Failed',
  JobState.canceled => 'Canceled',
};

/// "62% · 3.1 MB/s · 0:42 left" while downloading, otherwise the state in words.
String statusLine(DownloadRecord r) {
  if (r.state == JobState.downloading) {
    return [
      '${r.percent.round()}%',
      formatSpeed(r.speedBps),
      formatEta(r.etaSec),
    ].where((s) => s.isNotEmpty).join(' · ');
  }
  if (r.state == JobState.postprocessing) {
    if (r.convertPreset != null) {
      return r.percent > 0 ? 'Converting for ${r.qualityLabel} · ${r.percent.round()}%' : 'Converting for ${r.qualityLabel}';
    }
    return r.kind == MediaKind.audio ? 'Converting audio' : 'Joining video and sound';
  }
  if (r.state == JobState.saving) return 'Saving to your phone';
  final size = r.expectedBytes == null ? r.qualityLabel : '${r.qualityLabel} · ${formatBytes(r.expectedBytes)}';
  return '${stateLabel(r)} · $size';
}

/// A saved file in a grouped list, like the reference's subscription rows.
class SavedRow extends StatelessWidget {
  const SavedRow({
    super.key,
    required this.record,
    required this.state,
    this.selected,
    this.onTap,
    this.onLongPress,
  });

  final DownloadRecord record;
  final AppState state;

  /// Non-null in selection mode.
  final bool? selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final when = formatRelativeDay(r.finishedAt ?? r.createdAt);
    final recent = when == 'Today' || when == 'Yesterday';
    final ext = r.fileFormat;
    return InkWell(
      onTap: onTap ?? () => r.missing ? state.removeRecord(r) : openPlayer(context, state, r),
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
        child: Row(
          children: [
            if (selected != null) ...[
              _SelectDot(selected: selected!),
              const SizedBox(width: 12),
            ],
            MediaThumb(
              seed: r.title,
              kind: r.kind,
              path: r.thumbPath,
              url: r.thumbUrl,
              width: 50,
              height: 50,
              dim: r.missing,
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
                    style: TextStyles.title.copyWith(color: r.missing ? Palette.textMuted : Palette.text),
                  ),
                  const SizedBox(height: 3),
                  if (r.missing)
                    Text('Missing · tap to remove', style: TextStyles.meta)
                  else
                    Text(
                      '${recent ? 'Saved ${when.toLowerCase()}' : when} · ${siteLabel(r.site)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: recent ? TextStyles.meta.copyWith(color: Palette.success) : TextStyles.meta,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(formatBytes(r.sizeBytes).replaceFirst('Size unknown', '—'), style: TextStyles.value),
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      r.kind == MediaKind.audio ? (ext.isEmpty ? 'Audio' : ext) : r.qualityLabel,
                      style: TextStyles.meta,
                    ),
                    const SizedBox(width: 4),
                    GlyphIcon(r.kind == MediaKind.audio ? Glyph.music : Glyph.film, size: 13, color: Palette.textMuted, stroke: 1.6),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectDot extends StatelessWidget {
  const _SelectDot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 160),
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: selected ? Palette.accent : Colors.transparent,
      border: Border.all(color: selected ? Palette.accent : Palette.textMuted, width: 2),
    ),
    child: selected ? const Center(child: GlyphIcon(Glyph.check, size: 14, color: Colors.white, stroke: 3)) : null,
  );
}
