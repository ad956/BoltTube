import 'package:bolttube/core/errors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cases = <String, ErrorCode>{
    "ERROR: [youtube] aqz-KE-bpKQ: Sign in to confirm you're not a bot. "
            'Use --cookies-from-browser or --cookies for the authentication.':
        ErrorCode.botCheck,
    'ERROR: unable to download video data: HTTP Error 403: Forbidden':
        ErrorCode.siteChanged,
    'WARNING: [youtube] nsig extraction failed: Some formats may be missing':
        ErrorCode.siteChanged,
    'ERROR: [youtube] aqz-KE-bpKQ: Requested format is not available. '
            'Use --list-formats for a list of available formats':
        ErrorCode.siteChanged,
    'ERROR: [youtube] aqz-KE-bpKQ: Private video. Sign in if you have been '
            'granted access to this video':
        ErrorCode.unavailable,
    'ERROR: [youtube] aqz-KE-bpKQ: Video unavailable': ErrorCode.unavailable,
    'ERROR: [vimeo] 1084537: This video is DRM protected': ErrorCode.drm,
    'ERROR: [Instagram] C1a2b3: Requested content is not available, '
            'rate-limit reached or login required':
        ErrorCode.loginRequired,
    'ERROR: Unsupported URL: https://example.com/clip':
        ErrorCode.unsupported,
    'ERROR: unable to write data: [Errno 28] No space left on device':
        ErrorCode.noSpace,
    'ERROR: [generic] Unable to download webpage: <urlopen error [Errno 7] '
            'No address associated with hostname>':
        ErrorCode.network,
    'ERROR: something new and strange': ErrorCode.unknown,
  };

  cases.forEach((raw, code) {
    test('maps ${code.name}: $raw', () {
      expect(mapEngineError(raw).code, code);
    });
  });

  test('detail is the last ERROR line, not a warning', () {
    final error = mapEngineError(
      'WARNING: [youtube] falling back\n'
      'ERROR: [youtube] x: Video unavailable\n'
      'WARNING: trailing note\n',
    );
    expect(error.detail, 'ERROR: [youtube] x: Video unavailable');
    expect(error.fix, ErrorFix.none);
  });

  test('site changes offer an engine update', () {
    expect(
      mapEngineError('HTTP Error 403: Forbidden').fix,
      ErrorFix.updateEngine,
    );
  });
}
