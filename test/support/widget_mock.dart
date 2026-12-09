import 'dart:io';

import 'package:bolttube/core/brand.dart';
import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/ui/matrix.dart';
import 'package:flutter/material.dart';

import 'icon_art.dart';

/// A Flutter copy of android/app/src/main/res/layout/widget_saving.xml, for
/// renders: the native RemoteViews widget cannot be drawn in a test. Sizes and
/// colours match the XML and SavingWidget.kt; the phone draws its text in the
/// system sans and monospace fonts, not Geist.
class WidgetMock extends StatelessWidget {
  const WidgetMock({super.key, this.title, this.percent, this.eta, this.still, this.lastTitle, this.lastSize, this.lastAgo});

  /// When the last file was saved, as the phone words it ("3 days ago").
  final String? lastAgo;

  /// The download saving now; null when nothing is.
  final String? title;
  final double? percent;
  final String? eta;

  /// A local image file for the still.
  final String? still;

  /// The last saved file, shown when nothing is saving.
  final String? lastTitle;
  final String? lastSize;

  @override
  Widget build(BuildContext context) {
    final saving = title != null;
    final last = !saving && lastTitle != null;
    final empty = !saving && !last;
    final label = saving ? '$appName · SAVING' : last ? '$appName · LAST SAVED' : '$appName · NOTHING SAVING';
    final edge = saving ? Blend.saving : last ? Blend.done : null;
    return Container(
      decoration: BoxDecoration(
        color: Tone.page,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Tone.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (edge != null) Positioned(left: 0, right: 0, top: 0, height: 2, child: DecoratedBox(decoration: BoxDecoration(gradient: Blend.edge(edge)))),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const WidgetBolt(),
                    const SizedBox(width: 8),
                    Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.tag.copyWith(color: Tone.text2, letterSpacing: 0.84))),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title ?? lastTitle ?? 'Copy a video link, then paste it here',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Txt.rowTitle.copyWith(fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                          if (!empty) const SizedBox(height: 8),
                          if (!empty) Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              // The time left is the hero: 36 dp of dot numerals.
                              if (saving && eta != null) ...[DotDigits(eta!, pixel: 36 / 6.25, ghost: false), const SizedBox(width: 8)],
                              Flexible(
                                child: Text(
                                  saving ? 'LEFT' : [lastSize!.toUpperCase(), ?lastAgo].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Txt.tag.copyWith(color: saving ? Tone.text2 : Tone.text3, letterSpacing: 0.84),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (still != null && (saving || last)) ...[
                      const SizedBox(width: 16),
                      ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.file(File(still!), width: 71, height: 40, fit: BoxFit.cover)),
                    ],
                  ],
                ),
                if (saving) ...[
                  const SizedBox(height: 12),
                  MatrixProgress(value: percent! / 100, colors: Blend.saving),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    // Empty: the unlit row beside Paste link, the tray the first save fills.
                    if (empty) ...[
                      const Expanded(child: MatrixProgress(value: 0, colors: Blend.saving)),
                      const SizedBox(width: 16),
                    ] else
                      const Spacer(),
                    Container(
                      height: 36,
                      constraints: const BoxConstraints(minWidth: 48),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Tone.surface2, borderRadius: BorderRadius.circular(12), border: Border.all(color: Tone.control)),
                      child: Text('Paste link', style: Txt.button.copyWith(fontSize: 14, fontWeight: FontWeight.w500, color: Tone.text)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A home screen: dark wallpaper, the widget across four cells, app icons below.
class HomeScreenMock extends StatelessWidget {
  const HomeScreenMock({super.key, required this.widget});

  final Widget widget;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF1B1A20),
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('12:48', style: TextStyle(fontFamily: fontUi, fontSize: 56, fontWeight: FontWeight.w400, color: Tone.text, height: 1)),
            const SizedBox(height: 6),
            const Text('Wednesday, 9 December', style: TextStyle(fontFamily: fontUi, fontSize: 15, color: Tone.text2)),
            const SizedBox(height: 28),
            widget,
            const SizedBox(height: 28),
            for (var row = 0; row < 2; row++) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (var i = 0; i < 4; i++)
                    Container(
                      width: 54,
                      height: 54,
                      decoration: const BoxDecoration(color: Color(0xFF2E2C35), shape: BoxShape.circle),
                    ),
                ],
              ),
              const SizedBox(height: 24),
            ],
          ],
        ),
      ),
    ),
  );
}
