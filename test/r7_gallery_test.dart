import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/errors.dart';
import 'package:bolttube/ui/gallery_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';

const _post = 'https://www.instagram.com/p/abc123/';

List<dynamic> _carousel() => [
  [
    2,
    {'category': 'instagram', 'username': 'aex_smooth', 'description': 'Weekend\nmore text'},
  ],
  [
    3,
    'https://cdn.example/1.jpg',
    {'category': 'instagram', 'username': 'aex_smooth', 'description': 'Weekend\nmore text', 'extension': 'jpg'},
  ],
  [
    3,
    'https://cdn.example/2.mp4',
    {'category': 'instagram', 'username': 'aex_smooth', 'extension': 'mp4'},
  ],
  [
    3,
    'https://cdn.example/3.jpg',
    {'category': 'instagram', 'username': 'aex_smooth', 'extension': 'jpg'},
  ],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('posts of photos', () {
    test('reads every file of a post, in order, with its caption as the title', () {
      final post = GalleryPost.fromMessages(_carousel())!;
      expect(post.items.map((i) => i.index), [1, 2, 3]);
      expect(post.photos, 2);
      expect(post.items[1].isVideo, isTrue);
      expect(post.title, 'Weekend');
      expect(post.uploader, 'aex_smooth');
      expect(post.thumbnail, 'https://cdn.example/1.jpg');
    });

    test("a clip shows its own cover when the site gives one", () {
      final post = GalleryPost.fromMessages([
        [
          3,
          'https://cdn.example/1.mp4',
          {'category': 'instagram', 'extension': 'mp4', 'display_url': 'https://cdn.example/1-cover.jpg'},
        ],
        [
          3,
          'https://cdn.example/2.jpg',
          {'category': 'instagram', 'extension': 'jpg', 'display_url': 'https://cdn.example/2.jpg'},
        ],
        [
          3,
          'https://cdn.example/3.mp4',
          {'category': 'instagram', 'extension': 'mp4'},
        ],
      ])!;
      expect(post.items[0].still, 'https://cdn.example/1-cover.jpg');
      expect(post.items[1].still, 'https://cdn.example/2.jpg');
      expect(post.items[2].still, isNull);
    });

    test('the full splash plays once, then the quick one', () async {
      final s = await fakeState();
      expect(s.splashSeen, isFalse);
      s.markSplashSeen();
      expect(s.splashSeen, isTrue);
    });

    test('a post with no files reads as nothing', () {
      expect(
        GalleryPost.fromMessages([
          [
            2,
            {'category': 'instagram'},
          ],
        ]),
        isNull,
      );
    });

    test('an Instagram post is read for its photos first', () async {
      final api = FakeEngineApi()..gallery = _carousel();
      final info = await Engine(api: api).fetchInfo(_post);
      expect(info.gallery?.items.length, 3);
    });

    test('a link with no video falls back to its photos', () async {
      final api = FakeEngineApi(
        infoError: PlatformException(code: 'engine', message: 'ERROR: There is no video in this post'),
      )..gallery = _carousel();
      final info = await Engine(api: api).fetchInfo('https://x.com/someone/status/1');
      expect(info.gallery, isNotNull);
    });

    test('a link with neither keeps the video error', () async {
      final api = FakeEngineApi(
        infoError: PlatformException(code: 'engine', message: 'ERROR: Unsupported URL'),
      );
      expect(() => Engine(api: api).fetchInfo('https://example.com/a'), throwsA(isA<EngineError>()));
    });

    test('saves only the files left picked, one row each, keeping their place in the post', () async {
      final api = FakeEngineApi()..gallery = _carousel();
      final s = await fakeState(api: api);
      final info = await s.engine.fetchInfo(_post);
      final made = await s.saveGallery(info, skip: {2});
      expect(made.map((r) => r.selector), ['1', '3']);
      expect(made.every((r) => r.kind == MediaKind.image), isTrue);
      expect(made.first.title, 'Weekend (1/3)');
      expect(api.enqueued.map((e) => e.formatSelector), ['1', '3']);
    });

    test('the button says what will be saved', () {
      final post = GalleryPost.fromMessages(_carousel())!;
      expect(galleryButtonLabel(post, {}), 'Save 2 photos and a clip');
      expect(galleryButtonLabel(post, {2}), 'Save 2 photos');
      expect(galleryButtonLabel(post, {1, 2, 3}), 'Pick something to save');
      final one = GalleryPost.fromMessages([_carousel()[1]])!;
      expect(galleryButtonLabel(one, {}), 'Save photo');
    });
  });

  testWidgets('every file starts picked, and a tap leaves one out', (tester) async {
    final post = GalleryPost.fromMessages(_carousel())!;
    Set<int>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GalleryPicker(post: post, off: const {}, onChanged: (v) => changed = v),
        ),
      ),
    );
    expect(find.text('3 of 3 picked'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Clip 2'));
    expect(changed, {2});
  });
}
