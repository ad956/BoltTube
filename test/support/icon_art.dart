import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/ui/matrix.dart';
import 'package:flutter/material.dart';

/// The launcher icon as Android draws it, from the same numbers as
/// res/drawable/ic_launcher_foreground.xml: a [size] dp circle (the adaptive
/// mask shows the middle 72 of the 108-unit canvas) on black, the bolt's dots
/// at a 2.86-unit pitch (65 % of the 66-unit safe ring), radius 0.46 of the pitch.
/// [themed] draws Android's tinted version from the monochrome layer, [light]
/// its light-mode colours.
class AdaptiveIcon extends StatelessWidget {
  const AdaptiveIcon({super.key, required this.size, this.themed = false, this.light = false});

  final double size;
  final bool themed;
  final bool light;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: ClipOval(child: CustomPaint(painter: _IconPainter(themed, light))),
  );
}

/// The SVG's pitch in units of the 108-unit adaptive canvas.
const iconPitchUnits = 2.86;

class _IconPainter extends CustomPainter {
  _IconPainter(this.themed, this.light);

  final bool themed;
  final bool light;

  // Android 13's themed icons take these tones from the wallpaper; a lilac-grey
  // wallpaper is shown.
  static const darkBack = Color(0xFF2B2836), darkInk = Color(0xFFE6DFF5);
  static const lightBack = Color(0xFFE6DFF5), lightInk = Color(0xFF2B2836);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = !themed ? Colors.black : (light ? lightBack : darkBack));
    final unit = size.width / 72;
    final pitch = iconPitchUnits * unit;
    final box = Size(pitch * boltCols, pitch * boltRows);
    canvas.save();
    // The SVG centres the bolt at (54, 53.98) of 108: the canvas centre.
    canvas.translate((size.width - box.width) / 2, (size.height - box.height) / 2 - 0.02 * unit);
    BoltPainter(on: themed ? (light ? lightInk : darkInk) : null, dot: 0.46).paint(canvas, box);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IconPainter old) => old.themed != themed || old.light != light;
}

/// The status-bar and notification bolt at [size] dp, one colour, from
/// res/drawable/ic_stat_bolttube.xml: square cells 22/15 units wide on the
/// 24-unit canvas, 1 unit clear at top and bottom.
class SmallMark extends StatelessWidget {
  const SmallMark({super.key, required this.size, this.colour = Colors.white});

  final double size;
  final Color colour;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _SmallPainter(colour));
}

class _SmallPainter extends CustomPainter {
  _SmallPainter(this.colour);

  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final cell = 22 / 15 * u;
    final p = Paint()..color = colour;
    for (final d in boltDots) {
      // Columns 2-12 of the SVG's 15-wide grid.
      canvas.drawRect(Rect.fromLTWH(u + (d.$1 + 2) * cell, u + d.$2 * cell, cell, cell), p);
    }
  }

  @override
  bool shouldRepaint(_SmallPainter old) => old.colour != colour;
}

/// The widget's tag-line bolt from res/drawable/widget_mark.xml: the status
/// bar's square cells, each in the bolt's colour, 12 x 16 dp.
class WidgetBolt extends StatelessWidget {
  const WidgetBolt({super.key});

  @override
  Widget build(BuildContext context) => const CustomPaint(size: Size(12, 16), painter: _WidgetBoltPainter());
}

class _WidgetBoltPainter extends CustomPainter {
  const _WidgetBoltPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.height / boltRows;
    final ox = (size.width - cell * boltCols) / 2;
    for (final d in boltDots) {
      canvas.drawRect(Rect.fromLTWH(ox + d.$1 * cell, d.$2 * cell, cell, cell), Paint()..color = d.$3);
    }
  }

  @override
  bool shouldRepaint(_WidgetBoltPainter old) => false;
}

/// A generic app icon for the row of six: a coloured circle and a white glyph.
Widget genericIcon(double size, Color back, IconData icon) => Container(
  width: size,
  height: size,
  decoration: BoxDecoration(color: back, shape: BoxShape.circle),
  child: Icon(icon, color: Colors.white, size: size * 0.5),
);

/// The text label under the row-of-icons tiles.
TextStyle iconLabel(Color colour) => TextStyle(fontFamily: fontUi, fontSize: 12, color: colour);
