import 'dart:convert';
import 'dart:io';

import '../core/brand.dart';

/// A BoltTube release published on GitHub. CI tags them `v<version>-build.<run>`.
class AppRelease {
  const AppRelease({required this.tag, required this.version, required this.build, required this.page});

  final String tag;
  final String version;

  /// The CI run that built it; 0 when the tag carries none.
  final int build;

  /// The release's page, where its APKs are.
  final String page;

  static AppRelease? fromJson(Map<String, dynamic> j) {
    final tag = j['tag_name'];
    if (tag is! String || j['draft'] == true || j['prerelease'] == true) return null;
    final m = RegExp(r'^v?(\d+(?:\.\d+)*)(?:-build\.(\d+))?$').firstMatch(tag.trim());
    if (m == null) return null;
    final page = j['html_url'];
    return AppRelease(
      tag: tag,
      version: m[1]!,
      build: int.tryParse(m[2] ?? '') ?? 0,
      // Only a page on GitHub itself is opened.
      page: page is String && page.startsWith('https://github.com/') ? page : '$sourceUrl/releases/latest',
    );
  }

  Map<String, dynamic> toJson() => {'tag_name': tag, 'html_url': page};

  /// Newer than the copy running: a higher version, or the same version from
  /// a later build. A copy built by hand has no build number, so it goes by
  /// version alone.
  bool newerThan(String version, int build) {
    final c = compareVersions(this.version, version);
    if (c != 0) return c > 0;
    return build > 0 && this.build > build;
  }

  /// How the release is named to people: its version, and the build when the
  /// version alone does not tell it apart.
  String label(String current) => version == current && build > 0 ? '$version (build $build)' : version;
}

/// Compares dotted versions part by part, so 0.10.0 is newer than 0.9.0.
int compareVersions(String a, String b) {
  final x = a.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final y = b.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  for (var i = 0; i < x.length || i < y.length; i++) {
    final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (c != 0) return c;
  }
  return 0;
}

/// Reads the newest release from GitHub; null when offline, when GitHub says
/// no, or when there is none yet.
Future<AppRelease?> fetchLatestRelease() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client.getUrl(Uri.parse(releasesApi));
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    req.headers.set(HttpHeaders.userAgentHeader, appName);
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      await res.drain<void>();
      return null;
    }
    final j = jsonDecode(await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 15)));
    return j is Map<String, dynamic> ? AppRelease.fromJson(j) : null;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
