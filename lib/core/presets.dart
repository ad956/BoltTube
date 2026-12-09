/// Re-encode targets. The ids match android/.../engine/Converter.kt, which owns the ffmpeg settings.
class ConvertPreset {
  const ConvertPreset(this.id, this.group, this.label, this.detail, {this.maxSeconds});

  final String id;
  final String group;
  final String label;
  final String detail;
  final int? maxSeconds;

  /// A note when the source is longer than the platform allows, else null.
  String? lengthNote(int? durationSec) {
    if (maxSeconds == null || durationSec == null || durationSec <= maxSeconds!) return null;
    return 'Keeps the first $maxSeconds seconds';
  }
}

const convertPresets = <ConvertPreset>[
  ConvertPreset('ig_reels', 'Instagram', 'Reels', '9:16 · 1080×1920 · H.264'),
  ConvertPreset('ig_story', 'Instagram', 'Story', '9:16 · up to 60 s', maxSeconds: 60),
  ConvertPreset('ig_feed', 'Instagram', 'Feed post', '4:5 · 1080×1350'),
  ConvertPreset('wa_status', 'WhatsApp', 'Status', 'Up to 90 s · 720p', maxSeconds: 90),
  ConvertPreset('wa_chat', 'WhatsApp', 'Chat', 'Under 64 MB · 720p'),
  ConvertPreset('mp4', 'Anywhere', 'Plays everywhere', 'MP4 · H.264 and AAC'),
];

ConvertPreset? presetById(String? id) {
  for (final p in convertPresets) {
    if (p.id == id) return p;
  }
  return null;
}
