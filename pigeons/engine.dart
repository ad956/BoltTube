import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/bridge/engine.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/dev/bolttube/bridge/Engine.g.kt',
    kotlinOptions: KotlinOptions(package: 'dev.bolttube.bridge'),
    dartPackageName: 'bolttube',
  ),
)
/// [image] is a photo, or any file of a post that yt-dlp does not save, fetched with gallery-dl.
enum MediaKind { video, audio, image }

enum JobState {
  queued,
  waitingNetwork,
  downloading,
  postprocessing,
  saving,
  done,
  paused,
  failed,
  canceled,
}

class DownloadSpec {
  DownloadSpec({
    required this.jobId,
    required this.url,
    required this.title,
    required this.kind,
    required this.formatSelector,
    required this.wifiOnly,
  });

  String jobId;
  String url;
  String title;
  MediaKind kind;

  /// A yt-dlp format expression, passed to `-f` as a single argument. For
  /// [MediaKind.image] it is the file's number in the post, from 1.
  String formatSelector;

  /// Target audio format when [kind] is audio, e.g. `m4a` or `mp3`.
  String? audioFormat;

  /// Audio bitrate in kbps for conversions, e.g. 320.
  int? audioBitrate;

  bool wifiOnly;

  /// Re-encode for a platform after downloading, e.g. `ig_reels`. See lib/core/presets.dart.
  String? convertPreset;

  /// Download only this part, in seconds.
  int? clipStart;
  int? clipEnd;

  bool? subtitles;
  bool? sponsorBlock;
  bool? embedThumbnail;

  /// When set, nothing is downloaded: this saved file is converted with [convertPreset].
  String? sourceUri;

  /// The video's still (a URL or file path), shown on the home-screen widget.
  String? thumbnail;

  /// One entry of a playlist: yt-dlp waits between requests so many jobs in a
  /// row look less like a bot.
  bool? paced;
}

class JobUpdate {
  JobUpdate({required this.jobId, required this.state, required this.percent});

  String jobId;
  JobState state;
  double percent;
  int? etaSec;
  int? speedBps;
  String? error;
  String? mediaUri;
  String? fileName;
  String? folder;
  int? sizeBytes;
}

@HostApi()
abstract class EngineApi {
  /// Unpacks Python, yt-dlp and ffmpeg on first run and updates yt-dlp once a day.
  @async
  String init();

  /// Returns yt-dlp's single JSON document for [url].
  @async
  String fetchInfo(String url);

  /// The entries of a playlist, without their formats: yt-dlp's `--flat-playlist -J`.
  @async
  String fetchPlaylist(String url);

  /// The files of a post (photos, a carousel), as gallery-dl's `--dump-json`
  /// messages; `[3, url, metadata]` is one file.
  @async
  String fetchGallery(String url);

  String enqueue(DownloadSpec spec);

  /// How many downloads run at once, 1 to 3.
  void setParallel(int slots);

  /// A saved song's loudness, one byte per 1/30 s, computed once with ffmpeg
  /// and kept by [jobId]. Null when it can't be read.
  @async
  Uint8List? loudness(String jobId, String uri);

  /// Stops the download and keeps partial files so [enqueue] can continue it.
  void pause(String jobId);

  void cancel(String jobId);

  /// The last known state of every job, to catch up after the app was closed.
  @async
  List<JobUpdate> listJobs();

  @async
  String updateEngine();

  String? takePendingSharedUrl();

  void requestNotifications();

  void openFile(String uri);

  void shareFiles(List<String> uris);

  bool deleteFile(String uri);

  bool fileExists(String uri);

  /// Free and total bytes on shared storage.
  List<int> storageBytes();

  void openStorageSettings();
}

@FlutterApi()
abstract class EngineEvents {
  void onJobUpdate(JobUpdate update);

  void onIncomingUrl(String url);
}
