import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/errors.dart';
import 'package:bolttube/core/format.dart';
import 'package:bolttube/core/qualities.dart';
import 'package:bolttube/data/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';

DownloadRecord _job(String id, JobState state, {double percent = 0}) => DownloadRecord(
  id: id,
  url: 'https://vimeo.com/$id',
  site: 'vimeo',
  title: id,
  kind: MediaKind.video,
  qualityLabel: '1080p',
  selector: 'b',
  createdAt: DateTime(2026, 12, 9),
  state: state,
  percent: percent,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('queue state', () {
    test('a progress tick moves only its row, not the whole app', () async {
      final s = await fakeState(records: [_job('a', JobState.downloading, percent: 10)]);
      await pumpEventQueue();
      final r = s.records.single;
      var app = 0, row = 0;
      s.addListener(() => app++);
      r.live.addListener(() => row++);
      s.engine.onJobUpdate(JobUpdate(jobId: 'a', state: JobState.downloading, percent: 40, etaSec: 30));
      await pumpEventQueue();
      expect(r.percent, 40);
      expect(row, 1);
      expect(app, 0);
      s.engine.onJobUpdate(JobUpdate(jobId: 'a', state: JobState.postprocessing, percent: 100));
      await pumpEventQueue();
      expect(app, 1, reason: 'a state change still reaches every screen');
    });

    test('a job that ends makes the app re-read the engine, so stuck rows move on without a restart', () async {
      final api = FakeEngineApi(jobs: [
        JobUpdate(jobId: 'a', state: JobState.downloading, percent: 0),
        JobUpdate(jobId: 'b', state: JobState.queued, percent: 0),
      ]);
      final s = await fakeState(api: api, records: [_job('a', JobState.downloading, percent: 50), _job('b', JobState.queued)]);
      await pumpEventQueue();
      // The engine moved b on (cancelled from the notification) but no event reached the app.
      api.jobs = [
        JobUpdate(jobId: 'a', state: JobState.failed, percent: 0, error: 'HTTP Error 403'),
        JobUpdate(jobId: 'b', state: JobState.canceled, percent: 0),
      ];
      s.engine.onJobUpdate(JobUpdate(jobId: 'a', state: JobState.failed, percent: 0, error: 'HTTP Error 403'));
      await pumpEventQueue();
      await s.reconcile();
      expect(s.records.firstWhere((r) => r.id == 'b').state, JobState.canceled);
      expect(s.queueItems.map((r) => r.id), ['a'], reason: 'the cancelled row leaves the queue');
    });

    test('reconcile keeps "joining" when the engine only says the worker runs', () async {
      final s = await fakeState(records: [_job('a', JobState.postprocessing, percent: 100)]);
      await pumpEventQueue();
      await s.reconcile();
      expect(s.records.single.state, JobState.postprocessing);
    });

    test('a row the engine no longer knows becomes a retry, not a stuck download', () async {
      final api = FakeEngineApi();
      final s = await fakeState(api: api, records: [_job('a', JobState.downloading, percent: 30)]);
      await pumpEventQueue();
      expect(s.records.single.state, JobState.failed);
      expect(s.records.single.error, 'Interrupted');
      await s.retry(s.records.single);
      expect(api.enqueued.single.jobId, 'a');
      expect(s.records.single.state, JobState.queued);
    });

    test('a job that finished while the app was closed gets its file back, so it plays', () async {
      final api = FakeEngineApi(jobs: [
        JobUpdate(jobId: 'a', state: JobState.done, percent: 100, mediaUri: 'content://media/external/video/media/7', fileName: 'a.mp4', folder: 'Movies/BoltTube', sizeBytes: 1000),
      ]);
      // Only "done" reached the app before: the row has no file.
      final s = await fakeState(api: api, records: [_job('a', JobState.done, percent: 100)]);
      await pumpEventQueue();
      final r = s.records.single;
      expect(r.state, JobState.done);
      expect(r.mediaUri, 'content://media/external/video/media/7');
      expect(r.fileName, 'a.mp4');
      expect(r.missing, isFalse);
    });

    test('a done row with no file that the engine no longer knows becomes a retry', () async {
      final s = await fakeState(api: FakeEngineApi(), records: [_job('a', JobState.done, percent: 100)]);
      await pumpEventQueue();
      expect(s.records.single.state, JobState.failed);
      expect(s.records.single.error, noFileError);
      expect(s.saved, isEmpty, reason: 'the Library shows only files that were saved');
    });

    test('a done row with no file whose job is still waiting shows it waiting', () async {
      final api = FakeEngineApi(jobs: [JobUpdate(jobId: 'a', state: JobState.queued, percent: 0)]);
      final s = await fakeState(api: api, records: [_job('a', JobState.done, percent: 100)]);
      await pumpEventQueue();
      expect(s.records.single.state, JobState.queued);
    });

    test('a post item the engine says saved nothing becomes a retry, not a gone file', () async {
      final api = FakeEngineApi(jobs: [JobUpdate(jobId: 'a', state: JobState.failed, percent: 0, error: noFileError)]);
      final s = await fakeState(api: api, records: [_job('a', JobState.done, percent: 100)]);
      await pumpEventQueue();
      final r = s.records.single;
      expect(r.state, JobState.failed);
      expect(s.queueItems.single.id, 'a');
      expect(mapEngineError(r.error!).message, "This file didn't save. Try again.");
    });

    test('"done" with no file never makes a saved row', () async {
      final s = await fakeState(records: [_job('a', JobState.downloading, percent: 60)]);
      await pumpEventQueue();
      s.engine.onJobUpdate(JobUpdate(jobId: 'a', state: JobState.done, percent: 100));
      await pumpEventQueue();
      expect(s.records.single.state, JobState.failed);
      expect(s.saved, isEmpty);
      s.engine.onJobUpdate(JobUpdate(jobId: 'a', state: JobState.done, percent: 100, mediaUri: 'content://media/external/images/media/9', sizeBytes: 90000));
      await pumpEventQueue();
      expect(s.records.single.state, JobState.done);
      expect(s.saved.single.sizeBytes, 90000);
    });

    test('the engine starts even when an earlier start-up step fails', () async {
      final api = _NoLink();
      final s = await fakeState(api: api);
      await pumpEventQueue();
      expect(s.engineVersion, isNotNull);
      expect(s.engineError, isNull);
    });

    test('retrying the engine starts it again without updating yt-dlp', () async {
      final api = _FailsOnce();
      final s = await fakeState(api: api);
      await pumpEventQueue();
      expect(s.engineError, isNotNull);
      await s.retryEngine();
      expect(s.engineError, isNull);
      expect(s.engineVersion, isNotNull);
      expect(api.updates, 0);
    });

    test('a start before the screen has set up the bridge waits and asks again', () async {
      final api = _NoBridgeYet(2);
      final s = await fakeState(api: api);
      await s.retryEngine();
      expect(s.engineError, isNull, reason: 'no "Engine not ready" for a bridge that was a moment late');
      expect(s.engineVersion, isNotNull);
    });

    test('reconcile survives an engine that cannot be reached', () async {
      final api = _Throwing();
      final s = await fakeState(api: api, records: [_job('a', JobState.queued)]);
      await pumpEventQueue();
      await s.reconcile();
      expect(s.records.single.state, JobState.queued);
    });

    test('parallel downloads: 1 to 3, default 2, passed to the engine', () async {
      final api = FakeEngineApi();
      final s = await fakeState(api: api);
      await pumpEventQueue();
      expect(AppSettings().parallel, 2);
      expect(AppSettings.fromJson({}).parallel, 2);
      expect(AppSettings.fromJson({'parallel': 9}).parallel, 3);
      await s.setParallel(0);
      expect(s.settings.parallel, 1);
      expect(api.slots, 1);
      await s.setParallel(3);
      expect(api.slots, 3);
    });
  });

  group('playlists and pasted lists', () {
    test('finds every link once, without trailing punctuation', () {
      expect(findUrls('a https://youtu.be/x, then https://vimeo.com/1.\nhttps://youtu.be/x'), ['https://youtu.be/x', 'https://vimeo.com/1']);
      expect(findUrls(null), isEmpty);
    });

    test('tells a playlist link from a video link', () {
      expect(isPlaylistUrl('https://www.youtube.com/playlist?list=PL123'), isTrue);
      expect(isPlaylistUrl('https://youtube.com/watch?list=PL123'), isTrue);
      expect(isPlaylistUrl('https://www.youtube.com/watch?v=abc&list=PL123'), isFalse, reason: 'plays one video');
      expect(isPlaylistUrl('https://www.youtube.com/@blender/videos'), isTrue);
      expect(isPlaylistUrl('https://soundcloud.com/blender/sets/sprite-fright'), isTrue);
      expect(isPlaylistUrl('https://vimeo.com/226914521'), isFalse);
    });

    test('a flat YouTube listing turns bare ids into links', () {
      final p = Playlist.fromJson({
        '_type': 'playlist',
        'title': 'Open movies',
        'extractor_key': 'YoutubeTab',
        'entries': [
          {'id': 'eRsGyueVLvQ', 'ie_key': 'Youtube', 'url': 'eRsGyueVLvQ', 'title': 'Sintel', 'duration': 888},
          {'url': 'https://vimeo.com/1084537', 'title': ' '},
          {'title': 'no link'},
        ],
      })!;
      expect(p.entries.map((e) => e.url), ['https://www.youtube.com/watch?v=eRsGyueVLvQ', 'https://vimeo.com/1084537']);
      expect(p.entries.first.durationSec, 888);
      expect(p.entries.last.title, 'https://vimeo.com/1084537', reason: 'a blank title falls back to the link');
      expect(Playlist.fromJson(sampleInfo()), isNull, reason: 'a single video is not a playlist');
    });

    test('reading links expands a playlist and keeps going past a bad link', () async {
      final api = _PerLink();
      final s = await fakeState(api: api);
      await pumpEventQueue();
      final (found, failed) = await s.readLinks(['https://www.youtube.com/playlist?list=PL1', 'https://bad.example/x', 'https://vimeo.com/1']);
      expect(found.map((e) => e.title), ['One', 'Two', 'Sintel']);
      expect(failed.single.$1, 'https://bad.example/x');
    });

    test('a batch queues each entry in order with one quality, paced', () async {
      final api = FakeEngineApi();
      final s = await fakeState(api: api);
      await pumpEventQueue();
      final option = batchOptions().firstWhere((o) => o.key == 'v720p');
      final made = await s.startBatch([
        PlaylistEntry(url: 'https://vimeo.com/1', title: 'One'),
        PlaylistEntry(url: 'https://vimeo.com/2', title: 'Two', durationSec: 60),
      ], option);
      expect(api.enqueued.map((e) => e.title), ['One', 'Two']);
      expect(api.enqueued.every((e) => e.formatSelector == option.selector && e.paced == true), isTrue);
      expect(s.queueItems.map((r) => r.title), ['One', 'Two'], reason: 'the list keeps the playlist order');
      expect(made.last.durationSec, 60);
    });

    test('batch qualities cap the height and keep audio as audio', () {
      final options = batchOptions();
      expect(options.where((o) => o.kind == MediaKind.video).map((o) => o.height), [2160, 1080, 720, 480]);
      expect(options.firstWhere((o) => o.key == 'v1080p').selector, contains('height<=1080'));
      expect(options.where((o) => o.kind == MediaKind.audio).every((o) => o.audioFormat != null), isTrue);
    });
  });
}

class _Throwing extends FakeEngineApi {
  @override
  Future<List<JobUpdate>> listJobs() async => throw PlatformException(code: 'engine', message: 'gone');
}

class _PerLink extends FakeEngineApi {
  @override
  Future<String> fetchPlaylist(String url) async => '{"_type":"playlist","title":"P","entries":[{"url":"https://vimeo.com/a","title":"One"},{"url":"https://vimeo.com/b","title":"Two"}]}';

  @override
  Future<String> fetchInfo(String url) async {
    if (url.contains('bad')) throw PlatformException(code: 'engine', message: 'ERROR: Unsupported URL: $url');
    return super.fetchInfo(url);
  }
}

class _NoLink extends FakeEngineApi {
  @override
  Future<String?> takePendingSharedUrl() async => throw PlatformException(code: 'channel-error', message: 'Unable to establish connection on channel.');
}

/// Like a screen that sets up the bridge only after Dart's first calls.
class _NoBridgeYet extends FakeEngineApi {
  _NoBridgeYet(this.misses);

  int misses;

  @override
  Future<String> init() async {
    if (misses > 0) {
      misses--;
      throw PlatformException(code: 'channel-error', message: 'Unable to establish connection on channel: "dev.flutter.pigeon.bolttube.EngineApi.init".');
    }
    return super.init();
  }
}

class _FailsOnce extends FakeEngineApi {
  var _failed = false;
  var updates = 0;

  @override
  Future<String> init() async {
    if (!_failed) {
      _failed = true;
      throw PlatformException(code: 'engine', message: 'failed to initialize: python');
    }
    return super.init();
  }

  @override
  Future<String> updateEngine() async {
    updates++;
    return super.updateEngine();
  }
}
