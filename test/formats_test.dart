import 'package:bolttube/core/presets.dart';
import 'package:bolttube/core/qualities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('portrait videos are labelled by their short side', () {
    final options = videoOptions([
      {'format_id': 'v', 'ext': 'mp4', 'vcodec': 'avc1', 'acodec': 'none', 'width': 1080, 'height': 1920, 'fps': 30, 'filesize': 10},
      {'format_id': 'a', 'ext': 'm4a', 'vcodec': 'none', 'acodec': 'mp4a', 'filesize': 2},
    ], 60);
    expect(options.single.label, '1080p');
    expect(options.single.selector, 'v+a/b[height<=1920]/b');
    expect(options.single.sizeBytes, 12);
  });

  test('4K and 8K get their common names', () {
    final options = videoOptions([
      {'format_id': '1', 'ext': 'webm', 'vcodec': 'vp9', 'acodec': 'none', 'width': 3840, 'height': 2160},
      {'format_id': '2', 'ext': 'webm', 'vcodec': 'vp9', 'acodec': 'none', 'width': 7680, 'height': 4320},
    ], 60);
    expect(options.map((o) => o.label), ['8K', '4K']);
  });

  test('length caps only mention cutting when the video is longer', () {
    final story = presetById('ig_story')!;
    expect(story.lengthNote(45), isNull);
    expect(story.lengthNote(300), 'Keeps the first 60 seconds');
    expect(presetById('ig_reels')!.lengthNote(3000), isNull);
  });
}
