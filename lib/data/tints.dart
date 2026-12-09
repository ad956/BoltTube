import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../core/tint.dart';
import 'models.dart';

/// Accent colours taken from thumbnails, one per picture, worked out once.
class TintCache {
  TintCache({required this.onChange});

  /// Called when a colour lands, so the screens rebuild.
  final VoidCallback onChange;

  final _tints = <String, Color?>{};
  final _pending = <String, Future<Color?>>{};

  static String? _key(DownloadRecord r) => r.thumbPath ?? r.thumbUrl;

  /// The record's tint, or null while it loads, when it has no picture, or
  /// when the picture is grey. Starts the work the first time it is asked.
  Color? of(DownloadRecord r) {
    final key = _key(r);
    if (key == null) return null;
    if (_tints.containsKey(key)) return _tints[key];
    unawaited(load(r));
    return null;
  }

  Future<Color?> load(DownloadRecord r) {
    final key = _key(r);
    if (key == null) return Future.value();
    if (_tints.containsKey(key)) return Future.value(_tints[key]);
    return _pending[key] ??= _read(key).then((c) {
      _tints[key] = c;
      _pending.remove(key);
      if (c != null) onChange();
      return c;
    });
  }

  static Future<Color?> _read(String key) async {
    try {
      final Uint8List bytes;
      if (key.startsWith('http')) {
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
        try {
          final response = await (await client.getUrl(Uri.parse(key))).close();
          if (response.statusCode != 200) return null;
          bytes = await consolidateHttpClientResponseBytes(response);
        } finally {
          client.close();
        }
      } else {
        bytes = await File(key.startsWith('file://') ? Uri.parse(key).toFilePath() : key).readAsBytes();
      }
      // 32 px wide is plenty to find the main colour and costs almost nothing.
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
      final image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      final c = data == null ? null : dominantColour(data.buffer.asUint8List());
      return c == null ? null : clampTint(c);
    } catch (_) {
      // No picture, a broken file or no network: the card keeps the default colour.
      return null;
    }
  }
}
