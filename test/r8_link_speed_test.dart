import 'dart:async';
import 'dart:convert';

import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/errors.dart';
import 'package:bolttube/ui/screens/link_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';

/// Answers each read only when the test says so, and counts the reads.
class _SlowApi extends FakeEngineApi {
  final reads = <String>[];
  final galleryReads = <String>[];
  final clip = <Completer<String>>[];
  final photos = <Completer<String>>[];

  @override
  Future<String> fetchInfo(String url) {
    reads.add(url);
    final c = Completer<String>();
    clip.add(c);
    return c.future;
  }

  @override
  Future<String> fetchGallery(String url) {
    galleryReads.add(url);
    final c = Completer<String>();
    photos.add(c);
    return c.future;
  }
}

const _video = 'https://www.youtube.com/watch?v=abc';
const _post = 'https://www.instagram.com/p/abc123/';

List<dynamic> _photos() => [
  [
    3,
    'https://cdn.example/1.jpg',
    {'category': 'instagram', 'extension': 'jpg'},
  ],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reading a link once', () {
    test('a second ask for the same link shares the read already running', () async {
      final api = _SlowApi();
      final engine = Engine(api: api);
      final a = engine.fetchInfo(_video);
      final b = engine.fetchInfo(_video);
      await pumpEventQueue();
      expect(api.reads, [_video]);
      api.clip.single.complete(jsonEncode(sampleInfo()));
      expect((await a).title, (await b).title);
      // Finished reads are kept for a while too.
      await engine.fetchInfo(_video);
      expect(api.reads, hasLength(1));
    });

    test('a failed read is dropped, so trying again reads again', () async {
      final api = FakeEngineApi(infoError: PlatformException(code: 'engine', message: 'ERROR: HTTP Error 404'));
      final engine = Engine(api: api);
      await expectLater(engine.fetchInfo('https://example.com/a'), throwsA(isA<EngineError>()));
      api
        ..infoError = null
        ..info = sampleInfo();
      expect((await engine.fetchInfo('https://example.com/a')).title, isNotEmpty);
    });
  });

  group('Instagram posts', () {
    test('photos and the clip are read at the same time', () async {
      final api = _SlowApi();
      final read = Engine(api: api).fetchInfo(_post);
      await pumpEventQueue();
      expect(api.galleryReads, [_post]);
      expect(api.reads, [_post]);
      api.photos.single.complete(jsonEncode(_photos()));
      expect((await read).gallery?.photos, 1);
      // The clip read ending later, even with an error, is ignored.
      api.clip.single.completeError(PlatformException(code: 'engine', message: 'ERROR: There is no video in this post'));
      await pumpEventQueue();
    });

    test('a post with only a clip uses the clip read', () async {
      final api = _SlowApi();
      final read = Engine(api: api).fetchInfo(_post);
      await pumpEventQueue();
      api.clip.single.complete(jsonEncode(sampleInfo()));
      api.photos.single.completeError(PlatformException(code: 'engine', message: 'ERROR: nothing'));
      final info = await read;
      expect(info.gallery, isNull);
      expect(info.title, isNotEmpty);
    });
  });

  testWidgets('a pasted link is passed on before Continue', (t) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': 'look $_video'};
      return null;
    });
    final heard = <String>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLinkSheet(context, onLink: heard.add),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Paste'));
    await t.pump();
    expect(heard, [_video]);
    // The same link is not passed on twice.
    await t.pump(const Duration(seconds: 1));
    expect(heard, [_video]);
  });
}
