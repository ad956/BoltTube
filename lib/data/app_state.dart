import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../bridge/engine.dart';
import '../core/brand.dart';
import '../core/errors.dart';
import '../core/format.dart';
import '../core/presets.dart';
import '../core/qualities.dart';
import 'app_update.dart';
import 'haptics.dart';
import 'models.dart';
import 'tints.dart';

/// Everything the screens read: downloads, settings and the engine's status.
class AppState extends ChangeNotifier {
  AppState({required this.engine, required this.prefs, this.cacheThumbnails = true, Haptics? haptics}) : _haptics = haptics ?? const Haptics();

  static const _recordsKey = 'downloads';
  static const _settingsKey = 'settings';

  /// Downloads started from the share card, which runs in its own Flutter
  /// engine. The open app may hold an older copy of [_recordsKey] in memory
  /// and write over it, so the card also drops its rows here and the app
  /// adopts them (see [adoptShared]).
  static const inboxKey = 'shared_inbox';
  static const takenKey = 'shared_inbox_taken';
  static const inboxCap = 60;

  final Engine engine;
  final SharedPreferences prefs;
  final bool cacheThumbnails;
  final Haptics _haptics;

  /// Accent colours taken from thumbnails.
  late final tints = TintCache(onChange: notifyListeners);

  List<DownloadRecord> records = [];
  AppSettings settings = AppSettings();
  String? engineVersion;
  EngineError? engineError;
  bool updatingEngine = false;
  (int free, int total)? storage;

  /// A link that arrived from the share sheet and is waiting for the download sheet.
  String? incomingUrl;

  static const _releaseKey = 'app_release';
  static const _releaseCheckedKey = 'app_release_checked';
  static const _splashSeenKey = 'splash_seen';
  static const _releaseSeenKey = 'app_release_seen';

  /// Where the newest release is read from; tests swap it.
  Future<AppRelease?> Function() fetchRelease = fetchLatestRelease;

  /// A newer BoltTube on GitHub, or null when this copy is the newest known.
  AppRelease? appUpdate;

  /// A newer version that Settings has not shown yet: the Settings tab gets a dot.
  /// The full splash plays on the first launch only; later launches get the quick one.
  bool get splashSeen => prefs.getBool(_splashSeenKey) ?? false;
  void markSplashSeen() {
    if (!splashSeen) unawaited(prefs.setBool(_splashSeenKey, true));
  }

  bool get updateUnseen => appUpdate != null && prefs.getString(_releaseSeenKey) != appUpdate!.tag;

  void markUpdateSeen() {
    final u = appUpdate;
    if (u == null || prefs.getString(_releaseSeenKey) == u.tag) return;
    unawaited(prefs.setString(_releaseSeenKey, u.tag));
    notifyListeners();
  }

  void _setRelease(AppRelease? r) {
    final newer = r != null && r.newerThan(appVersion, appBuild) ? r : null;
    if (newer?.tag == appUpdate?.tag) return;
    appUpdate = newer;
    notifyListeners();
  }

  /// Asks GitHub for the newest release at most about once a day, or now when
  /// [force]. Offline, what was known stays.
  Future<void> checkAppUpdate({bool force = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = prefs.getInt(_releaseCheckedKey) ?? 0;
    if (!force && (now - last).abs() < const Duration(hours: 20).inMilliseconds) return;
    final r = await fetchRelease();
    if (r == null) return;
    await prefs.setInt(_releaseCheckedKey, now);
    await prefs.setString(_releaseKey, jsonEncode(r.toJson()));
    _setRelease(r);
  }

  /// Bumped when a download finishes, so the UI can play its completion effect.
  final ValueNotifier<String?> justFinished = ValueNotifier(null);

  /// The saved file a tapped notification asked for; the Library shows and
  /// marks it, then clears this.
  final ValueNotifier<String?> focusSaved = ValueNotifier(null);

  /// A "saved" notification was tapped: take any rows the share card added,
  /// bring the job's state up to date, and have the Library show it.
  Future<void> showSaved(String jobId) async {
    focusSaved.value = jobId;
    await adoptShared();
    await reconcile();
    // A check already running may have read the jobs before the row arrived: check once more.
    if (_find(jobId)?.isDone != true) await reconcile();
  }

  final _lookedUp = <String>{};
  StreamSubscription<JobUpdate>? _updates;
  StreamSubscription<String>? _incoming;

  Future<void> load() async {
    final raw = prefs.getString(_recordsKey);
    if (raw != null) {
      records = (jsonDecode(raw) as List).map((e) => DownloadRecord.fromJson(e as Map<String, dynamic>)).toList();
    }
    final s = prefs.getString(_settingsKey);
    if (s != null) settings = AppSettings.fromJson(jsonDecode(s) as Map<String, dynamic>);
    try {
      final saved = prefs.getString(_releaseKey);
      if (saved != null) _setRelease(AppRelease.fromJson(jsonDecode(saved) as Map<String, dynamic>));
    } catch (_) {}
    _takeInbox();
    _updates = engine.updates.listen(_onUpdate);
    _incoming = engine.incomingUrls.listen((url) {
      incomingUrl = url;
      notifyListeners();
    });
    notifyListeners();
    unawaited(_startEngine());
  }

  Future<void> _startEngine() async {
    // Each step stands alone: a link, a job list or a file check that fails
    // must not keep the engine from starting, or Home says "Engine not ready"
    // about an engine that was never asked to start.
    await takeSharedLink();
    await reconcile();
    unawaited(engine.setParallel(settings.parallel).catchError((Object _) {}));
    unawaited(refreshFiles());
    await retryEngine();
  }

  /// Picks up a link shared to the app. The app can start in the background
  /// (its media controls) before any screen is open; there the ask fails and
  /// the link would wait unseen. So it is asked again each time the app comes
  /// to the front, and once the engine starts.
  Future<void> takeSharedLink() async {
    try {
      final url = await engine.takePendingSharedUrl();
      if (url != null && incomingUrl == null) {
        incomingUrl = url;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void>? _starting;

  /// Starts the engine, or tries again after it failed. Unlike [updateEngine]
  /// it needs no network, so it works offline and while downloads run.
  Future<void> retryEngine() => _starting ??= _retryEngine().whenComplete(() => _starting = null);

  Future<void> _retryEngine() async {
    if (engineError != null) {
      engineError = null;
      notifyListeners();
    }
    // The app's screen sets up its side of the bridge a moment after Dart
    // starts (or a second copy of the screen takes over while downloads run).
    // A call in that gap finds no one listening: wait a little and ask again,
    // rather than say "Engine not ready" about an engine that is fine.
    for (var attempt = 0;; attempt++) {
      try {
        engineVersion = await engine.init();
        engineError = null;
      } on EngineError catch (e) {
        engineError = e;
      } catch (e) {
        engineError = mapEngineError('$e');
      }
      if (engineError == null || !_noBridge(engineError!) || attempt >= 7) break;
      await Future<void>.delayed(Duration(milliseconds: 300 * (attempt + 1)));
    }
    // Still no bridge: the app's screen is not attached yet (it started in the
    // background, or a tapped notification is still opening it). The engine
    // has not failed, so don't say "Engine not ready"; the next time the app
    // comes to the front it asks again.
    if (engineError != null && _noBridge(engineError!)) engineError = null;
    notifyListeners();
    if (engineVersion != null && engineError == null) {
      await takeSharedLink();
      // Jobs could not be checked before the bridge was up: check them now.
      if (_jobsUnchecked) unawaited(reconcile());
    }
  }

  static bool _noBridge(EngineError e) => e.detail.contains('Unable to establish connection on channel');

  Future<void>? _reconciling;

  /// True while the last job check could not reach the engine.
  bool _jobsUnchecked = false;

  /// Catches up on jobs that changed without an update reaching the app: while
  /// it was closed, or a missed event. Runs at start, when the app comes back
  /// to the front, and shortly after any job ends. A call while one runs
  /// waits for that one.
  Future<void> reconcile() => _reconciling ??= _reconcile().whenComplete(() => _reconciling = null);

  Future<void> _reconcile() async {
    try {
      // Right after a tap on a notification the screen may still be setting up
      // its side of the bridge: wait a little and ask again rather than give up.
      List<JobUpdate> jobs;
      for (var attempt = 0; ; attempt++) {
        try {
          jobs = await engine.listJobs();
          break;
        } on EngineError catch (e) {
          if (!_noBridge(e) || attempt >= 5) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 300 * (attempt + 1)));
        }
      }
      _jobsUnchecked = false;
      final byId = {for (final j in jobs) j.jobId: j};
      var changed = false;
      for (final r in records.where((r) => r.isActive || (r.isDone && r.mediaUri == null)).toList()) {
        final job = byId[r.id];
        final before = r.state;
        if (r.isDone) {
          // "Done" with no file. Finished while the app was closed and only "done"
          // reached it: take the file's place from the engine, so the row plays.
          // Still waiting or running: show that. Anything else saved nothing, so
          // the row offers a retry rather than a file that was never there.
          if (job != null) {
            r.apply(job);
          } else {
            r
              ..state = JobState.failed
              ..error = noFileError
              ..percent = 0;
          }
          changed = true;
          continue;
        }
        if (job == null) {
          // The system dropped it: offer a retry instead of a row stuck at "downloading".
          r.state = JobState.failed;
          r.error ??= 'Interrupted';
        } else if (!(job.state == JobState.downloading && r.isMoving)) {
          // "Running" from the engine means only that its worker runs; a row already
          // joining or saving keeps the finer state its last update gave.
          r.apply(job);
        }
        changed |= before != r.state;
      }
      if (changed) {
        _save();
        notifyListeners();
      }
    } catch (_) {
      // The engine is unreachable for now; the next reconcile tries again.
      _jobsUnchecked = true;
    }
  }

  /// True while [refreshFiles] checks that saved files still exist.
  bool checkingFiles = false;

  Future<void> refreshFiles() async {
    checkingFiles = true;
    notifyListeners();
    try {
      // A few checks at a time: one by one took seconds on a long Library.
      Future<void> check(DownloadRecord r) async {
        try {
          r.missing = !await engine.fileExists(r.mediaUri!);
        } catch (_) {
          // Unknown is not missing: keep the row playable and check again next time.
        }
      }

      final done = records.where((r) => r.isDone && r.mediaUri != null).toList();
      for (var i = 0; i < done.length; i += 8) {
        await Future.wait([for (final r in done.skip(i).take(8)) check(r)]);
      }
      try {
        storage = await engine.storage();
      } catch (_) {}
    } finally {
      checkingFiles = false;
      notifyListeners();
    }
  }

  /// Picks up downloads the share card started while this copy was running.
  Future<void> adoptShared() async {
    await prefs.reload();
    if (_takeInbox()) {
      _save();
      notifyListeners();
    }
  }

  bool _takeInbox() {
    final inbox = prefs.getStringList(inboxKey);
    if (inbox == null || inbox.isEmpty) return false;
    // Only the share card writes the inbox, and only this copy writes what it
    // took. Clearing the inbox here lost any row the card added between the read
    // and the clear, so its file saved but never showed in the Library.
    final taken = {...?prefs.getStringList(takenKey)};
    final ids = <String>[];
    var added = false;
    for (final raw in inbox) {
      final r = DownloadRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      ids.add(r.id);
      if (taken.contains(r.id)) continue;
      if (_find(r.id) == null) {
        records.insert(0, r);
        added = true;
      }
    }
    prefs.setStringList(takenKey, ids);
    return added;
  }

  /// The share card's side of the inbox: adds [rows], keeping the newest few.
  Future<void> _sendToInbox(Iterable<DownloadRecord> rows) async {
    await prefs.reload();
    final all = [...?prefs.getStringList(inboxKey), for (final r in rows) jsonEncode(r.toJson())];
    await prefs.setStringList(inboxKey, all.length > inboxCap ? all.sublist(all.length - inboxCap) : all);
  }

  void _onUpdate(JobUpdate u) {
    final r = _find(u.jobId);
    if (r == null) {
      // Most likely started from the share card: adopt it, then apply. Each
      // unknown id is looked up once, so old jobs don't reload on every tick.
      if (!_lookedUp.add(u.jobId)) return;
      unawaited(
        adoptShared().then((_) {
          if (_find(u.jobId) != null) _onUpdate(u);
        }),
      );
      return;
    }
    final before = r.state;
    r.apply(u);
    if (before == r.state) {
      // Only numbers moved: the rows showing them rebuild, the app does not.
      r.live.value++;
      return;
    }
    _save();
    if (r.state == JobState.done) {
      if (settings.haptics) unawaited(_haptics.saved());
      justFinished.value = r.id;
      unawaited(_cacheThumb(r));
      unawaited(refreshFiles());
    }
    // A job ended: check the rest against the engine, so no row waits for a
    // restart to learn its job moved on.
    if (!r.isActive) _scheduleReconcile();
    notifyListeners();
  }

  Timer? _reconcileSoon;

  void _scheduleReconcile() {
    _reconcileSoon?.cancel();
    _reconcileSoon = Timer(const Duration(seconds: 2), () => unawaited(reconcile()));
  }

  DownloadRecord? _find(String id) {
    for (final r in records) {
      if (r.id == id) return r;
    }
    return null;
  }

  // Derived lists ------------------------------------------------------------

  List<DownloadRecord> get active => records.where((r) => r.isActive).toList();

  List<DownloadRecord> get queueItems => records.where((r) => r.isActive || r.state == JobState.paused || r.state == JobState.failed).toList();

  List<DownloadRecord> get saved =>
      records.where((r) => r.isDone).toList()..sort((a, b) => (b.finishedAt ?? b.createdAt).compareTo(a.finishedAt ?? a.createdAt));

  List<DownloadRecord> savedSince(DateTime from) => saved.where((r) => (r.finishedAt ?? r.createdAt).isAfter(from)).toList();

  int get savedBytes => saved.where((r) => !r.missing).fold(0, (a, r) => a + (r.sizeBytes ?? 0));

  // Actions ------------------------------------------------------------------

  String rememberedKey(String site, MediaKind kind) {
    final key = settings.rememberPerSite ? settings.sitePrefs[site] : null;
    if (key != null) return key;
    return kind == MediaKind.audio ? settings.audioKey : 'v${settings.defaultHeight}p';
  }

  MediaKind rememberedKind(String site) {
    final key = settings.rememberPerSite ? settings.sitePrefs[site] : null;
    if (key == null) return settings.defaultKind;
    return key.startsWith('a') ? MediaKind.audio : MediaKind.video;
  }

  /// Queues a re-encode of a saved video for a platform. The result is saved as a new file.
  Future<DownloadRecord> convertSaved(DownloadRecord source, ConvertPreset preset) async {
    final record = DownloadRecord(
      id: _newId(),
      url: source.url,
      site: source.site,
      title: source.title,
      kind: MediaKind.video,
      qualityLabel: '${preset.group} ${preset.label}',
      selector: 'b',
      createdAt: DateTime.now(),
      uploader: source.uploader,
      durationSec: preset.maxSeconds != null && (source.durationSec ?? 0) > preset.maxSeconds! ? preset.maxSeconds : source.durationSec,
      thumbUrl: source.thumbUrl,
      thumbPath: source.thumbPath,
      convertPreset: preset.id,
      sourceUri: source.mediaUri,
    );
    records.insert(0, record);
    _save();
    notifyListeners();
    await engine.enqueue(record.toSpec());
    return record;
  }

  Future<DownloadRecord> startDownload(
    MediaInfo info,
    QualityOption option, {
    ConvertPreset? preset,
    int? clipStart,
    int? clipEnd,
    bool fromShareCard = false,
  }) async {
    final site = info.site.isNotEmpty ? info.site : siteOf(info.url);
    final record = DownloadRecord(
      id: _newId(),
      url: info.url,
      site: site,
      title: info.title.isEmpty ? info.url : info.title,
      kind: option.kind,
      qualityLabel: option.kind == MediaKind.audio
          ? '${option.label} · ${option.detail}'
          : preset == null
          ? option.label
          : '${preset.group} ${preset.label}',
      selector: option.selector,
      createdAt: DateTime.now(),
      uploader: info.uploader,
      durationSec: clipStart != null || clipEnd != null ? (clipEnd ?? info.durationSec ?? 0) - (clipStart ?? 0) : info.durationSec,
      thumbUrl: info.thumbnail,
      audioFormat: option.audioFormat,
      audioBitrate: option.audioBitrate,
      wifiOnly: settings.wifiOnly,
      // A cut or a re-encode changes the size, so don't promise one.
      expectedBytes: preset == null && clipStart == null && clipEnd == null ? option.sizeBytes : null,
      convertPreset: option.kind == MediaKind.video ? preset?.id : null,
      clipStart: clipStart,
      clipEnd: clipEnd,
      subtitles: settings.subtitles,
      sponsorBlock: settings.sponsorBlock && site == 'youtube',
      embedThumbnail: settings.embedThumbnail && option.kind == MediaKind.audio,
      // A re-encode makes its own H.264 frame; postTargets reads the preset instead.
      codec: option.kind == MediaKind.video && preset == null ? option.codec : null,
      width: preset == null ? option.frameWidth : null,
      height: preset == null ? option.frameHeight : null,
    );
    records.insert(0, record);
    if (settings.rememberPerSite) updateSettings((s) => s.sitePrefs[site] = option.key);
    // The card's list was read when it opened: writing it back would undo what
    // the app changed since (a delete, a finished job). Its rows go by the inbox.
    if (fromShareCard) {
      await _sendToInbox([record]);
    } else {
      _save();
    }
    notifyListeners();
    await engine.enqueue(record.toSpec());
    // The first dot lights as the job is queued.
    if (settings.haptics) unawaited(_haptics.started());
    return record;
  }

  /// Queues every file of a post that gallery-dl read: one row per photo (or
  /// clip), saved as it is, in the post's order. Returns the new rows.
  /// [skip] holds the places (from 1) of files left out.
  Future<List<DownloadRecord>> saveGallery(MediaInfo info, {Set<int> skip = const {}, bool fromShareCard = false}) async {
    final post = info.gallery!;
    final items = [
      for (final i in post.items)
        if (!skip.contains(i.index)) i,
    ];
    final site = post.site.isNotEmpty ? post.site : siteOf(info.url);
    final now = DateTime.now();
    final n = post.items.length;
    final made = [
      for (final item in items)
        DownloadRecord(
          id: _newId(),
          url: info.url,
          site: site,
          title: n > 1 ? '${info.title} (${item.index}/$n)' : info.title,
          kind: MediaKind.image,
          qualityLabel: item.isVideo ? 'Clip' : 'Photo',
          selector: '${item.index}',
          // A microsecond apart, so the list keeps the post's order.
          createdAt: now.add(Duration(microseconds: n - item.index)),
          uploader: info.uploader,
          thumbUrl: item.still ?? post.thumbnail,
          wifiOnly: settings.wifiOnly,
        ),
    ];
    records.insertAll(0, made);
    if (fromShareCard) {
      await _sendToInbox(made);
    } else {
      _save();
    }
    notifyListeners();
    for (final r in made) {
      await engine.enqueue(r.toSpec());
    }
    if (made.isNotEmpty && settings.haptics) unawaited(_haptics.started());
    return made;
  }

  /// The share card's last button on [site], or null the first time there.
  ShareChoice? shareChoiceFor(String site) => ShareChoice.values.asNameMap()[settings.shareChoices[site]];

  void rememberShareChoice(String site, ShareChoice choice) => updateSettings((s) => s.shareChoices[site] = choice.name);

  /// Queues the same link and quality again, e.g. after the file was deleted.
  Future<void> downloadAgain(DownloadRecord r) async {
    final copy = DownloadRecord.fromJson({
      ...r.toJson(),
      'id': _newId(),
      'state': JobState.queued.name,
      'percent': 0.0,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'mediaUri': null,
      'fileName': null,
      'size': null,
      'finishedAt': null,
      'error': null,
      'source': null,
      'preset': null,
    });
    records.insert(0, copy);
    _save();
    notifyListeners();
    await engine.enqueue(copy.toSpec());
  }

  /// Queues every [entries] link with one quality, in order: a playlist's picks
  /// or a pasted list. yt-dlp paces the requests, so a long run looks less
  /// like a bot. Returns the new rows, first entry first.
  Future<List<DownloadRecord>> startBatch(List<PlaylistEntry> entries, QualityOption option) async {
    final now = DateTime.now();
    final made = [
      for (final (i, e) in entries.indexed)
        DownloadRecord(
          id: _newId(),
          url: e.url,
          site: siteOf(e.url),
          title: e.title,
          kind: option.kind,
          qualityLabel: option.kind == MediaKind.audio ? '${option.label} · ${option.detail}' : option.label,
          selector: option.selector,
          // A microsecond apart, so the list keeps the playlist's order.
          createdAt: now.add(Duration(microseconds: entries.length - i)),
          uploader: e.uploader,
          durationSec: e.durationSec,
          thumbUrl: e.thumbnail,
          audioFormat: option.audioFormat,
          audioBitrate: option.audioBitrate,
          wifiOnly: settings.wifiOnly,
          subtitles: settings.subtitles,
          sponsorBlock: settings.sponsorBlock && siteOf(e.url) == 'youtube',
          embedThumbnail: settings.embedThumbnail && option.kind == MediaKind.audio,
          paced: entries.length > 1,
        ),
    ];
    records.insertAll(0, made);
    _save();
    notifyListeners();
    for (final r in made) {
      await engine.enqueue(r.toSpec());
    }
    if (made.isNotEmpty && settings.haptics) unawaited(_haptics.started());
    return made;
  }

  /// Reads each link once, in order: a playlist gives its entries, a video
  /// itself. Links that fail are returned apart, with why. [onRead] counts up;
  /// [onLink] gives each link's own result as soon as it is read.
  Future<(List<PlaylistEntry>, List<(String, EngineError)>)> readLinks(
    List<String> urls, {
    void Function(int done)? onRead,
    void Function(int index, List<PlaylistEntry> entries, EngineError? error)? onLink,
  }) async {
    final found = <PlaylistEntry>[];
    final failed = <(String, EngineError)>[];
    for (final (i, url) in urls.indexed) {
      try {
        final entries = await engine.readLink(url);
        found.addAll(entries);
        onLink?.call(i, entries, null);
      } on EngineError catch (e) {
        failed.add((url, e));
        onLink?.call(i, const [], e);
      }
      onRead?.call(i + 1);
    }
    return (found, failed);
  }

  /// Downloads at once, 1 to 3, here and in the engine.
  Future<void> setParallel(int slots) async {
    updateSettings((s) => s.parallel = slots.clamp(1, 3));
    try {
      await engine.setParallel(settings.parallel);
    } catch (_) {}
  }

  Future<void> pause(DownloadRecord r) => engine.pause(r.id);

  Future<void> resume(DownloadRecord r) async {
    r
      ..state = JobState.queued
      ..error = null;
    _save();
    notifyListeners();
    await engine.enqueue(r.toSpec());
  }

  Future<void> retry(DownloadRecord r) {
    r.percent = 0;
    return resume(r);
  }

  /// Hides the row at once; the job is only cancelled when [commit] runs (after the undo window).
  void hide(DownloadRecord r) {
    records.remove(r);
    notifyListeners();
  }

  void restore(DownloadRecord r) {
    records.insert(0, r);
    notifyListeners();
  }

  Future<void> commitCancel(DownloadRecord r) async {
    _save();
    if (r.isActive || r.state == JobState.paused) await engine.cancel(r.id);
  }

  /// Deletes saved files and their rows. Returns how many files could not be deleted.
  Future<int> deleteSaved(Iterable<DownloadRecord> items) async {
    var failed = 0;
    for (final r in items.toList()) {
      if (r.mediaUri != null && !r.missing && !await engine.deleteFile(r.mediaUri!)) {
        failed++;
        continue;
      }
      records.remove(r);
      if (r.thumbPath != null) File(r.thumbPath!).delete().ignore();
    }
    _save();
    unawaited(refreshFiles());
    notifyListeners();
    return failed;
  }

  void removeRecord(DownloadRecord r) {
    records.remove(r);
    _save();
    notifyListeners();
  }

  void takeIncomingUrl() => incomingUrl = null;

  /// Saves one change, made to what is saved rather than writing this copy's
  /// whole settings back. The share card runs its own copy, read when it
  /// opened: a whole copy written back put every setting changed since then
  /// back to its old value. The write goes out at once, since the card closes
  /// right after a tap.
  void updateSettings(void Function(AppSettings s) change) {
    change(settings);
    final saved = _readSettings() ?? AppSettings.fromJson(settings.toJson());
    change(saved);
    prefs.setString(_settingsKey, jsonEncode(saved.toJson()));
    notifyListeners();
  }

  AppSettings? _readSettings() {
    final raw = prefs.getString(_settingsKey);
    if (raw == null) return null;
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Takes settings the share card saved while this copy ran.
  Future<void> reloadSettings() async {
    try {
      await prefs.reload();
    } catch (_) {}
    final saved = _readSettings();
    if (saved != null && jsonEncode(saved.toJson()) != jsonEncode(settings.toJson())) {
      settings = saved;
      notifyListeners();
    }
  }

  void clearRememberedChoices() => updateSettings((s) => s.sitePrefs.clear());

  Future<void> updateEngine() async {
    updatingEngine = true;
    notifyListeners();
    try {
      engineVersion = await engine.updateEngine();
      engineError = null;
    } on EngineError catch (e) {
      engineError = e;
      rethrow;
    } finally {
      updatingEngine = false;
      notifyListeners();
    }
  }

  // Storage ------------------------------------------------------------------

  void _save() => prefs.setString(_recordsKey, jsonEncode(records.map((r) => r.toJson()).toList()));


  Future<void> _cacheThumb(DownloadRecord r) async {
    if (!cacheThumbnails || r.thumbUrl == null || r.thumbPath != null) return;
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/thumbs');
      await dir.create(recursive: true);
      final file = File('${dir.path}/${r.id}.jpg');
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      final response = await (await client.getUrl(Uri.parse(r.thumbUrl!))).close();
      if (response.statusCode == 200) {
        await response.pipe(file.openWrite());
        r.thumbPath = file.path;
        _save();
        notifyListeners();
      }
      client.close();
    } catch (_) {
      // The row falls back to its tinted placeholder.
    }
  }

  static final _rand = Random();
  static String _newId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(1 << 30).toRadixString(36)}';

  @override
  void dispose() {
    _updates?.cancel();
    _incoming?.cancel();
    _reconcileSoon?.cancel();
    focusSaved.dispose();
    justFinished.dispose();
    super.dispose();
  }
}
