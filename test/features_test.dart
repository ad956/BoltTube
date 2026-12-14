import 'dart:typed_data';

import 'package:bolttube/bridge/engine.dart';
import 'package:bolttube/core/brand.dart';
import 'package:bolttube/core/qualities.dart';
import 'package:bolttube/core/share_ready.dart';
import 'package:bolttube/core/tint.dart';
import 'package:bolttube/core/tokens.dart';
import 'package:bolttube/data/app_state.dart';
import 'package:bolttube/data/app_update.dart';
import 'package:bolttube/data/models.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';

const _mb = 1024 * 1024;

DownloadRecord _video({String? codec = 'H.264', int? w, int? h, int mb = 20, String? preset, bool missing = false, MediaKind kind = MediaKind.video}) =>
    DownloadRecord(
      id: 'x',
      url: 'https://example.org/x',
      site: 'youtube',
      title: 'x',
      kind: kind,
      qualityLabel: '720p',
      selector: 'b',
      createdAt: DateTime(2026),
      state: JobState.done,
      sizeBytes: mb * _mb,
      codec: codec,
      width: w,
      height: h,
      convertPreset: preset,
      missing: missing,
    );

Uint8List _pixels(List<Color> colours) => Uint8List.fromList([
  for (final c in colours) ...[(c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round(), 255],
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('tint clamp', () {
    double sat(Color c) => HSLColor.fromColor(c).saturation;

    test('orange, brown and amber become nearly neutral', () {
      for (final warm in const [Color(0xFFFF8A00), Color(0xFF7A4A21), Color(0xFFFFB300), Color(0xFFE0A030)]) {
        expect(sat(clampTint(warm)), lessThan(0.08), reason: '$warm');
      }
    });

    test('cool hues keep their hue, muted', () {
      final blue = clampTint(const Color(0xFF1E5BFF));
      final hsl = HSLColor.fromColor(blue);
      expect(hsl.hue, closeTo(HSLColor.fromColor(const Color(0xFF1E5BFF)).hue, 2));
      expect(hsl.saturation, inInclusiveRange(0.3, 0.5));
    });

    test('reds lose half their colour so they do not read as failed', () {
      expect(sat(clampTint(const Color(0xFFFF1030))), lessThanOrEqualTo(0.25));
    });

    test('every result keeps 4.5:1 on the card surface', () {
      for (var hue = 0.0; hue < 360; hue += 15) {
        for (final l in const [0.15, 0.5, 0.85]) {
          final c = clampTint(HSLColor.fromAHSL(1, hue, 1, l).toColor());
          expect(contrast(c, Tone.surface1), greaterThanOrEqualTo(4.5), reason: 'hue $hue, lightness $l');
        }
      }
    });

    test('the dominant colour wins over a grey majority', () {
      final pixels = [for (var i = 0; i < 80; i++) const Color(0xFF808080), for (var i = 0; i < 20; i++) const Color(0xFF2050E0)];
      final c = dominantColour(_pixels(pixels))!;
      expect(HSLColor.fromColor(c).hue, closeTo(HSLColor.fromColor(const Color(0xFF2050E0)).hue, 4));
    });

    test('a grey picture gives no tint', () {
      expect(dominantColour(_pixels([for (var i = 0; i < 100; i++) const Color(0xFF777777)])), isNull);
    });
  });

  group('ready for WhatsApp and Instagram', () {
    test('a small 720p H.264 landscape clip fits WhatsApp only', () {
      expect(postTargets(_video(w: 1280, h: 720, mb: 40)), {PostTarget.whatsapp});
    });

    test('64 MB is the WhatsApp limit', () {
      expect(postTargets(_video(w: 1280, h: 720, mb: 64)), contains(PostTarget.whatsapp));
      expect(postTargets(_video(w: 1280, h: 720, mb: 65)), isNot(contains(PostTarget.whatsapp)));
    });

    test('1080p is too big a frame for WhatsApp', () {
      expect(postTargets(_video(w: 1920, h: 1080, mb: 30)), isEmpty);
    });

    test('portrait 9:16 and 4:5 fit Instagram; square does not', () {
      expect(postTargets(_video(w: 1080, h: 1920, mb: 200)), {PostTarget.instagram});
      expect(postTargets(_video(w: 1080, h: 1350, mb: 200)), {PostTarget.instagram});
      expect(postTargets(_video(w: 1080, h: 1080, mb: 200)), isEmpty);
    });

    test('a small portrait 720x1280 clip fits both', () {
      expect(postTargets(_video(w: 720, h: 1280, mb: 20)), {PostTarget.whatsapp, PostTarget.instagram});
    });

    test('VP9 and AV1 do not count, nor an unknown codec or frame', () {
      expect(postTargets(_video(codec: 'VP9', w: 720, h: 1280)), isEmpty);
      expect(postTargets(_video(codec: 'AV1', w: 720, h: 1280)), isEmpty);
      expect(postTargets(_video(codec: null, w: 720, h: 1280)), isEmpty);
      expect(postTargets(_video()), isEmpty);
    });

    test('converted files count for the app they were made for', () {
      expect(postTargets(_video(codec: null, preset: 'wa_status')), {PostTarget.whatsapp});
      expect(postTargets(_video(codec: null, preset: 'ig_reels')), {PostTarget.instagram});
      expect(postTargets(_video(codec: null, preset: 'mp4')), isEmpty);
    });

    test('audio and missing files never count', () {
      expect(postTargets(_video(w: 720, h: 1280, kind: MediaKind.audio)), isEmpty);
      expect(postTargets(_video(w: 720, h: 1280, missing: true)), isEmpty);
    });

    test('a new download records the stream it asked for', () async {
      final state = await fakeState();
      final info = MediaInfo.fromJson(sampleInfo());
      final option = videoOptions(info.formats, info.durationSec).firstWhere((o) => o.label == '720p');
      final r = await state.startDownload(info, option);
      expect(r.codec, 'H.264');
      expect(r.height, 720);
    });
  });

  group('share card: last choice per site', () {
    test('nothing is remembered the first time', () async {
      final state = await fakeState();
      expect(state.shareChoiceFor('youtube'), isNull);
    });

    test('each site keeps its own choice, and it survives a restart', () async {
      final state = await fakeState();
      state.rememberShareChoice('youtube', ShareChoice.audio);
      state.rememberShareChoice('vimeo', ShareChoice.best);
      state.rememberShareChoice('youtube', ShareChoice.choose);
      expect(state.shareChoiceFor('youtube'), ShareChoice.choose);
      expect(state.shareChoiceFor('vimeo'), ShareChoice.best);

      final again = AppState(engine: state.engine, prefs: state.prefs, cacheThumbnails: false, haptics: SilentHaptics());
      await again.load();
      expect(again.shareChoiceFor('youtube'), ShareChoice.choose);
      expect(again.shareChoiceFor('soundcloud'), isNull);
    });

    test('a card download lands in the inbox and the open app adopts it once', () async {
      final card = await fakeState();
      final app = AppState(engine: card.engine, prefs: card.prefs, cacheThumbnails: false, haptics: SilentHaptics());
      await app.load();
      final info = MediaInfo.fromJson(sampleInfo());
      final r = await card.startDownload(info, audioOptions(info.formats, info.durationSec).first, fromShareCard: true);
      expect(app.records.any((x) => x.id == r.id), isFalse);
      await app.adoptShared();
      expect(app.records.where((x) => x.id == r.id), hasLength(1));
      await app.adoptShared();
      expect(app.records.where((x) => x.id == r.id), hasLength(1));
    });

    test('adopting never clears rows the card adds, and a removed row stays removed', () async {
      final card = await fakeState();
      final app = AppState(engine: card.engine, prefs: card.prefs, cacheThumbnails: false, haptics: SilentHaptics());
      await app.load();
      final info = MediaInfo.fromJson(sampleInfo());
      final option = audioOptions(info.formats, info.durationSec).first;
      final a = await card.startDownload(info, option, fromShareCard: true);
      await app.adoptShared();
      // The card's row stays in the inbox, so one it adds mid-read is never wiped.
      expect(card.prefs.getStringList(AppState.inboxKey), hasLength(1));
      app.removeRecord(app.records.firstWhere((x) => x.id == a.id));
      final b = await card.startDownload(info, option, fromShareCard: true);
      await app.adoptShared();
      expect(app.records.where((x) => x.id == b.id), hasLength(1));
      expect(app.records.where((x) => x.id == a.id), isEmpty);
    });

    test('the inbox keeps only the newest rows', () async {
      final card = await fakeState();
      final info = MediaInfo.fromJson(sampleInfo());
      final option = audioOptions(info.formats, info.durationSec).first;
      for (var i = 0; i < AppState.inboxCap + 5; i++) {
        await card.startDownload(info, option, fromShareCard: true);
      }
      expect(card.prefs.getStringList(AppState.inboxKey), hasLength(AppState.inboxCap));
    });
  });

  group('haptics', () {
    test('a tick on start, two on save, none when switched off', () async {
      final buzz = SilentHaptics();
      final api = FakeEngineApi();
      final state = await fakeState(api: api, haptics: buzz);
      final info = MediaInfo.fromJson(sampleInfo());
      final r = await state.startDownload(info, audioOptions(info.formats, info.durationSec).first);
      state.engine.onJobUpdate(JobUpdate(jobId: r.id, state: JobState.done, percent: 100, mediaUri: 'content://media/external/audio/media/1'));
      await Future<void>.delayed(Duration.zero);
      expect(buzz.log, ['start', 'saved']);

      state.updateSettings((s) => s.haptics = false);
      await state.startDownload(info, audioOptions(info.formats, info.durationSec).first);
      expect(buzz.log, ['start', 'saved']);
    });

    test('on by default', () => expect(AppSettings().haptics, isTrue));
  });

  group('settings saved by two copies of the app', () {
    test('a change in one copy survives a save from a copy read earlier', () async {
      final app = await fakeState();
      // The share card read the settings when it opened, before the change below.
      final card = AppState(engine: Engine(api: FakeEngineApi()), prefs: app.prefs, cacheThumbnails: false, haptics: SilentHaptics());
      await card.load();

      app.updateSettings((s) => s.defaultHeight = 720);
      await pumpEventQueue();
      card.rememberShareChoice('instagram', ShareChoice.choose);
      await pumpEventQueue();

      final reopened = AppState(engine: Engine(api: FakeEngineApi()), prefs: app.prefs, cacheThumbnails: false, haptics: SilentHaptics());
      await reopened.load();
      expect(reopened.settings.defaultHeight, 720);
      expect(reopened.settings.shareChoices['instagram'], 'choose');
    });

    test('coming back to the app takes what the other copy saved', () async {
      final app = await fakeState();
      final card = AppState(engine: Engine(api: FakeEngineApi()), prefs: app.prefs, cacheThumbnails: false, haptics: SilentHaptics());
      await card.load();
      card.rememberShareChoice('instagram', ShareChoice.best);
      await pumpEventQueue();
      expect(app.settings.shareChoices['instagram'], isNull);
      await app.reloadSettings();
      expect(app.settings.shareChoices['instagram'], 'best');
    });
  });

  group('new version check', () {
    AppRelease release(String tag) => AppRelease.fromJson({'tag_name': tag, 'html_url': 'https://github.com/ad956/BoltTube/releases/tag/$tag'})!;

    test('reads the CI tag and compares versions part by part', () {
      final r = release('v0.10.0-build.12');
      expect(r.version, '0.10.0');
      expect(r.build, 12);
      expect(r.newerThan('0.9.0', 0), isTrue);
      expect(r.newerThan('0.10.0', 11), isTrue);
      expect(r.newerThan('0.10.0', 12), isFalse);
      // A copy built by hand has no build number and goes by version alone.
      expect(r.newerThan('0.10.0', 0), isFalse);
      expect(AppRelease.fromJson({'tag_name': 'nightly'}), isNull);
      expect(AppRelease.fromJson({'tag_name': 'v1.0.0', 'prerelease': true}), isNull);
      // Only GitHub's own page is opened.
      expect(AppRelease.fromJson({'tag_name': 'v1.0.0', 'html_url': 'https://example.com/x'})!.page, 'https://github.com/ad956/BoltTube/releases/latest');
    });

    test('a newer release shows once a day, puts a dot on Settings until seen, and is kept offline', () async {
      final state = await fakeState();
      var asked = 0;
      state.fetchRelease = () async {
        asked++;
        return release('v9.0.0-build.1');
      };
      await state.checkAppUpdate();
      expect(state.appUpdate?.version, '9.0.0');
      expect(state.updateUnseen, isTrue);
      await state.checkAppUpdate();
      expect(asked, 1);
      state.markUpdateSeen();
      expect(state.updateUnseen, isFalse);

      final reopened = AppState(engine: Engine(api: FakeEngineApi()), prefs: state.prefs, cacheThumbnails: false, haptics: SilentHaptics());
      reopened.fetchRelease = () async => null;
      await reopened.load();
      await reopened.checkAppUpdate(force: true);
      expect(reopened.appUpdate?.version, '9.0.0');
      expect(reopened.updateUnseen, isFalse);
    });

    test('nothing shows when the newest release is this version', () async {
      final state = await fakeState();
      state.fetchRelease = () async => release('v$appVersion');
      await state.checkAppUpdate(force: true);
      expect(state.appUpdate, isNull);
    });
  });
}
