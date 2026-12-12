import 'brand.dart';

/// What the user can do about a failed link or download.
enum ErrorFix { none, retry, updateEngine, openStorage, supportedSites }

enum ErrorCode {
  botCheck,
  siteChanged,
  unavailable,
  drm,
  loginRequired,
  unsupported,
  noSpace,
  network,
  unknown,
}

class EngineError {
  const EngineError(this.code, this.message, this.fix, this.detail);

  final ErrorCode code;
  final String message;
  final ErrorFix fix;

  /// The last error line from yt-dlp, shown under Details.
  final String detail;

  @override
  String toString() => '$code: $detail';
}

class _Rule {
  const _Rule(this.pattern, this.code, this.message, this.fix);

  final RegExp pattern;
  final ErrorCode code;
  final String message;
  final ErrorFix fix;
}

// Order matters: the first match wins, so specific messages come before generic ones.
final _rules = <_Rule>[
  _Rule(
    RegExp(r'ended without saving a file'),
    ErrorCode.unknown,
    "This file didn't save. Try again.",
    ErrorFix.retry,
  ),
  _Rule(
    RegExp(r"confirm you.re not a bot", caseSensitive: false),
    ErrorCode.botCheck,
    "YouTube wants to check you're not a bot.",
    ErrorFix.retry,
  ),
  _Rule(
    RegExp(r'\bDRM\b'),
    ErrorCode.drm,
    "This video is copy-protected and can't be saved.",
    ErrorFix.none,
  ),
  _Rule(
    RegExp(
      r'private video|video unavailable|has been removed|no longer available|'
      r'account associated with this video has been terminated',
      caseSensitive: false,
    ),
    ErrorCode.unavailable,
    'This video is private or was removed.',
    ErrorFix.none,
  ),
  _Rule(
    RegExp(
      r'instagram.*(login required|rate.?limit|log in)|'
      r'(login required|rate.?limit).*instagram',
      caseSensitive: false,
    ),
    ErrorCode.loginRequired,
    'Instagram only shows this post to signed-in users.',
    ErrorFix.none,
  ),
  _Rule(
    RegExp(
      r'HTTP Error 403|nsig extraction failed|signature extraction failed|'
      r'Requested format is not available|n challenge solving failed',
      caseSensitive: false,
    ),
    ErrorCode.siteChanged,
    'The site changed something $appName needs.',
    ErrorFix.updateEngine,
  ),
  _Rule(
    RegExp(r'Unsupported URL', caseSensitive: false),
    ErrorCode.unsupported,
    "$appName can't read links from this site.",
    ErrorFix.supportedSites,
  ),
  _Rule(
    RegExp(r'No space left|ENOSPC', caseSensitive: false),
    ErrorCode.noSpace,
    'Your phone is out of space.',
    ErrorFix.openStorage,
  ),
  _Rule(
    RegExp(
      r'Unable to download webpage|getaddrinfo|Name or service not known|'
      r'timed out|Connection (reset|refused)|Network is unreachable|'
      r'No address associated with hostname',
      caseSensitive: false,
    ),
    ErrorCode.network,
    'No connection.',
    ErrorFix.retry,
  ),
];

/// Maps raw yt-dlp output to a plain-language error.
EngineError mapEngineError(String raw) {
  final detail = _lastErrorLine(raw);
  for (final rule in _rules) {
    if (rule.pattern.hasMatch(raw)) {
      return EngineError(rule.code, rule.message, rule.fix, detail);
    }
  }
  return EngineError(
    ErrorCode.unknown,
    'Something went wrong.',
    ErrorFix.none,
    detail,
  );
}

String _lastErrorLine(String raw) {
  final lines = raw
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  final errors = lines.where((l) => l.startsWith('ERROR:'));
  if (errors.isNotEmpty) return errors.last;
  return lines.isEmpty ? raw.trim() : lines.last;
}
