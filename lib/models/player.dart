import 'package:flutter/material.dart';
import 'package:iris/models/file.dart';
import 'package:iris/utils/seek_tail_guard.dart';
import 'package:media_kit/media_kit.dart' as media_kit;
import 'package:media_kit_video/media_kit_video.dart' as media_kit_video;
import 'package:video_player/video_player.dart';

/// One sync nudge = 0.5s — the canonical step shared by the keyboard scheme
/// (features/windows/desktop_keyboard) and any track-panel controls.
const Duration kSyncStep = Duration(milliseconds: 500);

class MediaPlayer {
  final bool isInitializing;
  final bool isPlaying;
  final List<Subtitle> externalSubtitles;
  final Duration position;
  final Duration duration;
  final Duration buffer;
  final double width;
  final double height;
  final Future<void> Function() saveProgress;
  final Future<void> Function() play;
  final Future<void> Function() pause;
  final Future<void> Function(int) backward;
  final Future<void> Function(int) forward;

  /// Backend implementation of the strict relative step: the landing is the
  /// requested time EXACTLY, not a keyframe. Real players supply one that
  /// shares the ←/→ burst accumulator (see the two player hooks); stub players
  /// in tests may leave it null and fall back to [exactStepRelative]'s plain
  /// absolute seek.
  final Future<void> Function(int)? exactStepRelativeImpl;

  final Future<void> Function() stepBackward;
  final Future<void> Function() stepForward;
  final Future<void> Function(Duration) seek;

  /// Seek honouring the explicit "finish this item" intent: the landing may sit
  /// ON the media end, which raises `completed` and advances to the next entry.
  /// Only a scrub RELEASE at 100% may use it (see `isSeekReleaseFinish` in
  /// `utils/seek_tail_guard.dart`); every live drag tick stops at the shared tail
  /// guard instead so the engine never reaches EOF mid-gesture.
  ///
  /// Null when the backend cannot express the intent — callers then fall back to
  /// [seek], whose landing stays inside the guard (the drag simply parks just
  /// before the end instead of advancing).
  final Future<void> Function(Duration)? finishSeek;

  /// Latest accumulated step-seek target (ms, on the same axis as [position])
  /// while a ← / → / double-tap step burst is heading to its target, else null.
  /// The OSD reads this instead of the pre-seek [position] snapshot so the
  /// shown time matches where the seek is heading rather than where it just
  /// was. Null on backends without a Dart-side step accumulator.
  final int? Function()? stepIntentTargetMs;

  /// 虚拟剪播: re-times an external subtitle onto the virtual (cut) timeline.
  ///
  /// Returns the URI to hand the engine, or null when it cannot be re-timed —
  /// in which case the callback has already explained why and the caller must
  /// NOT load the original (a mis-timed subtitle is worse than none).
  /// A null callback means no fake-cut session is active.
  final Future<String?> Function(String uri, String name)? remapSubtitleForCut;

  // ── Capability stubs (P0 track/sync features) ──
  //
  // Backends without the underlying capability keep these as silent no-ops;
  // UI entry points consult the getters so unsupported controls are never
  // offered (fvp: no multi-track sync / delay properties).
  bool get supportsTrackSelection => false;
  bool get supportsSyncAdjustment => false;

  /// Live visibility of the subtitle layer (hide = select the "no" track).
  bool get subtitlesVisible => true;

  Future<void> cycleSubtitleTrack() async {}
  Future<void> cycleAudioTrack() async {}
  Future<void> setSubtitlesVisible(bool visible) async {}

  /// [direction] is +1 (advance/later) or -1 (delay/earlier), one 0.5s step
  /// per call (see desktop_keyboard/controller/sync_steps.dart).
  Future<void> nudgeSubtitleSync(int direction) async {}
  Future<void> resetSubtitleSync() async {}
  Future<void> nudgeAudioSync(int direction) async {}
  Future<void> resetAudioSync() async {}

  /// Strict relative step signed in milliseconds: the landing is the requested
  /// time, not a keyframe. A backend implementation keeps the step accumulator
  /// alive across a held key; the fallback still lands exactly (without
  /// accumulation) for stub players that do not drive a real engine.
  Future<void> exactStepRelative(int deltaMs) {
    final impl = exactStepRelativeImpl;
    if (impl != null) return impl(deltaMs);
    final int totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return Future<void>.value();
    final int target =
        (position.inMilliseconds + deltaMs).clamp(0, seekTailMaxMs(totalMs));
    return seek(Duration(milliseconds: target));
  }

  MediaPlayer({
    required this.isInitializing,
    required this.isPlaying,
    required this.externalSubtitles,
    required this.position,
    required this.duration,
    required this.buffer,
    required this.width,
    required this.height,
    required this.saveProgress,
    required this.play,
    required this.pause,
    required this.backward,
    required this.forward,
    this.exactStepRelativeImpl,
    required this.stepBackward,
    required this.stepForward,
    required this.seek,
    this.finishSeek,
    this.stepIntentTargetMs,
    this.remapSubtitleForCut,
  });
}

class MediaKitPlayer extends MediaPlayer {
  final media_kit.Player player;
  final media_kit_video.VideoController controller;
  final media_kit.SubtitleTrack subtitle;
  final List<media_kit.SubtitleTrack> subtitles;
  final media_kit.AudioTrack audio;
  final List<media_kit.AudioTrack> audios;

  double _subtitleDelaySeconds = 0;
  double _audioDelaySeconds = 0;
  media_kit.SubtitleTrack? _trackBeforeHide;

  static const String _kSubDelayProp = 'sub-delay';
  static const String _kAudioDelayProp = 'audio-delay';

  @override
  bool get supportsTrackSelection => true;

  @override
  bool get supportsSyncAdjustment => true;

  @override
  bool get subtitlesVisible => subtitle.id != 'no';

  Future<void> _applyDelay(String property, double seconds) async {
    final platform = player.platform;
    if (platform is media_kit.NativePlayer) {
      await platform.setProperty(property, seconds.toString());
    }
  }

  @override
  Future<void> cycleSubtitleTrack() async {
    if (subtitles.isEmpty) return;
    final idx = subtitles.indexOf(subtitle);
    final next = subtitles[(idx + 1) % subtitles.length];
    await player.setSubtitleTrack(next);
  }

  @override
  Future<void> cycleAudioTrack() async {
    if (audios.isEmpty) return;
    final idx = audios.indexOf(audio);
    final next = audios[(idx + 1) % audios.length];
    await player.setAudioTrack(next);
  }

  @override
  Future<void> setSubtitlesVisible(bool visible) async {
    if (!visible) {
      if (subtitle.id != 'no') _trackBeforeHide = subtitle;
      await player.setSubtitleTrack(media_kit.SubtitleTrack.no());
      return;
    }
    await player.setSubtitleTrack(_trackBeforeHide ?? media_kit.SubtitleTrack.auto());
    _trackBeforeHide = null;
  }

  @override
  Future<void> nudgeSubtitleSync(int direction) async {
    _subtitleDelaySeconds =
        _subtitleDelaySeconds + direction * (kSyncStep.inMilliseconds / 1000.0);
    await _applyDelay(_kSubDelayProp, _subtitleDelaySeconds);
  }

  @override
  Future<void> resetSubtitleSync() async {
    _subtitleDelaySeconds = 0;
    await _applyDelay(_kSubDelayProp, 0);
  }

  @override
  Future<void> nudgeAudioSync(int direction) async {
    _audioDelaySeconds = _audioDelaySeconds + direction * (kSyncStep.inMilliseconds / 1000.0);
    await _applyDelay(_kAudioDelayProp, _audioDelaySeconds);
  }

  @override
  Future<void> resetAudioSync() async {
    _audioDelaySeconds = 0;
    await _applyDelay(_kAudioDelayProp, 0);
  }

  MediaKitPlayer({
    required this.player,
    required this.controller,
    required this.subtitle,
    required this.subtitles,
    required super.externalSubtitles,
    required this.audio,
    required this.audios,
    required super.isInitializing,
    required super.isPlaying,
    required super.position,
    required super.duration,
    required super.buffer,
    required super.width,
    required super.height,
    required super.saveProgress,
    required super.play,
    required super.pause,
    required super.backward,
    required super.forward,
    super.exactStepRelativeImpl,
    required super.stepBackward,
    required super.stepForward,
    required super.seek,
    super.finishSeek,
    super.stepIntentTargetMs,
    super.remapSubtitleForCut,
  });
}

class FvpPlayer extends MediaPlayer {
  final VideoPlayerController controller;
  final ValueNotifier<int?> externalSubtitle;

  FvpPlayer({
    required this.controller,
    required super.isInitializing,
    required super.isPlaying,
    required this.externalSubtitle,
    required super.externalSubtitles,
    required super.position,
    required super.duration,
    required super.buffer,
    required super.width,
    required super.height,
    required super.saveProgress,
    required super.play,
    required super.pause,
    required super.backward,
    required super.forward,
    super.exactStepRelativeImpl,
    required super.stepBackward,
    required super.stepForward,
    required super.seek,
    super.finishSeek,
    super.stepIntentTargetMs,
  });
}
