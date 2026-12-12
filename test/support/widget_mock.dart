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
    final (chip, chipColor) = saving ? ('SAVING', const Color(0xFFC6A8FF)) : last ? ('LAST SAVED', const Color(0xFF6EE7B7)) : (null, null);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111114),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF2A2930)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 20,
            child: Row(
              children: [
                const SizedBox(width: 11, height: 15, child: WidgetBolt()),
                const SizedBox(width: 7),
                Text(appName, style: Txt.rowTitle.copyWith(fontSize: 13, height: 1)),
                const Spacer(),
                if (chip != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: chipColor!.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(10)),
                    child: Text(chip, style: Txt.tag.copyWith(fontSize: 10, color: chipColor, letterSpacing: 0.8, height: 1.2)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: still != null && !empty
                    ? Image.file(File(still!), width: 82, height: 46, fit: BoxFit.cover)
                    : Container(width: 82, height: 46, color: const Color(0xFF1C1B22), alignment: Alignment.center, child: const SizedBox(width: 15, height: 20, child: WidgetBolt())),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title ?? lastTitle ?? 'Save a video', maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.rowTitle.copyWith(fontSize: 15)),
                    if (empty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('Copy a link, then tap Paste link', maxLines: 2, style: Txt.body.copyWith(fontSize: 12.5, height: 1.3)),
                      )
                    else ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (saving && eta != null) ...[DotDigits(eta!, pixel: 18 / 6.25, ghost: false), const SizedBox(width: 8)],
                          Flexible(
                            child: Text(
                              saving ? 'LEFT · ${percent!.toInt()}%' : [lastSize!.toUpperCase(), ?lastAgo].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Txt.tag.copyWith(color: saving ? Tone.text2 : Tone.text3, letterSpacing: 0.84),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (saving) ...[
                Expanded(child: MatrixProgress(value: percent! / 100, colors: Blend.saving)),
                const SizedBox(width: 14),
              ] else
                const Spacer(),
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Tone.text, borderRadius: BorderRadius.circular(18)),
                child: Text('Paste link', style: Txt.button.copyWith(fontSize: 14, fontWeight: FontWeight.w500, color: const Color(0xFF0B0B0D))),
              ),
            ],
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
