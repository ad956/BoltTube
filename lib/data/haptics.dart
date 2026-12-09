import 'package:flutter/services.dart';

/// The two buzzes: a light tick as a download starts and the first dot
/// lights, and a double tap as it is saved, in step with the done hop.
class Haptics {
  const Haptics();

  /// Gap between the two taps; the bolt's strike reaches the tip about this far apart.
  static const doubleTapGap = Duration(milliseconds: 110);

  Future<void> started() => HapticFeedback.selectionClick();

  Future<void> saved() async {
    await HapticFeedback.lightImpact();
    await Future<void>.delayed(doubleTapGap);
    await HapticFeedback.lightImpact();
  }
}
