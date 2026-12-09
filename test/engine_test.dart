import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/bridge/engine.g.dart' show EngineApi;
import 'package:bolttube/core/errors.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi implements EngineApi {
  int inits = 0;
  String? infoJson;
  PlatformException? infoError;
  DownloadSpec? enqueued;

  @override
  Future<String> init() async {
    inits++;
    return '2026.11.23';
  }

  @override
  Future<String> fetchInfo(String url) async {
    if (infoError != null) throw infoError!;
    return infoJson!;
  }

  @override
  Future<String> enqueue(DownloadSpec spec) async {
    enqueued = spec;
    return 'job-1';
  }

  @override
  Future<void> openFile(String uri) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeApi api;
  late Engine engine;

  setUp(() {
    api = _FakeApi();
    engine = Engine(api: api);
  });

  tearDown(() => engine.dispose());

  test('init runs once', () async {
    final versions = await Future.wait([engine.init(), engine.init()]);
    expect(versions, ['2026.11.23', '2026.11.23']);
    expect(api.inits, 1);
  });

  test('fetchInfo parses yt-dlp JSON', () async {
    // Big Buck Bunny, (c) Blender Foundation, CC BY 3.0.
    api.infoJson = '''
      {"title": "Big Buck Bunny", "uploader": "Blender", "duration": 596.5,
       "extractor_key": "Vimeo", "webpage_url": "https://vimeo.com/1084537",
       "thumbnail": "https://example.org/bbb.jpg",
       "formats": [{"format_id": "a", "ext": "m4a"}]}
    ''';
    final info = await engine.fetchInfo('https://vimeo.com/1084537');
    expect(info.title, 'Big Buck Bunny');
    expect(info.site, 'vimeo');
    expect(info.durationSec, 597);
    expect(info.formats.single['format_id'], 'a');
  });

  test('engine failures become plain errors', () async {
    api.infoError = PlatformException(
      code: 'engine',
      message: 'ERROR: [youtube] x: Video unavailable',
    );
    await expectLater(
      engine.fetchInfo('https://youtu.be/x'),
      throwsA(
        isA<EngineError>().having((e) => e.code, 'code', ErrorCode.unavailable),
      ),
    );
  });

  test('enqueue forwards the spec', () async {
    final id = await engine.enqueue(
      DownloadSpec(
        jobId: 'job-1',
        wifiOnly: false,
        url: 'https://vimeo.com/1084537',
        title: 'Big Buck Bunny',
        kind: MediaKind.audio,
        formatSelector: 'ba',
        audioFormat: 'mp3',
        audioBitrate: 320,
      ),
    );
    expect(id, 'job-1');
    expect(api.enqueued?.audioFormat, 'mp3');
  });

  test('job updates reach the stream', () async {
    final next = engine.updates.first;
    engine.onJobUpdate(
      JobUpdate(jobId: 'job-1', state: JobState.downloading, percent: 42),
    );
    expect((await next).percent, 42);
  });

  test('the cover is the largest sized thumbnail', () {
    final info = MediaInfo.fromJson({
      'thumbnail': 'https://i.ytimg.com/vi/x/hqdefault.jpg',
      'thumbnails': [
        {'url': 'https://i.ytimg.com/vi/x/sddefault.jpg', 'width': 640, 'height': 480},
        {'url': 'https://i.ytimg.com/vi/x/maxresdefault.jpg', 'width': 1280, 'height': 720},
        {'url': 'https://i.ytimg.com/vi/x/unsized.jpg'},
      ],
    });
    expect(info.thumbnail, 'https://i.ytimg.com/vi/x/maxresdefault.jpg');
    expect(MediaInfo.fromJson({'thumbnail': 'a.jpg'}).thumbnail, 'a.jpg');
  });
}
