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

/// Sent through [Engine.incomingUrls], followed by a job id, when a "saved"
/// notification is tapped: the app shows that file in the Library.
/// Matches SAVED_REQUEST in MainActivity.kt.
const savedRequestPrefix = 'app-internal://saved/';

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
    this.gallery,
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

  /// Set when the link is a post of photos (or photos and clips) that
  /// gallery-dl reads; then [formats] is empty and each file saves as it is.
  final GalleryPost? gallery;

  List<Map<String, dynamic>> get formats =>
      ((raw['formats'] as List?) ?? const []).cast<Map<String, dynamic>>();
}

/// One file of a post, as gallery-dl lists it.
class GalleryItem {
  const GalleryItem({required this.index, required this.url, required this.extension, this.preview});

  /// Its place in the post, from 1: what `--range` asks gallery-dl for.
  final int index;
  final String url;
  final String extension;

  /// A still of this item, where the site gives one (a clip's own cover).
  final String? preview;

  /// What to show for it: a photo is its own still; a clip shows its cover.
  String? get still => isVideo ? preview : url;

  static const _videoExtensions = {'mp4', 'webm', 'mov', 'm4v', 'mkv', 'gif'};

  bool get isVideo => _videoExtensions.contains(extension.toLowerCase());
}

/// A post of photos (an Instagram carousel, a post of pictures) read with gallery-dl.
class GalleryPost {
  const GalleryPost({required this.title, required this.site, required this.items, this.uploader});

  final String title;
  final String site;
  final String? uploader;
  final List<GalleryItem> items;

  int get photos => items.where((i) => !i.isVideo).length;

  /// The first photo, for the sheet's still.
  String? get thumbnail => items.where((i) => !i.isVideo).firstOrNull?.url;

  /// From gallery-dl's `--dump-json` messages: `[3, url, metadata]` is a file.
  /// Null when the post holds no file.
  static GalleryPost? fromMessages(List<dynamic> messages) {
    final items = <GalleryItem>[];
    Map<String, dynamic>? first;
    for (final m in messages) {
      if (m is! List || m.length < 3 || m[0] != 3 || m[1] is! String || m[2] is! Map) continue;
      final meta = (m[2] as Map).cast<String, dynamic>();
      first ??= meta;
      final url = m[1] as String;
      final ext = (meta['extension'] as String?) ?? Uri.tryParse(url)?.pathSegments.lastOrNull?.split('.').lastOrNull ?? '';
      // Instagram names each item's still display_url; other sites, thumbnail.
      final preview = [meta['display_url'], meta['thumbnail']].whereType<String>().where((u) => u.startsWith('http')).firstOrNull;
      items.add(GalleryItem(index: items.length + 1, url: url, extension: ext, preview: preview));
    }
    if (items.isEmpty || first == null) return null;
    final user = first['username'] ?? first['fullname'] ?? (first['author'] is Map ? (first['author'] as Map)['name'] : first['author']) ?? (first['user'] is Map ? (first['user'] as Map)['name'] : null);
    final uploader = user is String && user.isNotEmpty ? user : null;
    final site = (first['category'] as String?) ?? '';
    return GalleryPost(title: _title(first, uploader, site), site: site, uploader: uploader, items: items);
  }

  /// The post's caption's first line, else who posted it.
  static String _title(Map<String, dynamic> meta, String? uploader, String site) {
    for (final key in ['title', 'description', 'content', 'caption']) {
      final v = meta[key];
      if (v is! String) continue;
      final line = v.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
      if (line.isNotEmpty) return line.length > 120 ? '${line.substring(0, 119)}…' : line;
    }
    if (uploader != null) return 'Post by $uploader';
    return site.isEmpty ? 'Post' : '${site[0].toUpperCase()}${site.substring(1)} post';
  }

  MediaInfo toInfo(String url) => MediaInfo(url: url, title: title, site: site, uploader: uploader, thumbnail: thumbnail, raw: const {}, gallery: this);
}

/// Links whose posts are often photos or a mix: gallery-dl reads them first.
/// Elsewhere it is the fallback when yt-dlp finds no video.
bool prefersGallery(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return false;
  final host = u.host.toLowerCase();
  final path = u.pathSegments;
  if (host == 'instagram.com' || host.endsWith('.instagram.com')) return path.isNotEmpty && path.first == 'p';
  return false;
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

  /// Reads of each link, kept for a while so the sheet, the share card and a
  /// read started on paste all share one run instead of starting their own.
  final _reads = <String, ({DateTime at, Future<MediaInfo> info})>{};
  static const _keep = Duration(minutes: 10);
  static const _keepMax = 20;

  /// What [url] holds. A read already running or finished in the last few
  /// minutes is reused; a failed one is dropped so a retry reads again.
  Future<MediaInfo> fetchInfo(String url) {
    final now = DateTime.now();
    _reads.removeWhere((_, r) => now.difference(r.at) > _keep);
    final known = _reads[url];
    if (known != null) return known.info;
    if (_reads.length >= _keepMax) _reads.remove(_reads.keys.first);
    final info = _read(url);
    _reads[url] = (at: now, info: info);
    info.then<void>((_) {}, onError: (Object _) {
      if (identical(_reads[url]?.info, info)) _reads.remove(url);
    });
    return info;
  }

  Future<MediaInfo> _read(String url) async {
    await init();
    if (prefersGallery(url)) {
      // A carousel: yt-dlp would keep only its clips, so read the photos with
      // gallery-dl, and the clip with yt-dlp at the same time.
      final clip = _guard(() => _api.fetchInfo(url));
      clip.ignore();
      final first = await fetchGallery(url);
      if (first != null && first.photos > 0) return first.toInfo(url);
      try {
        return MediaInfo.fromJson(jsonDecode(await clip) as Map<String, dynamic>);
      } on EngineError {
        // No video here: a post of photos may still be saved.
        if (first != null) return first.toInfo(url);
        rethrow;
      }
    }
    try {
      final json = await _guard(() => _api.fetchInfo(url));
      return MediaInfo.fromJson(jsonDecode(json) as Map<String, dynamic>);
    } on EngineError catch (e) {
      // No video here: a post of photos may still be saved.
      if (e.code == ErrorCode.noSpace || e.code == ErrorCode.network || e.code == ErrorCode.drm) rethrow;
      final post = await fetchGallery(url);
      if (post == null) rethrow;
      return post.toInfo(url);
    }
  }

  /// The files of a post, read with gallery-dl, or null when it finds none.
  Future<GalleryPost?> fetchGallery(String url) async {
    try {
      final json = await _guard(() => _api.fetchGallery(url));
      final messages = jsonDecode(json);
      return messages is List ? GalleryPost.fromMessages(messages) : null;
    } catch (_) {
      return null;
    }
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
