import '../bridge/engine.g.dart' show MediaKind;
import '../data/models.dart';

/// Apps a saved video can be posted to as it is, without converting.
enum PostTarget { whatsapp, instagram }

/// The limits of the WhatsApp Chat and Instagram Reels and Feed presets in
/// lib/core/presets.dart (see Converter.kt): H.264, WhatsApp under 64 MB with
/// the long side at most 1280 px, Instagram portrait from 9:16 to 4:5 with the
/// long side at most 1920 px.
const whatsappMaxBytes = 64 * 1024 * 1024;
const whatsappMaxSide = 1280;
const instagramMaxSide = 1920;

/// Where [r] can be posted as it is. Empty for audio, missing files and
/// videos whose codec or frame is unknown.
///
/// shortcut: the codec is the stream asked for, not read back from the file,
/// so a site that falls back to another stream can be counted wrongly; probe
/// the saved file with ffmpeg if that shows up.
Set<PostTarget> postTargets(DownloadRecord r) {
  if (r.kind != MediaKind.video || r.missing || !r.isDone) return const {};
  final out = <PostTarget>{};
  // A file converted for an app is made to that app's limits.
  final preset = r.convertPreset;
  if (preset != null && preset.startsWith('wa_')) out.add(PostTarget.whatsapp);
  if (preset != null && preset.startsWith('ig_')) out.add(PostTarget.instagram);

  final h264 = preset != null || (r.codec?.toUpperCase().replaceAll('.', '') == 'H264');
  final w = r.width, h = r.height, size = r.sizeBytes;
  if (!h264 || w == null || h == null || w <= 0 || h <= 0) return out;
  final longSide = w > h ? w : h;
  if (size != null && size <= whatsappMaxBytes && longSide <= whatsappMaxSide) out.add(PostTarget.whatsapp);
  final aspect = w / h;
  // 9:16 is 0.5625 and 4:5 is 0.8; a pixel of rounding either way still fits.
  if (aspect >= 0.555 && aspect <= 0.81 && longSide <= instagramMaxSide) out.add(PostTarget.instagram);
  return out;
}
