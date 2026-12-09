import 'dart:typed_data';

import 'package:flutter/painting.dart';

import 'tokens.dart';

/// The thumbnail's main colour, from raw RGBA pixels (a small decode is enough).
///
/// Pixels are binned by hue into 24 buckets, weighted by how colourful they
/// are, so a grey sky does not outvote a small red coat. Returns null when the
/// picture is close to grey, which keeps the default lilac.
Color? dominantColour(Uint8List rgba) {
  const buckets = 24;
  final weight = List<double>.filled(buckets, 0);
  final r = List<double>.filled(buckets, 0), g = List<double>.filled(buckets, 0), b = List<double>.filled(buckets, 0);
  var pixels = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    pixels++;
    final c = Color.fromARGB(255, rgba[i], rgba[i + 1], rgba[i + 2]);
    final hsl = HSLColor.fromColor(c);
    if (hsl.lightness < 0.1 || hsl.lightness > 0.94) continue;
    // Saturation in HSL is high for near-black pixels, so damp the extremes.
    final w = hsl.saturation * (1 - (hsl.lightness - 0.5).abs() * 1.6).clamp(0.0, 1.0);
    if (w < 0.08) continue;
    final k = (hsl.hue / 360 * buckets).floor() % buckets;
    weight[k] += w;
    r[k] += rgba[i] * w;
    g[k] += rgba[i + 1] * w;
    b[k] += rgba[i + 2] * w;
  }
  if (pixels == 0) return null;
  var best = 0;
  for (var k = 1; k < buckets; k++) {
    if (weight[k] > weight[best]) best = k;
  }
  // Less than about 6 % of the picture carries colour: treat it as grey.
  if (weight[best] < pixels * 0.06 * 0.35) return null;
  final w = weight[best];
  return Color.fromARGB(255, (r[best] / w).round(), (g[best] / w).round(), (b[best] / w).round());
}

/// Hues that would read as a state or break the palette: orange, brown and
/// amber (and the yellow of paused) lose all colour; reds and pinks,
/// which sit next to failed, lose half.
bool isWarmHue(double hue) => hue >= 12 && hue <= 62;

/// Turns a thumbnail colour into the muted accent the card and player use.
///
/// The result is always light enough for 4.5:1 on [Tone.surface1], so it can
/// even carry small text; the saturation is capped so it stays an accent.
Color clampTint(Color c) {
  final hsl = HSLColor.fromColor(c);
  var sat = hsl.saturation.clamp(0.0, 0.5);
  if (isWarmHue(hsl.hue)) {
    // Fully neutral: even a trace of warmth reads as brown on black.
    sat = 0;
  } else if (hsl.hue >= 330 || hsl.hue < 12) {
    sat *= 0.5;
  }
  // Near-grey results sit lighter, so lit dots still read as lit, not idle.
  var out = HSLColor.fromAHSL(1, hsl.hue, sat, sat < 0.1 ? 0.84 : 0.72);
  // Blues are dark for their lightness; raise until the contrast holds.
  for (var l = 0.72; contrast(out.toColor(), Tone.surface1) < 4.5 && l < 0.95; l += 0.02) {
    out = out.withLightness(l);
  }
  return out.toColor();
}

/// The saving gradient for a tinted card: the tint into a paler copy of itself.
List<Color> tintBlend(Color tint) => [tint, Color.lerp(tint, Tone.text, 0.4)!];
