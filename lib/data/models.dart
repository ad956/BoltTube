import 'package:flutter/foundation.dart';

import '../bridge/engine.dart';

/// Why a row that said "done" with no file became a retry. Matches NO_FILE in
/// android/.../bridge/EngineApiImpl.kt.
const noFileError = 'The download ended without saving a file';

/// One download, from the moment it is queued until it is deleted from the library.
class DownloadRecord {
  DownloadRecord({
    required this.id,
    required this.url,
    required this.site,
    required this.title,
    required this.kind,
    required this.qualityLabel,
    required this.selector,
    required this.createdAt,
    this.uploader,
    this.durationSec,
    this.thumbUrl,
    this.thumbPath,
    this.audioFormat,
    this.audioBitrate,
    this.wifiOnly = false,
    this.state = JobState.queued,
    this.percent = 0,
    this.etaSec,
    this.speedBps,
    this.error,
    this.mediaUri,
    this.fileName,
    this.folder,
    this.sizeBytes,
    this.expectedBytes,
    this.finishedAt,
    this.missing = false,
    this.convertPreset,
    this.clipStart,
    this.clipEnd,
    this.subtitles = false,
    this.sponsorBlock = false,
    this.embedThumbnail = false,
    this.sourceUri,
    this.codec,
    this.width,
    this.height,
    this.paced = false,
  });

  final String id;
  final String url;
  final String site;
  final String title;
  final MediaKind kind;
  final String qualityLabel;
  final String selector;
  final DateTime createdAt;
  final String? uploader;
  final int? durationSec;
  final String? thumbUrl;
  String? thumbPath;
  final String? audioFormat;
  final int? audioBitrate;
  final bool wifiOnly;
  final String? convertPreset;
  final int? clipStart;
  final int? clipEnd;
  final bool subtitles;
  final bool sponsorBlock;
  final bool embedThumbnail;

  /// Set on conversion jobs: the saved file being converted.
  final String? sourceUri;

  /// The video stream picked, e.g. `H.264`, and its frame in pixels. Null for
  /// audio and for saves made before these were recorded.
  final String? codec;
  final int? width;
  final int? height;

  /// A playlist or pasted-list entry: yt-dlp paces its requests.
  final bool paced;

  JobState state;
  double percent;
  int? etaSec;
  int? speedBps;
  String? error;
  String? mediaUri;
  String? fileName;
  String? folder;
  int? sizeBytes;
  int? expectedBytes;
  DateTime? finishedAt;

  /// Set at runtime when the saved file was deleted outside the app.
  bool missing;

  /// Ticks when only the percent, speed or time left moved. Rows showing
  /// those listen here, so a progress tick rebuilds them alone, not the app.
  final live = ValueNotifier<int>(0);

  bool get isDone => state == JobState.done;

  /// The file's format as people know it: its extension, except that sound
  /// alone in an MP4 is an M4A (the same container). Before the file exists,
  /// the audio format asked for.
  String get fileFormat {
    final name = fileName ?? '';
    final dot = name.lastIndexOf('.');
    final ext = dot < 0 ? '' : name.substring(dot + 1).toUpperCase();
    if (kind == MediaKind.audio && (ext == 'MP4' || ext == 'M4A')) return 'M4A';
    if (ext.isEmpty && kind == MediaKind.audio) return audioFormat?.toUpperCase() ?? '';
    return ext;
  }

  /// In line but not started: no bytes yet, so no saving colours or percent.
  bool get isWaiting => (state == JobState.queued || state == JobState.waitingNetwork) && percent <= 0;

  /// Work is happening right now: bytes arriving, or the file being joined,
  /// converted or written. Only this drives the saving colours and sweep.
  bool get isMoving => switch (state) {
    JobState.downloading || JobState.postprocessing || JobState.saving => true,
    _ => false,
  };
  bool get isActive => switch (state) {
    JobState.queued ||
    JobState.waitingNetwork ||
    JobState.downloading ||
    JobState.postprocessing ||
    JobState.saving => true,
    _ => false,
  };

  DownloadSpec toSpec() => DownloadSpec(
    jobId: id,
    url: url,
    title: title,
    kind: kind,
    formatSelector: selector,
    audioFormat: audioFormat,
    audioBitrate: audioBitrate,
    wifiOnly: wifiOnly,
    convertPreset: convertPreset,
    clipStart: clipStart,
    clipEnd: clipEnd,
    subtitles: subtitles,
    sponsorBlock: sponsorBlock,
    embedThumbnail: embedThumbnail,
    sourceUri: sourceUri,
    thumbnail: thumbPath ?? thumbUrl,
    paced: paced,
  );

  void apply(JobUpdate u) {
    state = u.state;
    if (u.percent > 0 || u.state == JobState.queued) percent = u.percent;
    etaSec = u.etaSec;
    speedBps = u.speedBps;
    error = u.state == JobState.failed ? (u.error ?? error) : null;
    mediaUri = u.mediaUri ?? mediaUri;
    fileName = u.fileName ?? fileName;
    folder = u.folder ?? folder;
    sizeBytes = u.sizeBytes ?? sizeBytes;
    if (u.state == JobState.done) {
      if (mediaUri == null) {
        // Saved means a file to open. "Done" with none saved nothing (an older
        // build could report a skipped run that way): offer a retry instead of
        // a Library row that only says the file is gone.
        state = JobState.failed;
        error = noFileError;
        percent = 0;
        return;
      }
      percent = 100;
      finishedAt ??= DateTime.now();
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'url': url,
    'site': site,
    'title': title,
    'kind': kind.name,
    'quality': qualityLabel,
    'selector': selector,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'uploader': uploader,
    'duration': durationSec,
    'thumbUrl': thumbUrl,
    'thumbPath': thumbPath,
    'audioFormat': audioFormat,
    'audioBitrate': audioBitrate,
    'wifiOnly': wifiOnly,
    'state': state.name,
    'percent': percent,
    'error': error,
    'mediaUri': mediaUri,
    'fileName': fileName,
    'folder': folder,
    'size': sizeBytes,
    'expected': expectedBytes,
    'finishedAt': finishedAt?.millisecondsSinceEpoch,
    'preset': convertPreset,
    'clipStart': clipStart,
    'clipEnd': clipEnd,
    'subs': subtitles,
    'sponsor': sponsorBlock,
    'thumb': embedThumbnail,
    'source': sourceUri,
    'codec': codec,
    'w': width,
    'h': height,
    'paced': paced,
  };

  factory DownloadRecord.fromJson(Map<String, dynamic> j) => DownloadRecord(
    id: j['id'] as String,
    url: j['url'] as String,
    site: j['site'] as String,
    title: j['title'] as String,
    kind: MediaKind.values.byName(j['kind'] as String),
    qualityLabel: j['quality'] as String,
    selector: j['selector'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(j['createdAt'] as int),
    uploader: j['uploader'] as String?,
    durationSec: j['duration'] as int?,
    thumbUrl: j['thumbUrl'] as String?,
    thumbPath: j['thumbPath'] as String?,
    audioFormat: j['audioFormat'] as String?,
    audioBitrate: j['audioBitrate'] as int?,
    wifiOnly: (j['wifiOnly'] ?? false) as bool,
    state: JobState.values.asNameMap()[j['state']] ?? JobState.failed,
    percent: ((j['percent'] ?? 0) as num).toDouble(),
    error: j['error'] as String?,
    mediaUri: j['mediaUri'] as String?,
    fileName: j['fileName'] as String?,
    folder: j['folder'] as String?,
    sizeBytes: j['size'] as int?,
    expectedBytes: j['expected'] as int?,
    finishedAt: j['finishedAt'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(j['finishedAt'] as int),
    convertPreset: j['preset'] as String?,
    clipStart: j['clipStart'] as int?,
    clipEnd: j['clipEnd'] as int?,
    subtitles: (j['subs'] ?? false) as bool,
    sponsorBlock: (j['sponsor'] ?? false) as bool,
    embedThumbnail: (j['thumb'] ?? false) as bool,
    sourceUri: j['source'] as String?,
    codec: j['codec'] as String?,
    width: j['w'] as int?,
    height: j['h'] as int?,
    paced: (j['paced'] ?? false) as bool,
  );
}

class AppSettings {
  AppSettings({
    this.wifiOnly = false,
    this.defaultHeight = 1080,
    this.defaultKind = MediaKind.video,
    this.audioKey = 'am4a',
    this.rememberPerSite = true,
    this.onboarded = false,
    this.subtitles = false,
    this.sponsorBlock = true,
    this.embedThumbnail = true,
    this.haptics = true,
    this.parallel = 2,
    Map<String, String>? sitePrefs,
    Map<String, String>? shareChoices,
  }) : sitePrefs = sitePrefs ?? {},
       shareChoices = shareChoices ?? {};

  bool wifiOnly;
  int defaultHeight;
  MediaKind defaultKind;
  String audioKey;
  bool rememberPerSite;
  bool onboarded;
  bool subtitles;
  bool sponsorBlock;
  bool embedThumbnail;

  /// Site → quality key last used there, e.g. `youtube` → `v1080p`.
  final Map<String, String> sitePrefs;

  /// A tick when a download starts and two when it is saved.
  bool haptics;

  /// Downloads that run at once, 1 to 3.
  int parallel;

  /// Site → the share card's last button there: one of [ShareChoice]'s names.
  final Map<String, String> shareChoices;

  Map<String, dynamic> toJson() => {
    'wifiOnly': wifiOnly,
    'defaultHeight': defaultHeight,
    'defaultKind': defaultKind.name,
    'audioKey': audioKey,
    'rememberPerSite': rememberPerSite,
    'onboarded': onboarded,
    'subtitles': subtitles,
    'sponsorBlock': sponsorBlock,
    'embedThumbnail': embedThumbnail,
    'sitePrefs': sitePrefs,
    'haptics': haptics,
    'parallel': parallel,
    'shareChoices': shareChoices,
  };

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
    wifiOnly: (j['wifiOnly'] ?? false) as bool,
    defaultHeight: (j['defaultHeight'] ?? 1080) as int,
    defaultKind: MediaKind.values.asNameMap()[j['defaultKind']] ?? MediaKind.video,
    audioKey: (j['audioKey'] ?? 'am4a') as String,
    rememberPerSite: (j['rememberPerSite'] ?? true) as bool,
    onboarded: (j['onboarded'] ?? false) as bool,
    subtitles: (j['subtitles'] ?? false) as bool,
    sponsorBlock: (j['sponsorBlock'] ?? true) as bool,
    embedThumbnail: (j['embedThumbnail'] ?? true) as bool,
    sitePrefs: ((j['sitePrefs'] ?? const {}) as Map).cast<String, String>(),
    haptics: (j['haptics'] ?? true) as bool,
    parallel: ((j['parallel'] ?? 2) as int).clamp(1, 3),
    shareChoices: ((j['shareChoices'] ?? const {}) as Map).cast<String, String>(),
  );
}

/// The share card's three buttons.
enum ShareChoice { best, audio, choose }
