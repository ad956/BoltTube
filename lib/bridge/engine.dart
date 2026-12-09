import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/errors.dart';
import '../core/format.dart';
import 'engine.g.dart';

export 'engine.g.dart' show DownloadSpec, JobState, JobUpdate, MediaKind;

/// Sent through [Engine.incomingUrls] when the home-screen widget's Paste link
/// button opens the app: Home opens its paste flow instead of a download sheet.
/// Matches PASTE_REQUEST in MainActivity.kt.
const pasteLinkRequest = 'app-internal://paste';

/// The parts of yt-dlp's JSON the app reads directly. [raw] keeps the rest.
class MediaInfo {
  MediaInfo({
    required this.url,
    required this.title,
    required this.site,
    this.uploader,
    this.durationSec,
    this.thumbnail,
    required this.raw,
  });

  factory MediaInfo.fromJson(Map<String, dynamic> json) => MediaInfo(
    url: (json['webpage_url'] ?? json['original_url'] ?? '') as String,
    title: (json['title'] ?? '') as String,
    site: ((json['extractor_key'] ?? json['extractor'] ?? '') as String)
        .toLowerCase(),
    uploader: (json['uploader'] ?? json['channel']) as String?,
    durationSec: (json['duration'] as num?)?.round(),
    thumbnail: _largestThumb(json) ?? json['thumbnail'] as String?,
    raw: json,
  );

  /// The biggest still in `thumbnails`, so a song's square cover is sharp.
  /// Entries without a size are skipped; with none sized, yt-dlp's pick stays.
  static String? _largestThumb(Map<String, dynamic> json) {
    String? best;
    var area = 0;
    for (final t in (json['thumbnails'] as List?) ?? const []) {
      if (t is! Map) continue;
      final url = t['url'];
      final a = ((t['width'] as num?) ?? 0) * ((t['height'] as num?) ?? 0);
      if (url is String && a > area) {
        area = a.toInt();
        best = url;
      }
    }
    return best;
  }

  final String url;
  final String title;
  final String site;
  final String? uploader;
  final int? durationSec;
  final String? thumbnail;
  final Map<String, dynamic> raw;

  List<Map<String, dynamic>> get formats =>
      ((raw['formats'] as List?) ?? const []).cast<Map<String, dynamic>>();
}

/// Envelope bytes per second; matches Envelope.PER_SECOND in Envelope.kt.
const loudnessRate = 30;

/// One playlist entry from yt-dlp's flat listing: enough to queue it.
class PlaylistEntry {
  PlaylistEntry({required this.url, required this.title, this.durationSec, this.thumbnail, this.uploader});

  final String url;
  final String title;
  final int? durationSec;
  final String? thumbnail;
  final String? uploader;
}

/// A playlist, channel tab or album: its title and entries in order.
class Playlist {
  Playlist({required this.title, required this.site, required this.entries, this.uploader});

  final String title;
  final String site;
  final String? uploader;
  final List<PlaylistEntry> entries;

  /// Null for a single video: yt-dlp's document then has no `entries`.
  static Playlist? fromJson(Map<String, dynamic> json) {
    final raw = json['entries'];
    if (json['_type'] != 'playlist' || raw is! List) return null;
    final entries = <PlaylistEntry>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final id = e['id'] as String?;
      final url = (e['webpage_url'] ?? e['original_url'] ?? e['url']) as String?;
      if (url == null || url.isEmpty) continue;
      // Flat YouTube entries give a bare id as url; make it a link yt-dlp opens alone.
      final link = url.startsWith('http') ? url : (id != null && (e['ie_key'] as String?)?.toLowerCase() == 'youtube' ? 'https://www.youtube.com/watch?v=$id' : url);
      final thumbs = e['thumbnails'];
      entries.add(
        PlaylistEntry(
          url: link,
          title: (e['title'] as String?)?.trim().isNotEmpty == true ? e['title'] as String : link,
          durationSec: (e['duration'] as num?)?.round(),
          thumbnail: thumbs is List && thumbs.isNotEmpty && thumbs.last is Map ? (thumbs.last as Map)['url'] as String? : e['thumbnail'] as String?,
          uploader: (e['uploader'] ?? e['channel']) as String?,
        ),
      );
    }
    if (entries.isEmpty) return null;
    return Playlist(
      title: (json['title'] ?? '') as String,
      site: ((json['extractor_key'] ?? json['extractor'] ?? '') as String).toLowerCase(),
      uploader: (json['uploader'] ?? json['channel']) as String?,
      entries: entries,
    );
  }
}

/// Thin wrapper over the generated bridge that turns engine failures into [EngineError].
class Engine implements EngineEvents {
  Engine({EngineApi? api}) : _api = api ?? EngineApi() {
    EngineEvents.setUp(this);
  }

  final EngineApi _api;
  final _updates = StreamController<JobUpdate>.broadcast();
  final _incoming = StreamController<String>.broadcast();
  Future<String>? _ready;

  Stream<JobUpdate> get updates => _updates.stream;

  /// Links shared to the app while it is open.
  Stream<String> get incomingUrls => _incoming.stream;

  /// Resolves to the yt-dlp version once the runtime is unpacked.
  Future<String> init() => _ready ??= _guard(_api.init).catchError((Object e) {
    _ready = null;
    throw e;
  });

  Future<MediaInfo> fetchInfo(String url) async {
    await init();
    final json = await _guard(() => _api.fetchInfo(url));
    return MediaInfo.fromJson(jsonDecode(json) as Map<String, dynamic>);
  }

  /// A playlist's entries, or null when [url] is a single video.
  Future<Playlist?> fetchPlaylist(String url) async {
    await init();
    final json = await _guard(() => _api.fetchPlaylist(url));
    return Playlist.fromJson(jsonDecode(json) as Map<String, dynamic>);
  }

  /// What one link holds: a playlist's entries, or the video itself.
  Future<List<PlaylistEntry>> readLink(String url) async {
    if (isPlaylistUrl(url)) {
      final list = await fetchPlaylist(url);
      if (list != null) return list.entries;
    }
    final info = await fetchInfo(url);
    return [
      PlaylistEntry(
        url: info.url.isEmpty ? url : info.url,
        title: info.title.isEmpty ? url : info.title,
        durationSec: info.durationSec,
        thumbnail: info.thumbnail,
        uploader: info.uploader,
      ),
    ];
  }

  Future<String> enqueue(DownloadSpec spec) => _guard(() => _api.enqueue(spec));
  Future<void> setParallel(int slots) => _guard(() => _api.setParallel(slots));

  /// A saved song's loudness, one byte per 1/30 s ([loudnessRate]), or null.
  Future<Uint8List?> loudness(String jobId, String uri) => _guard(() => _api.loudness(jobId, uri)).catchError((Object _) => null);
  Future<void> pause(String jobId) => _guard(() => _api.pause(jobId));
  Future<void> cancel(String jobId) => _guard(() => _api.cancel(jobId));
  Future<List<JobUpdate>> listJobs() => _guard(_api.listJobs);
  Future<String> updateEngine() async {
    final version = await _guard(_api.updateEngine);
    _ready = Future.value(version);
    return version;
  }

  Future<String?> takePendingSharedUrl() => _guard(_api.takePendingSharedUrl);
  Future<void> requestNotifications() => _guard(_api.requestNotifications);
  Future<void> openFile(String uri) => _guard(() => _api.openFile(uri));
  Future<void> shareFiles(List<String> uris) => _guard(() => _api.shareFiles(uris));
  Future<bool> deleteFile(String uri) => _guard(() => _api.deleteFile(uri));
  Future<bool> fileExists(String uri) => _guard(() => _api.fileExists(uri));
  Future<void> openStorageSettings() => _guard(_api.openStorageSettings);

  /// Free and total bytes on shared storage.
  Future<(int, int)> storage() async {
    final v = await _guard(_api.storageBytes);
    return (v[0], v[1]);
  }

  @override
  void onJobUpdate(JobUpdate update) => _updates.add(update);

  @override
  void onIncomingUrl(String url) => _incoming.add(url);

  void dispose() {
    EngineEvents.setUp(null);
    _updates.close();
    _incoming.close();
  }

  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PlatformException catch (e) {
      throw mapEngineError(e.message ?? e.code);
    }
  }
}
