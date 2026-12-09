String formatBytes(num? bytes, {bool approx = false}) {
  if (bytes == null || bytes <= 0) return 'Size unknown';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 100 || unit == 0 ? 0 : 1;
  return '${approx ? '~' : ''}${value.toStringAsFixed(digits)} ${units[unit]}';
}

String formatDuration(int? seconds) {
  if (seconds == null || seconds < 0) return '';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

String formatSpeed(int? bps) {
  if (bps == null || bps <= 0) return '';
  return '${formatBytes(bps)}/s';
}

String formatEta(int? seconds) {
  if (seconds == null || seconds <= 0) return '';
  return '${formatDuration(seconds)} left';
}

/// "Today", "Yesterday", "3 days ago", then a short date.
String formatRelativeDay(DateTime when, {DateTime? now}) {
  final today = _day(now ?? DateTime.now());
  final days = today.difference(_day(when)).inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${when.day} ${months[when.month - 1]}';
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// A short site name from a link, e.g. "youtube" for https://youtu.be/x.
String siteOf(String url) {
  final host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  final clean = host.replaceFirst(RegExp(r'^(www|m|music|mobile)\.'), '');
  const aliases = {
    'youtu.be': 'youtube',
    'x.com': 'x',
    'twitter.com': 'x',
    'instagr.am': 'instagram',
    'redd.it': 'reddit',
  };
  if (aliases.containsKey(clean)) return aliases[clean]!;
  final parts = clean.split('.');
  return parts.length >= 2 ? parts[parts.length - 2] : clean;
}

String siteLabel(String site) => switch (site) {
  'youtube' => 'YouTube',
  'x' => 'X',
  'soundcloud' => 'SoundCloud',
  '' => 'Link',
  _ => site[0].toUpperCase() + site.substring(1),
};

final _urlPattern = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

/// The first http(s) link in [text], or null.
String? findUrl(String? text) => text == null ? null : _urlPattern.firstMatch(text)?.group(0);

/// Every http(s) link in [text], in order, each once.
List<String> findUrls(String? text) =>
    text == null ? const [] : {for (final m in _urlPattern.allMatches(text)) m.group(0)!.replaceFirst(RegExp(r'[.,;)\]]+$'), '')}.toList();

/// A link to a list rather than one video: a YouTube playlist (a watch link
/// with `list=` plays one video, so it counts only without `v=`), a channel's
/// videos, or a SoundCloud set.
bool isPlaylistUrl(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null) return false;
  final path = u.path.toLowerCase();
  final site = siteOf(url);
  if (site == 'youtube') {
    if (path.startsWith('/playlist')) return true;
    if (u.queryParameters.containsKey('list') && !u.queryParameters.containsKey('v') && !path.startsWith('/shorts')) return true;
    return RegExp(r'^/(@[^/]+|c/[^/]+|channel/[^/]+|user/[^/]+)/(videos|shorts|streams|playlists)/?$').hasMatch(path);
  }
  if (site == 'soundcloud') return path.contains('/sets/');
  return false;
}

/// Joins facts with " · " so a line only ever breaks between facts, never
/// inside one ("24 fps" stays whole).
String joinFacts(Iterable<String> parts) => parts.where((p) => p.isNotEmpty).map((p) => p.replaceAll(' ', '\u00A0')).join(' · ');
