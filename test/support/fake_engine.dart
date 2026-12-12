import 'dart:convert';

import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/bridge/engine.g.dart' show EngineApi;
import 'package:bolttube/data/app_state.dart';
import 'package:bolttube/data/haptics.dart';
import 'package:bolttube/data/models.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An engine that answers from memory, for tests and screen renders.
class FakeEngineApi implements EngineApi {
  FakeEngineApi({this.info, this.infoError, this.jobs = const []});

  Map<String, dynamic>? info;
  PlatformException? infoError;
  List<JobUpdate> jobs;
  final enqueued = <DownloadSpec>[];
  final paused = <String>[];
  final canceled = <String>[];
  final deleted = <String>[];
  int inits = 0;

  @override
  Future<String> init() async {
    inits++;
    return '2026.11.23';
  }

  @override
  Future<String> fetchInfo(String url) async {
    if (infoError != null) throw infoError!;
    return jsonEncode(info ?? sampleInfo());
  }

  @override
  Future<String> enqueue(DownloadSpec spec) async {
    enqueued.add(spec);
    return spec.jobId;
  }

  /// yt-dlp's flat listing for [fetchPlaylist]; null answers like a single video.
  Map<String, dynamic>? playlist;
  int? slots;
  Uint8List? envelope;

  /// gallery-dl's `--dump-json` messages for [fetchGallery]; null finds nothing.
  List<dynamic>? gallery;

  @override
  Future<String> fetchGallery(String url) async {
    if (gallery == null) throw PlatformException(code: 'engine', message: 'ERROR: Unsupported URL: $url');
    return jsonEncode(gallery);
  }

  @override
  Future<String> fetchPlaylist(String url) async => jsonEncode(playlist ?? info ?? sampleInfo());

  @override
  Future<void> setParallel(int slots) async => this.slots = slots;

  @override
  Future<Uint8List?> loudness(String jobId, String uri) async => envelope;

  @override
  Future<void> pause(String jobId) async => paused.add(jobId);

  @override
  Future<void> cancel(String jobId) async => canceled.add(jobId);

  @override
  Future<List<JobUpdate>> listJobs() async => jobs;

  @override
  Future<String> updateEngine() async => '2026.12.01';

  @override
  Future<String?> takePendingSharedUrl() async => null;

  @override
  Future<void> requestNotifications() async {}

  @override
  Future<void> openFile(String uri) async {}

  @override
  Future<void> shareFiles(List<String> uris) async {}

  @override
  Future<bool> deleteFile(String uri) async {
    deleted.add(uri);
    return true;
  }

  @override
  Future<bool> fileExists(String uri) async => !uri.contains('missing');

  @override
  Future<List<int>> storageBytes() async => [41 * 1024 * 1024 * 1024, 128 * 1024 * 1024 * 1024];

  @override
  Future<void> openStorageSettings() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records the buzzes instead of making them, and never leaves a timer running.
class SilentHaptics extends Haptics {
  final log = <String>[];

  @override
  Future<void> started() async => log.add('start');

  @override
  Future<void> saved() async => log.add('saved');
}

/// yt-dlp-shaped info for Sintel (Blender Foundation, CC BY 3.0).
Map<String, dynamic> sampleInfo() => {
  'title': 'Sintel',
  'uploader': 'Blender Studio',
  'duration': 888,
  'extractor_key': 'Youtube',
  'webpage_url': 'https://www.youtube.com/watch?v=eRsGyueVLvQ',
  'formats': [
    {'format_id': '140', 'ext': 'm4a', 'vcodec': 'none', 'acodec': 'mp4a.40.2', 'abr': 129.5, 'filesize': 14370000},
    {'format_id': '251', 'ext': 'webm', 'vcodec': 'none', 'acodec': 'opus', 'abr': 141.2, 'filesize': 15660000},
    {'format_id': '401', 'ext': 'mp4', 'vcodec': 'av01.0.12M.08', 'acodec': 'none', 'height': 2160, 'fps': 24, 'tbr': 9800, 'filesize': 1088000000},
    {'format_id': '313', 'ext': 'webm', 'vcodec': 'vp9', 'acodec': 'none', 'height': 2160, 'fps': 24, 'tbr': 12400, 'filesize_approx': 1376000000},
    {'format_id': '400', 'ext': 'mp4', 'vcodec': 'av01.0.12M.08', 'acodec': 'none', 'height': 1440, 'fps': 24, 'tbr': 5100, 'filesize': 566000000},
    {'format_id': '137', 'ext': 'mp4', 'vcodec': 'avc1.640028', 'acodec': 'none', 'height': 1080, 'fps': 24, 'tbr': 3700, 'filesize': 410600000},
    {'format_id': '248', 'ext': 'webm', 'vcodec': 'vp9', 'acodec': 'none', 'height': 1080, 'fps': 24, 'tbr': 2600, 'filesize': 288500000},
    {'format_id': '136', 'ext': 'mp4', 'vcodec': 'avc1.4d401f', 'acodec': 'none', 'height': 720, 'fps': 24, 'tbr': 1900, 'filesize': 210800000},
    {'format_id': '135', 'ext': 'mp4', 'vcodec': 'avc1.4d401e', 'acodec': 'none', 'height': 480, 'fps': 24, 'tbr': 960, 'filesize': 106500000},
    {'format_id': '18', 'ext': 'mp4', 'vcodec': 'avc1.42001E', 'acodec': 'mp4a.40.2', 'height': 360, 'fps': 24, 'tbr': 520, 'filesize_approx': 57700000},
    {'format_id': 'sb0', 'ext': 'mhtml', 'vcodec': 'none', 'acodec': 'none', 'format_note': 'storyboard', 'protocol': 'mhtml'},
  ],
};

/// Saved and running downloads of Blender's open movies.
List<DownloadRecord> sampleRecords(DateTime now) {
  DownloadRecord saved(String title, MediaKind kind, String quality, int mb, Duration ago, {String ext = 'mp4', String site = 'youtube', bool missing = false, int? secs}) =>
      DownloadRecord(
        durationSec: secs,
        id: title.toLowerCase().replaceAll(' ', '-'),
        // Sintel keeps its real link, so a copied Sintel link reads "Already saved".
        url: title == 'Sintel' ? 'https://www.youtube.com/watch?v=eRsGyueVLvQ' : 'https://example.org/${title.hashCode}',
        site: site,
        title: title,
        kind: kind,
        qualityLabel: quality,
        selector: 'b',
        createdAt: now.subtract(ago),
        finishedAt: now.subtract(ago),
        uploader: 'Blender Studio',
        state: JobState.done,
        percent: 100,
        mediaUri: missing ? 'content://media/missing/1' : 'content://media/external/video/media/${title.hashCode}',
        fileName: '$title.$ext',
        folder: kind == MediaKind.video ? 'Movies/BoltTube' : 'Music/BoltTube',
        sizeBytes: mb * 1024 * 1024,
      );

  return [
    DownloadRecord(
      id: 'agent-327',
      url: 'https://vimeo.com/226914521',
      site: 'vimeo',
      title: 'Agent 327: Operation Barbershop',
      kind: MediaKind.video,
      qualityLabel: '1080p',
      selector: 'b',
      createdAt: now,
      state: JobState.downloading,
      percent: 62,
      speedBps: 3250000,
      etaSec: 42,
      expectedBytes: 238 * 1024 * 1024,
    ),
    DownloadRecord(
      id: 'spring',
      url: 'https://www.youtube.com/watch?v=WhWc3b3KhnY',
      site: 'youtube',
      title: 'Spring',
      kind: MediaKind.video,
      qualityLabel: '4K',
      selector: 'b',
      createdAt: now,
      state: JobState.queued,
      expectedBytes: 1210 * 1024 * 1024,
    ),
    DownloadRecord(
      id: 'charge-score',
      url: 'https://soundcloud.com/blender/charge',
      site: 'soundcloud',
      title: 'Charge, original score',
      kind: MediaKind.audio,
      qualityLabel: 'MP3 · 320 kbps',
      selector: 'ba',
      createdAt: now,
      state: JobState.paused,
      percent: 35,
      expectedBytes: 9 * 1024 * 1024,
    ),
    DownloadRecord(
      id: 'elephants-dream',
      url: 'https://example.org/elephants',
      site: 'youtube',
      title: 'Elephants Dream',
      kind: MediaKind.video,
      qualityLabel: '1080p',
      selector: 'b',
      createdAt: now,
      state: JobState.failed,
      error: "ERROR: [youtube] x: Sign in to confirm you're not a bot.",
    ),
    saved('Sintel', MediaKind.video, '1080p', 405, const Duration(hours: 2), secs: 888),
    saved('Big Buck Bunny', MediaKind.video, '4K', 1210, const Duration(hours: 20), site: 'vimeo', secs: 596),
    saved('Sprite Fright soundtrack', MediaKind.audio, 'M4A', 9, const Duration(days: 1, hours: 3), ext: 'm4a', site: 'soundcloud', secs: 214),
    saved('Tears of Steel', MediaKind.video, '720p', 365, const Duration(days: 3), secs: 734),
    saved('Cosmos Laundromat', MediaKind.video, '1080p', 802, const Duration(days: 6), missing: true, secs: 730),
    saved('Sintel, main theme', MediaKind.audio, 'MP3', 6, const Duration(days: 12), ext: 'mp3', site: 'soundcloud', secs: 192),
  ];
}

/// The website's sample: Blender's open movies from Vimeo, SoundCloud and
/// direct links, no YouTube source and no missing file. The one saving job
/// shows 62% · 0:42 · 3.1 MB/s, as the hero card; the shade uses its own
/// numbers (see test/r5_site_test.dart).
List<DownloadRecord> siteRecords(DateTime now) {
  DownloadRecord saved(String id, String title, MediaKind kind, String quality, int mb, Duration ago, String site, String url, int secs, {String ext = 'mp4', String uploader = 'Blender Studio'}) =>
      DownloadRecord(
        id: id,
        url: url,
        site: site,
        title: title,
        kind: kind,
        qualityLabel: quality,
        selector: 'b',
        createdAt: now.subtract(ago),
        finishedAt: now.subtract(ago),
        uploader: uploader,
        durationSec: secs,
        state: JobState.done,
        percent: 100,
        mediaUri: 'content://media/external/video/media/${id.hashCode}',
        fileName: '$title.$ext',
        folder: kind == MediaKind.video ? 'Movies/BoltTube' : 'Music/BoltTube',
        sizeBytes: mb * 1024 * 1024,
      );
  return [
    DownloadRecord(
      id: 'agent-327',
      url: 'https://vimeo.com/226914521',
      site: 'vimeo',
      title: 'Agent 327: Operation Barbershop',
      kind: MediaKind.video,
      qualityLabel: '1080p',
      selector: 'b',
      createdAt: now,
      uploader: 'Blender Studio',
      state: JobState.downloading,
      percent: 62,
      speedBps: 3250000,
      etaSec: 42,
      expectedBytes: 238 * 1024 * 1024,
    ),
    saved('sintel', 'Sintel', MediaKind.video, '1080p', 405, const Duration(hours: 2), 'vimeo', 'https://vimeo.com/1084537', 888),
    saved('big-buck-bunny', 'Big Buck Bunny', MediaKind.video, '4K', 1210, const Duration(hours: 20), 'blender', 'https://download.blender.org/peach/bigbuckbunny_movies/', 596),
    saved('sprite-fright', 'Sprite Fright soundtrack', MediaKind.audio, 'M4A', 9, const Duration(days: 1, hours: 3), 'soundcloud', 'https://soundcloud.com/blender/sprite-fright', 214, ext: 'm4a'),
    saved('tears-of-steel', 'Tears of Steel', MediaKind.video, '720p', 365, const Duration(days: 3), 'vimeo', 'https://vimeo.com/61487989', 734),
    saved('elephants-dream', 'Elephants Dream', MediaKind.video, '1080p', 515, const Duration(days: 5), 'blender', 'https://download.blender.org/ED/', 654),
    saved('sintel-theme', 'Sintel, main theme', MediaKind.audio, 'MP3', 6, const Duration(days: 12), 'soundcloud', 'https://soundcloud.com/blender/sintel-theme', 192, ext: 'mp3', uploader: 'Jan Morgenstern'),
  ];
}

Future<AppState> fakeState({
  FakeEngineApi? api,
  List<DownloadRecord> records = const [],
  bool onboarded = true,
  Haptics? haptics,
}) async {
  SharedPreferences.setMockInitialValues({
    'downloads': jsonEncode(records.map((r) => r.toJson()).toList()),
    'settings': jsonEncode((AppSettings(onboarded: onboarded)..sitePrefs['youtube'] = 'v1080p').toJson()),
  });
  final engineApi = api ?? FakeEngineApi(jobs: [
    for (final r in records.where((r) => r.isActive))
      JobUpdate(jobId: r.id, state: r.state, percent: r.percent, etaSec: r.etaSec, speedBps: r.speedBps),
  ]);
  final state = AppState(
    engine: Engine(api: engineApi),
    prefs: await SharedPreferences.getInstance(),
    cacheThumbnails: false,
    haptics: haptics ?? SilentHaptics(),
  );
  await state.load();
  return state;
}
