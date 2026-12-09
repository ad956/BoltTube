import '../bridge/engine.g.dart' show MediaKind;

/// One row in the download sheet's quality list.
class QualityOption {
  const QualityOption({
    required this.key,
    required this.kind,
    required this.label,
    required this.detail,
    required this.selector,
    this.sizeBytes,
    this.approx = false,
    this.height,
    this.audioFormat,
    this.audioBitrate,
    this.codec,
    this.frameWidth,
    this.frameHeight,
  });

  /// The video stream's codec, e.g. `H.264`, and its frame in pixels.
  final String? codec;
  final int? frameWidth;
  final int? frameHeight;

  /// Stable across links, used to remember the choice per site, e.g. `v1080p60`.
  final String key;
  final MediaKind kind;
  final String label;
  final String detail;
  final String selector;
  final int? sizeBytes;
  final bool approx;
  final int? height;
  final String? audioFormat;
  final int? audioBitrate;
}

class _Fmt {
  _Fmt(Map<String, dynamic> j, this.duration)
    : id = '${j['format_id']}',
      ext = (j['ext'] ?? '') as String,
      vcodec = (j['vcodec'] ?? 'none') as String,
      acodec = (j['acodec'] ?? 'none') as String,
      height = (j['height'] as num?)?.toInt(),
      width = (j['width'] as num?)?.toInt(),
      fps = (j['fps'] as num?)?.round(),
      tbr = (j['tbr'] as num?)?.toDouble(),
      abr = (j['abr'] as num?)?.toDouble(),
      exact = (j['filesize'] as num?)?.toInt(),
      approxSize = (j['filesize_approx'] as num?)?.toInt(),
      protocol = (j['protocol'] ?? '') as String,
      note = (j['format_note'] ?? '') as String;

  final String id, ext, vcodec, acodec, protocol, note;
  final int? height, width, fps, exact, approxSize;

  /// The short side, so a portrait 1080×1920 video reads as 1080p.
  int? get lines => height == null ? null : (width != null && width! < height! ? width : height);
  final double? tbr, abr;
  final double? duration;

  bool get hasVideo => vcodec != 'none' && height != null;
  bool get hasAudio => acodec != 'none';
  bool get usable =>
      ext != 'mhtml' && !protocol.contains('mhtml') && !note.contains('storyboard');

  /// Size in bytes and whether it is an estimate.
  (int?, bool) get size {
    if (exact != null && exact! > 0) return (exact, false);
    if (approxSize != null && approxSize! > 0) return (approxSize, true);
    if (tbr != null && duration != null) {
      return ((tbr! * 1000 / 8 * duration!).round(), true);
    }
    return (null, true);
  }

  String get codec {
    final c = vcodec.toLowerCase();
    if (c.startsWith('avc')) return 'H.264';
    if (c.startsWith('vp9') || c.startsWith('vp09')) return 'VP9';
    if (c.startsWith('av01')) return 'AV1';
    if (c.startsWith('hev') || c.startsWith('hvc')) return 'HEVC';
    return ext.toUpperCase();
  }

  bool get isAvcMp4 => vcodec.toLowerCase().startsWith('avc') && ext == 'mp4';
}

List<QualityOption> videoOptions(List<Map<String, dynamic>> formats, num? duration) {
  final all = formats.map((f) => _Fmt(f, duration?.toDouble())).where((f) => f.usable).toList();
  final audios = all.where((f) => f.hasAudio && !f.hasVideo).toList();
  final groups = <String, List<_Fmt>>{};
  for (final f in all.where((f) => f.hasVideo)) {
    final fps = (f.fps ?? 30) > 30 ? 60 : 30;
    groups.putIfAbsent('${f.lines}p${fps == 60 ? '60' : ''}', () => []).add(f);
  }

  final options = <QualityOption>[];
  groups.forEach((label, list) {
    final height = list.first.lines!;
    list.sort((a, b) {
      // Up to 1080p prefer H.264 in MP4: it plays everywhere. Above that, the best stream.
      if (height <= 1080 && a.isAvcMp4 != b.isAvcMp4) return a.isAvcMp4 ? -1 : 1;
      final progressive = (b.hasAudio ? 1 : 0) - (a.hasAudio ? 1 : 0);
      if (progressive != 0 && audios.isEmpty) return progressive;
      return (b.tbr ?? 0).compareTo(a.tbr ?? 0);
    });
    final video = list.first;
    var (bytes, approx) = video.size;
    var selector = video.id;
    if (!video.hasAudio && audios.isNotEmpty) {
      final audio = _bestAudio(audios, preferM4a: video.ext == 'mp4');
      final (aBytes, aApprox) = audio.size;
      bytes = bytes == null || aBytes == null ? null : bytes + aBytes;
      approx = approx || aApprox;
      selector = '${video.id}+${audio.id}';
    }
    final fpsText = (video.fps ?? 0) > 0 ? ' · ${video.fps} fps' : '';
    options.add(
      QualityOption(
        key: 'v$label',
        kind: MediaKind.video,
        label: switch (height) {
          >= 4320 => label.replaceFirst('${height}p', '8K'),
          >= 2160 => label.replaceFirst('${height}p', '4K'),
          _ => label,
        },
        detail: '${video.codec}$fpsText',
        selector: '$selector/b[height<=${video.height}]/b',
        sizeBytes: bytes,
        approx: approx,
        height: height,
        codec: video.codec,
        frameWidth: video.width,
        frameHeight: video.height,
      ),
    );
  });
  options.sort((a, b) {
    final h = b.height!.compareTo(a.height!);
    return h != 0 ? h : b.label.compareTo(a.label);
  });
  return options;
}

_Fmt _bestAudio(List<_Fmt> audios, {required bool preferM4a}) {
  final sorted = [...audios]..sort((a, b) {
    if (preferM4a && (a.ext == 'm4a') != (b.ext == 'm4a')) return a.ext == 'm4a' ? -1 : 1;
    return (b.abr ?? b.tbr ?? 0).compareTo(a.abr ?? a.tbr ?? 0);
  });
  return sorted.first;
}

List<QualityOption> audioOptions(List<Map<String, dynamic>> formats, num? duration) {
  final all = formats.map((f) => _Fmt(f, duration?.toDouble())).where((f) => f.usable).toList();
  final audios = all.where((f) => f.hasAudio && !f.hasVideo).toList();
  int? estimate(int kbps) => duration == null ? null : (kbps * 1000 / 8 * duration).round();

  final options = <QualityOption>[];
  final m4a = audios.where((f) => f.ext == 'm4a').toList();
  if (m4a.isNotEmpty) {
    final best = _bestAudio(m4a, preferM4a: true);
    final (bytes, approx) = best.size;
    final kbps = (best.abr ?? best.tbr)?.round();
    options.add(
      QualityOption(
        key: 'am4a',
        kind: MediaKind.audio,
        label: 'M4A',
        detail: kbps == null ? 'Original quality' : '$kbps kbps · original',
        selector: best.id,
        sizeBytes: bytes,
        approx: approx,
        audioFormat: 'm4a',
      ),
    );
  } else {
    options.add(
      QualityOption(
        key: 'am4a',
        kind: MediaKind.audio,
        label: 'M4A',
        detail: '128 kbps',
        selector: 'ba/b',
        sizeBytes: estimate(128),
        approx: true,
        audioFormat: 'm4a',
        audioBitrate: 128,
      ),
    );
  }
  for (final kbps in const [320, 128]) {
    options.add(
      QualityOption(
        key: 'amp3$kbps',
        kind: MediaKind.audio,
        label: 'MP3',
        detail: '$kbps kbps',
        selector: 'ba/b',
        sizeBytes: estimate(kbps),
        approx: true,
        audioFormat: 'mp3',
        audioBitrate: kbps,
      ),
    );
  }
  return options;
}

/// One quality for many links at once (a playlist or a pasted list), chosen
/// before their formats are known: each is a height cap yt-dlp applies per
/// link, preferring H.264 with M4A so the file plays everywhere.
List<QualityOption> batchOptions() => [
  for (final (h, label) in const [(2160, '4K'), (1080, '1080p'), (720, '720p'), (480, '480p')])
    QualityOption(
      key: 'v${h}p',
      kind: MediaKind.video,
      label: label,
      detail: h > 1080 ? 'Best up to 4K' : 'Up to $label · H.264 when there is one',
      selector: h > 1080
          ? 'bv*[height<=$h]+ba/b[height<=$h]/b'
          : 'bv*[height<=$h][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=$h]+ba/b[height<=$h]/b',
      height: h,
      approx: true,
    ),
  const QualityOption(key: 'am4a', kind: MediaKind.audio, label: 'M4A', detail: 'Original quality', selector: 'ba[ext=m4a]/ba/b', audioFormat: 'm4a'),
  const QualityOption(key: 'amp3320', kind: MediaKind.audio, label: 'MP3', detail: '320 kbps', selector: 'ba/b', audioFormat: 'mp3', audioBitrate: 320),
];

/// The option to pre-select: the remembered key, else the default height, else the first.
QualityOption? pickDefault(
  List<QualityOption> options, {
  String? rememberedKey,
  int defaultHeight = 1080,
}) {
  if (options.isEmpty) return null;
  for (final o in options) {
    if (o.key == rememberedKey) return o;
  }
  if (options.first.kind == MediaKind.audio) return options.first;
  return options.firstWhere(
    (o) => (o.height ?? 0) <= defaultHeight,
    orElse: () => options.last,
  );
}
