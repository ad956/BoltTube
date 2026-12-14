import 'dart:io';

import 'package:bolttube/core/brand.dart';
import 'package:bolttube/data/app_update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the version shown in the app matches pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final version = line.substring('version:'.length).trim().split('+').first;
    expect(appVersion, version);
  });

  test('a 1.0.0 release is newer than every 0.1.0 build', () {
    final r = AppRelease.fromJson({'tag_name': 'v1.0.0-build.20', 'html_url': 'https://github.com/ad956/BoltTube/releases/tag/v1.0.0-build.20'})!;
    expect(r.newerThan('0.1.0', 18), isTrue);
    expect(r.newerThan('1.0.0', 19), isTrue);
    expect(r.newerThan('1.0.0', 20), isFalse);
  });
}
