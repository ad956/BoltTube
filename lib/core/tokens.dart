import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Colour roles. Black page, neutral near-black surfaces, one lilac accent for
/// actions, progress and selection. Contrast ratios against the page are noted.
abstract final class Tone {
  static const page = Color(0xFF000000);
  static const surface1 = Color(0xFF0E0E10); // sheets, the nav bar, cards
  static const surface2 = Color(0xFF17171A); // fields, grouped rows
  static const surface3 = Color(0xFF212126); // pressed, selected segment
  static const well = Color(0xFF1A1A1A); // icon and thumbnail wells: neutral, the glyph carries the colour

  /// Dividers only (1.4:1). Never the only edge of something tappable.
  static const hairline = Color(0xFF28272D);

  /// Edges of fields and unselected controls (3.3:1 on the page, 3.0 on surface1).
  static const control = Color(0xFF64626E);

  static const text = Color(0xFFF3F2F6); // 18.8
  static const text2 = Color(0xFFA6A3B0); // 8.5
  static const text3 = Color(0xFF8F8C9B); // 6.4, 4.9 on surface3

  /// Primary actions and selected controls: solid off-white with a black label (19.6:1).
  static const primary = Color(0xFFF3F2F6);
  static const onPrimary = Color(0xFF000000);

  static const accent = Color(0xFFC6A8FF); // 10.5
  static const onAccent = Color(0xFF140A2E); // 9.4 on accent
  static const track = Color(0xFF2C2A33);

  // The other accents. Each has one job (see [Hue]); all are 9:1 or better on the
  // page and carry the dark label at 8.5:1 or better.
  static const sky = Color(0xFF7CC4FF); // 11.2
  static const mint = Color(0xFF6FE3B4); // 13.3
  static const coral = Color(0xFFFF8C9E); // 9.5
  static const sun = Color(0xFFFFD36E); // 14.8

  static const success = mint;
  static const warning = sun;
  static const error = coral;

  /// Warm off-white for lit pixels on the splash.
  static const chalk = Color(0xFFECE9F3);
}

/// What each colour means, so the same colour never says two things on one screen.
abstract final class Hue {
  static const video = Tone.sky;
  static const audio = Tone.accent;
  static const converted = Tone.mint;
  static const saving = Tone.sky;
  static const done = Tone.mint;
  static const failed = Tone.coral;
  static const paused = Tone.sun;
}

/// Each state owns a two-stop gradient. It shows only as a 2 px top edge on a
/// flat neutral card, and on the dot bar, so states differ by colour family.
abstract final class Blend {
  /// Lilac to sky belongs to saving only. Primary actions are solid off-white
  /// with a black label (see PrimaryButton), so actions never look like a state.
  static const saving = [Color(0xFFC6A8FF), Color(0xFF7CC4FF)]; // lilac → sky
  static const done = [Color(0xFF6EE7B7), Color(0xFFA7F3D0)]; // mint → pale mint, no lime
  static const failed = [Color(0xFFFB7185), Color(0xFFF472B6)]; // coral → pink, no orange
  static const paused = [Color(0xFFFCD34D), Color(0xFFFDE68A)]; // yellow only
  static const mark = [Tone.accent, Tone.sky]; // top to bottom; the tip is mint

  static LinearGradient edge(List<Color> c) => LinearGradient(colors: c);
}

abstract final class Corner {
  static const field = 14.0;
  static const card = 18.0;
  static const thumb = 8.0;
  static const sheet = 22.0;
}

const fontUi = 'Geist';
const fontMono = 'GeistMono';
const _tab = [FontFeature.tabularFigures()];

/// Geist for words, Geist Mono for sizes, speeds, times.
abstract final class Txt {
  static const title = TextStyle(fontFamily: fontUi, fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.4, height: 1.15, color: Tone.text);
  static const heading = TextStyle(fontFamily: fontUi, fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.1, color: Tone.text);
  static const rowTitle = TextStyle(fontFamily: fontUi, fontSize: 15, fontWeight: FontWeight.w500, height: 1.25, color: Tone.text);
  static const body = TextStyle(fontFamily: fontUi, fontSize: 14, fontWeight: FontWeight.w400, height: 1.4, color: Tone.text2);
  static const label = TextStyle(fontFamily: fontUi, fontSize: 13, fontWeight: FontWeight.w500, color: Tone.text2, fontFeatures: _tab);
  static const caption = TextStyle(fontFamily: fontUi, fontSize: 12, fontWeight: FontWeight.w500, color: Tone.text3, fontFeatures: _tab);
  static const button = TextStyle(fontFamily: fontUi, fontSize: 15, fontWeight: FontWeight.w600, color: Tone.onAccent, fontFeatures: _tab);

  static const data = TextStyle(fontFamily: fontMono, fontSize: 13, fontWeight: FontWeight.w400, color: Tone.text2, fontFeatures: _tab);
  static const dataSmall = TextStyle(fontFamily: fontMono, fontSize: 11.5, fontWeight: FontWeight.w400, color: Tone.text3, fontFeatures: _tab);
  static const dataLarge = TextStyle(fontFamily: fontMono, fontSize: 20, fontWeight: FontWeight.w500, letterSpacing: -0.4, color: Tone.text, fontFeatures: _tab);
  static const eta = TextStyle(fontFamily: fontMono, fontSize: 40, fontWeight: FontWeight.w500, letterSpacing: -0.6, height: 1, color: Tone.text, fontFeatures: _tab);
  static const tag = TextStyle(fontFamily: fontMono, fontSize: 10.5, fontWeight: FontWeight.w500, letterSpacing: 0.8, color: Tone.text3);
}

/// WCAG 2.x contrast ratio between two opaque colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
