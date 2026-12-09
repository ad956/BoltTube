import 'package:flutter/material.dart';

import 'tokens.dart';

export 'tokens.dart';

/// Sampled from the approved reference: near-black page, a violet glow that deepens from
/// #200643 to #9F56FB, lilac #D5BCFF highlights and white glyphs with black ink outlines.
abstract final class Palette {
  static const page = Color(0xFF07080C);
  static const grid = Color(0xFF26222E); // perspective grid lines
  static const deep = Color(0xFF200643);
  static const mid = Color(0xFF561D9E);
  static const bright = Color(0xFF9F56FB);
  static const lilac = Color(0xFFD5BCFF);
  static const ink = Color(0xFF0A0A0C);
  static const glyph = Color(0xFFF6F3FB);
  static const glowTop = Color(0xFF200643);
  static const glowMid = Color(0xFF0E0A18);
  static const cardTop = Color(0xFF1A1526);
  static const cardBottom = Color(0xFF100E15);
  static const surface = Color(0xFF131119);
  static const glass = Color(0xD9120F19); // rows over the backdrop
  static const rim = Color(0xB3E4D6FF); // thick frame around thumbnails, as on the reference
  static const surfaceHigh = Color(0xFF1E1A27);
  static const selected = Color(0xFF2C2240);
  static const outline = Color(0x2ED5BCFF); // lilac rim
  static const divider = Color(0xFF221E2B);
  static const accent = Color(0xFF9F56FB);
  static const accentText = Color(0xFFC6A4FF);
  static const accentDeep = Color(0xFF561D9E);
  static const lavender = lilac;
  static const text = Color(0xFFFFFFFF);
  static const textSoft = Color(0xFFBDB4CC);
  static const textMuted = Color(0xFF7D7590);
  static const overline = Color(0xFFA99BC4);
  static const success = Color(0xFF4ADE9A);
  static const warning = Color(0xFFF5C451);
  static const danger = Color(0xFFFF6B81);
  static const info = Color(0xFF6EA8FF);

  /// Thumbnail placeholder tints: violet family plus two cool neighbours.
  static const tints = <Color>[
    Color(0xFF3A1A6E),
    Color(0xFF26206A),
    Color(0xFF4B1F6B),
    Color(0xFF1C2E5E),
    Color(0xFF2E2440),
  ];

  static Color tintFor(String key) =>
      tints[key.codeUnits.fold<int>(0, (a, b) => a + b) % tints.length];
}

abstract final class Gradients {
  static const header = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Palette.glowTop, Palette.glowMid, Palette.page],
    stops: [0, 0.5, 1],
  );

  /// Glass card over the backdrop.
  static const card = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xE61C1628), Color(0xE60F0D15)],
  );

  /// The icon tile: violet at the top fading to lilac, like the reference.
  static const tile = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF8A3CF5), Color(0xFFA978FF), Color(0xFFE0CCFF)],
    stops: [0, 0.55, 1],
  );

  static const accent = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF7B34F0), Palette.bright, Color(0xFFB98BFF)],
  );

  /// The reference phone screen: black at the top, violet rising from below.
  static const hero = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF0B0812), Palette.deep, Palette.mid, Color(0xFF8B48D6)],
    stops: [0, 0.38, 0.75, 1],
  );

  static LinearGradient tinted(Color tint) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color.lerp(tint, Palette.bright, 0.15)!, Color.lerp(tint, Palette.page, 0.7)!],
  );
}
abstract final class Radii {
  static const card = 24.0;
  static const group = 22.0;
  static const thumb = 14.0;
}

const _font = fontUi;

abstract final class TextStyles {
  static const display = TextStyle(
    fontFamily: _font,
    fontSize: 30,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.6,
    color: Palette.text,
    height: 1.1,
  );
  static const bigNumber = TextStyle(
    fontFamily: _font,
    fontSize: 30,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    color: Palette.text,
    height: 1.05,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const section = TextStyle(
    fontFamily: _font,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: Palette.text,
  );
  static const title = TextStyle(
    fontFamily: _font,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: Palette.text,
    height: 1.25,
  );
  static const body = TextStyle(
    fontFamily: _font,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: Palette.textSoft,
    height: 1.35,
  );
  static const label = TextStyle(
    fontFamily: _font,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: Palette.textSoft,
  );
  static const meta = TextStyle(
    fontFamily: _font,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: Palette.textMuted,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const accentMeta = TextStyle(
    fontFamily: _font,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: Palette.accentText,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const dangerMeta = TextStyle(
    fontFamily: _font,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: Palette.danger,
  );
  static const overline = TextStyle(
    fontFamily: _font,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    color: Palette.overline,
  );
  static const hello = TextStyle(
    fontFamily: _font,
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.9,
    color: Palette.text,
    height: 1.08,
  );
  static const value = TextStyle(
    fontFamily: _font,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: Palette.text,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const button = TextStyle(
    fontFamily: _font,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: Palette.text,
  );
}

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: Tone.accent,
    onPrimary: Tone.onAccent,
    secondary: Tone.accent,
    onSecondary: Tone.onAccent,
    surface: Tone.surface1,
    onSurface: Tone.text,
    onSurfaceVariant: Tone.text2,
    outline: Tone.control,
    outlineVariant: Tone.hairline,
    error: Tone.error,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: fontUi,
    scaffoldBackgroundColor: Tone.page,
    canvasColor: Tone.page,
    splashFactory: InkRipple.splashFactory,
    highlightColor: const Color(0x0FFFFFFF),
    splashColor: const Color(0x14FFFFFF),
    dividerColor: Tone.hairline,
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: Tone.accent,
      selectionColor: Color(0x55C6A8FF),
      selectionHandleColor: Tone.accent,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Tone.onPrimary : Tone.text2),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Tone.primary : Tone.surface3),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Tone.primary : Tone.control),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Tone.surface3,
      contentTextStyle: TextStyle(fontFamily: fontUi, color: Tone.text),
      actionTextColor: Tone.accent,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Tone.accent, linearTrackColor: Tone.track),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
  );
}
