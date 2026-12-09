import 'dart:async';
import 'dart:io' show File;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';

import '../core/format.dart';
import '../core/tokens.dart';
import 'models.dart';

/// Saved audio played through a media session, so it keeps playing with the
/// app in the background or the screen locked, and the notification and lock
/// screen show the title, channel, cover, a seek bar and back 10 s, play or
/// pause and forward 10 s. Video stays on video_player and pauses in the
/// background.
class Playback extends BaseAudioHandler with SeekHandler {
  Playback._() {
    _player.playbackEventStream.listen(_publish, onError: (Object _) {});
    _player.playingStream.listen((_) => _publish(_player.playbackEvent));
    _player.durationStream.listen((d) {
      final item = mediaItem.value;
      if (d != null && item != null && item.duration != d) mediaItem.add(item.copyWith(duration: d));
    });
  }

  static Playback? _instance;

  /// Null until [start] has run, or when the media session could not start
  /// (tests, or a phone without it); the player then falls back to video_player.
  static Playback? get instance => _instance;

  /// Starts the media session once, at launch.
  static Future<void> start() async {
    try {
      _instance = await AudioService.init(
        builder: Playback._,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'dev.bolttube.playback',
          androidNotificationChannelName: 'Playback',
          androidNotificationIcon: 'drawable/ic_stat_bolttube',
          // Audio's own colour in the app; saving colours never mark playback.
          notificationColor: Hue.audio,
          androidStopForegroundOnPause: true,
          fastForwardInterval: Duration(seconds: 10),
          rewindInterval: Duration(seconds: 10),
        ),
      );
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      // Headphones pulled out: pause instead of playing out loud.
      session.becomingNoisyEventStream.listen((_) => _instance?.pause());
    } catch (e) {
      debugPrint('Media session unavailable: $e');
    }
  }

  final _player = AudioPlayer();

  /// Opens [r] and starts playing. Throws when the file cannot be opened.
  Future<void> open(DownloadRecord r) async {
    final art = r.thumbPath != null && File(r.thumbPath!).existsSync()
        ? Uri.file(r.thumbPath!)
        : (r.thumbUrl != null ? Uri.tryParse(r.thumbUrl!) : null);
    mediaItem.add(
      MediaItem(
        id: r.mediaUri!,
        title: r.title,
        artist: r.uploader ?? siteLabel(r.site),
        album: 'BoltTube',
        duration: r.durationSec != null ? Duration(seconds: r.durationSec!) : null,
        artUri: art,
      ),
    );
    await _player.setAudioSource(AudioSource.uri(Uri.parse(r.mediaUri!)));
    unawaited(play());
  }

  AudioPlayer get player => _player;

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  // The live position, not the last published one, so repeated taps add up.
  @override
  Future<void> fastForward() => _skip(AudioService.config.fastForwardInterval);

  @override
  Future<void> rewind() => _skip(-AudioService.config.rewindInterval);

  Future<void> _skip(Duration by) {
    final total = _player.duration ?? Duration.zero;
    var to = _player.position + by;
    if (to < Duration.zero) to = Duration.zero;
    if (total > Duration.zero && to > total) to = total;
    return _player.seek(to);
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      _player.setLoopMode(repeatMode == AudioServiceRepeatMode.none ? LoopMode.off : LoopMode.one);

  /// Ends playback and removes the notification.
  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  void _publish(PlaybackEvent e) {
    final playing = _player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [MediaControl.rewind, playing ? MediaControl.pause : MediaControl.play, MediaControl.fastForward],
        systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (_player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        repeatMode: _player.loopMode == LoopMode.off ? AudioServiceRepeatMode.none : AudioServiceRepeatMode.one,
      ),
    );
  }
}

/// What the player screen drives: video_player for video, the media session for
/// audio. Both report a [VideoPlayerValue], so the controls read one shape.
abstract class MediaPort implements ValueListenable<VideoPlayerValue> {
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration to);
  Future<void> setPlaybackSpeed(double speed);
  Future<void> setLooping(bool looping);
  void dispose();
}

/// A [VideoPlayerController] as a [MediaPort].
class VideoPort implements MediaPort {
  VideoPort(this.controller);

  final VideoPlayerController controller;

  @override
  VideoPlayerValue get value => controller.value;

  @override
  void addListener(VoidCallback l) => controller.addListener(l);

  @override
  void removeListener(VoidCallback l) => controller.removeListener(l);

  @override
  Future<void> play() => controller.play();

  @override
  Future<void> pause() => controller.pause();

  @override
  Future<void> seekTo(Duration to) => controller.seekTo(to);

  @override
  Future<void> setPlaybackSpeed(double speed) => controller.setPlaybackSpeed(speed);

  @override
  Future<void> setLooping(bool looping) => controller.setLooping(looping);

  @override
  void dispose() => controller.dispose();
}

/// [Playback] as a [MediaPort]: opens the record and mirrors the player's state.
class AudioPort extends ValueNotifier<VideoPlayerValue> implements MediaPort {
  AudioPort(this._p, DownloadRecord r) : super(VideoPlayerValue.uninitialized()) {
    final a = _p.player;
    _subs = [
      a.playerStateStream.listen((_) => _sync()),
      a.positionStream.listen((_) => _sync()),
      a.durationStream.listen((_) => _sync()),
      a.loopModeStream.listen((_) => _sync()),
      a.speedStream.listen((_) => _sync()),
    ];
    _p.open(r).then((_) => _sync(ready: true), onError: (Object e) => value = VideoPlayerValue.erroneous('$e'));
  }

  final Playback _p;
  late final List<StreamSubscription<Object?>> _subs;

  /// just_audio's position now, between the ~200 ms updates [value] carries.
  Duration get livePosition => _p.player.position;
  bool _ready = false;

  void _sync({bool ready = false}) {
    if (ready) _ready = true;
    if (!_ready || value.hasError) return;
    final a = _p.player;
    final total = a.duration ?? Duration.zero;
    final ended = a.processingState == ProcessingState.completed;
    value = VideoPlayerValue(
      duration: total,
      position: ended ? total : a.position,
      isInitialized: true,
      isPlaying: a.playing && !ended,
      isLooping: a.loopMode != LoopMode.off,
      playbackSpeed: a.speed,
    );
  }

  @override
  Future<void> play() async {
    // Played to the end: start over, as video_player does.
    if (_p.player.processingState == ProcessingState.completed) await _p.seek(Duration.zero);
    await _p.play();
  }

  @override
  Future<void> pause() => _p.pause();

  @override
  Future<void> seekTo(Duration to) => _p.seek(to);

  @override
  Future<void> setPlaybackSpeed(double speed) => _p.setSpeed(speed);

  @override
  Future<void> setLooping(bool looping) =>
      _p.setRepeatMode(looping ? AudioServiceRepeatMode.one : AudioServiceRepeatMode.none);

  /// Leaving the player ends playback, so no notification is left for a closed screen.
  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    unawaited(_p.stop());
    super.dispose();
  }
}
