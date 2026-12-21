import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:fvp/fvp.dart';
import 'package:iris/features/background_playback/engine/background_queue_logic.dart';
import 'package:iris/features/meta_settings/engine/video_cache_preset.dart';
import 'package:iris/features/meta_settings/meta_settings_module.dart';
import 'package:iris/hooks/player/seek_tuning.dart'
    show
        StepIntent,
        clampStepTargetWithinWindow,
        exactStepTargetMs,
        kStepBurstWindow,
        stepDeltaWithinWindow,
        stepSeekArgs,
        stepSeekSentDelta,
        applyMpvSeekTuning;
import 'package:iris/models/file.dart';
import 'package:iris/models/player.dart';
import 'package:iris/models/store/app_state.dart' show PlayerBackend;
import 'package:iris/models/storages/storage.dart'
    show StorageType, WebDAVStorage;
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_storage_store.dart';
import 'package:iris/features/webdav_discovery/services/webdav_playback_uri.dart';
import 'package:iris/utils/check_data_source_type.dart';
import 'package:iris/utils/logger.dart';
import 'package:iris/utils/path_conv.dart' show sanitizePlayableUri;
import 'package:media_kit/media_kit.dart' as media_kit;
import 'package:media_kit_video/media_kit_video.dart' as media_kit_video;
import 'package:media_stream/media_stream.dart' show MediaStream;
import 'package:video_player/video_player.dart';

final _log = AreaKeyLog(LogKeys.player);

/// Snapshot notification cadence for the high-rate `position` stream. Transport
/// state changes bypass it entirely (see [BackgroundPlaybackEngine._notify]).
const Duration _kNotifyInterval = Duration(milliseconds: 100);

/// Secondary (副音) engine — one real, independent playback runtime per
/// process, mirroring the foreground hook's engine usage but with none of the
/// foreground-only behaviors (no AB loop, no VM session, no history/progress
/// DB writes, no wakelock). The engine never talks to another player; the
/// only cross link is the [onCompleted] callback the host scope wires to the
/// background store's advance logic.
///
/// Snapshot fields are mutated from engine events and notifications are
/// throttled to ~10/s so the control bindings (slider/progress) stay smooth
/// without flooding the widget tree.
class BackgroundPlaybackEngine extends ChangeNotifier {
  BackgroundPlaybackEngine({
    required this.backend,
    bool attachNative = true,
    bool warmOnly = false,
  }) {
    if (attachNative) _create(warmOnly: warmOnly);
  }

  final PlayerBackend backend;

  media_kit.Player? _mk;
  media_kit_video.VideoController? _mkVideo;
  VideoPlayerController? _fvp;
  VoidCallback? _fvpListener;

  final List<StreamSubscription<dynamic>> _subs = [];

  /// Called once when the current media finishes naturally. The host scope
  /// decides (repeat-one replay vs advancing the queue).
  VoidCallback? onCompleted;

  FileItem? file;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  bool isPlaying = false;
  bool isInitializing = false;
  String? errorText;

  /// True from the natural-end signal until playback actually resumes (or a new
  /// open/stop supersedes it). The cross-runtime mirror reads this to tell "the
  /// master ENDED" from "the master was PAUSED": an ended master's silence is
  /// owned by the completion continuation, so mirroring it as a pause froze the
  /// foreground on the completed file.
  bool completionPending = false;

  double _rate = 1.0;
  int _volume0to100 = 100;
  bool _ended = false;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _trailingNotify;
  int _openGen = 0;

  // ── Strict-step burst (shared control view) ──
  //
  // `asMediaPlayer()` builds a NEW view per control event, so the accumulator
  // cannot live on the view: a held Alt+arrow would then re-target the same
  // millisecond while the engine is still decoding. It lives on the engine and
  // is reset by an absolute/relative seek, a new media, or the burst timeout.
  final StepIntent _stepIntent = StepIntent();
  Timer? _stepBurstTimer;
  int? _stepTargetMs;

  /// [clearOsd] is false for the burst timeout: the accumulator is stale after
  /// it, but the OSD target of the press that just ran is still the landing the
  /// executor is about to show (a slow seek can outlive the 400 ms window).
  void _resetStepBurst({bool clearOsd = true}) {
    _stepBurstTimer?.cancel();
    _stepBurstTimer = null;
    _stepIntent.reset();
    if (clearOsd) _stepTargetMs = null;
  }

  bool get hasVideoSurface =>
      backend == PlayerBackend.mediaKit ? _mkVideo != null : _fvp != null;

  /// Current playback rate (the progress-lock jump detection needs it to know
  /// how far the position may legitimately advance between samples).
  double get rate => _rate;

  media_kit_video.VideoController? get mediaKitVideoController => _mkVideo;

  VideoPlayerController? get fvpVideoController => _fvp;

  // ── Backend construction ──

  void _create({bool warmOnly = false}) {
    if (backend == PlayerBackend.mediaKit) {
      final player = media_kit.Player(
        configuration: const media_kit.PlayerConfiguration(libass: true),
      );
      _mk = player;
      _mkVideo = media_kit_video.VideoController(player);
      // The shared seek/cache tuning the foreground hook applies to ITS mpv
      // instance. Without it the secondary runtime kept media_kit's defaults
      // (hr-seek decodes every frame, 32MiB demuxer cache), which is exactly
      // why seeking 副音 felt laggy while the video was smooth.
      unawaited(applySeekTuning());
      // Audio-first: no subtitle track while 副音 (subs belong to the
      // foreground surface).
      player.setSubtitleTrack(media_kit.SubtitleTrack.no());

      _subs.add(player.stream.playing.listen((v) {
        isPlaying = v;
        if (v) {
          _ended = false;
          completionPending = false;
        }
        // Transport state drives the fg↔bg mirror; never let the throttle drop
        // the final sample (a swallowed pause leaves the other side playing).
        _notify();
      }));
      _subs.add(player.stream.position.listen((v) {
        position = v;
        _notifyThrottled();
      }));
      _subs.add(player.stream.duration.listen((v) {
        duration = v;
        _ended = false;
        _notify();
      }));
      _subs.add(player.stream.completed.listen((_) => _fireCompleted()));
      _subs.add(player.stream.error.listen((e) {
        errorText = e;
        _log.w('background engine error: $e');
        _notify();
      }));
      return;
    }
    // fvp — the controller is created lazily per open (like the fg hook).
    // A warm-only engine allocates nothing: the empty placeholder would be
    // pointless (open() replaces it) and starting one at launch buys nothing
    // for fvp, whose heavy work happens per open anyway.
    if (warmOnly) return;
    _fvp = VideoPlayerController.networkUrl(Uri.parse(''));
  }

  void _onFvpValue(VideoPlayerController c) {
    final v = c.value;
    final bool transportChanged =
        isPlaying != v.isPlaying || duration != v.duration;
    isPlaying = v.isPlaying;
    position = v.position;
    duration = v.duration;
    if (v.isCompleted) {
      _fireCompleted();
    } else {
      _ended = false;
      if (v.isPlaying) {
        completionPending = false;
      }
    }
    if (transportChanged) {
      _notify();
    } else {
      _notifyThrottled();
    }
  }

  /// Re-applies the same mpv seek/cache tuning the foreground hook uses.
  ///
  /// Reads the live cache preset (metadata-gated, `balanced` when the gate is
  /// off) exactly like `use_media_kit_player`, so the two engines can never
  /// disagree about `hr-seek-framedrop` or the demuxer cache bounds.
  Future<void> applySeekTuning() async {
    final player = _mk;
    if (player == null) return;
    final platform = player.platform;
    if (platform is! media_kit.NativePlayer) return;
    final state = useAppStore().state;
    final preset = resolveVideoCachePreset(
      state,
      metadataEnabled:
          state.useMetadataSettings && MetaSettingsModule.ready,
    );
    await applyMpvSeekTuning(
      platform,
      cacheMaxBytes: preset.maxBytes,
      cacheBackBytes: preset.backBytes,
    );
  }

  // ── Commands ──

  /// Opens [file] (replicating the foreground open's uri/auth/FTP/local
  /// repair — keep this in sync with the foreground hook's `init`).
  ///
  /// Overlapping opens are ALLOWED on purpose (a newer open must supersede a
  /// slow one instead of waiting behind it): every call takes a generation
  /// token, and only the latest may configure/play/publish a result.
  Future<void> open(FileItem next, {required bool autoplay}) async {
    // A new media is a new coordinate space: a step burst from the previous
    // file must not chain onto it.
    _resetStepBurst();
    // An empty uri (deleted/unscanned/mapping residue) must never stall the
    // queue silently: record the failed file and the reason so the host can
    // report it and the next step re-fires on a new file identity. The
    // previous file must also stop sounding — otherwise the engine keeps
    // playing a ghost while `file` points at the entry that never opened.
    if (next.uri.isEmpty) {
      // Invalidate any open still in flight BEFORE unloading: `_haltPlayback`
      // releases the current runtime, and a slower open that still believes it
      // is current would finish by configuring/playing its media while `file`
      // and `errorText` describe THIS refused entry (a ghost track behind a
      // failure record).
      _openGen++;
      await _haltPlayback();
      file = next;
      isInitializing = false;
      errorText = 'empty uri (${backgroundMediaKey(next)})';
      _log.w('background open refused $errorText');
      _notify();
      return;
    }
    // Generation token: rapid step/seek can interleave two opens, and only the
    // LAST one may clear isInitializing / publish an error.
    final int gen = ++_openGen;
    file = next;
    isInitializing = true;
    _ended = false;
    // A new file supersedes the parked completion: the continuation has moved
    // on, so the mirror may own the pair again.
    completionPending = false;
    errorText = null;
    _notify();

    final mediaKey = backgroundMediaKey(next);

    // Resolve a wildcard WebDAV entry once and rebuild the address from the
    // storage record before either backend dials it. Failures land in
    // [errorText] — this surface has no dialog of its own.
    var playUri = next.uri;
    final bgStorage = useStorageStore().findById(next.storageId);
    if (bgStorage is WebDAVStorage) {
      final target = await webdavPlaybackTarget(bgStorage, next.path);
      if (target.uri == null) {
        if (gen == _openGen) {
          await _haltPlayback();
          errorText = target.failure!.errorDetail ??
              'webdav host unresolved (${bgStorage.host})';
          _log.w('background webdav unresolved $mediaKey: $errorText');
          isInitializing = false;
          _notify();
        }
        return;
      }
      playUri = target.uri!;
    }

    if (backend == PlayerBackend.mediaKit) {
      final player = _mk;
      if (player == null) {
        if (gen == _openGen) {
          isInitializing = false;
          _notify();
        }
        return;
      }
      final storage = bgStorage;
      final auth = storage?.getAuth();
      final needsLocalRepair = checkDataSourceType(next) == DataSourceType.file;
      final media = media_kit.Media(
        next.storageType == StorageType.ftp
            ? '${MediaStream().url}/$playUri'
            : needsLocalRepair
                ? sanitizePlayableUri(playUri)
                : playUri,
        httpHeaders: auth != null ? {'authorization': auth} : {},
      );
      try {
        // A newer open superseded this one while we awaited (WebDAV resolve, a
        // rapid step): never dial the stale media over the new one.
        if (gen != _openGen) return;
        await player.open(media, play: autoplay);
        // A stop/newer open may have landed while the native open awaited:
        // never re-configure the runtime it already unloaded.
        if (gen != _openGen) return;
        // The idempotent setters above skip a re-issue, so re-apply the current
        // volume/rate here in case the reused Player reset them on open.
        await player.setRate(_rate);
        await player.setVolume(_volume0to100.toDouble());
      } catch (e) {
        if (gen == _openGen) {
          await _haltPlayback();
          errorText = '$e';
          _log.w('background mk open failed $mediaKey: $e');
        }
      }
    } else {
      final controller = switch (checkDataSourceType(next)) {
        DataSourceType.file =>
          VideoPlayerController.file(File(sanitizePlayableUri(playUri))),
        DataSourceType.contentUri =>
          VideoPlayerController.contentUri(Uri.parse(playUri)),
        _ => VideoPlayerController.networkUrl(Uri.parse(playUri)),
      };
      final old = _fvp;
      if (old != null && _fvpListener != null) {
        old.removeListener(_fvpListener!);
      }
      _fvp = controller;
      _fvpListener = () => _onFvpValue(controller);
      controller.addListener(_fvpListener!);
      try {
        await controller.initialize();
        // Generation-gated configuration: a newer open may have superseded
        // this one while we awaited. A stale controller must never be
        // configured or played — that was the double-sound path (playing a
        // controller the newer open already replaced). The gates below fall
        // through instead of returning early so the stray disposal at the
        // end still runs for every open.
        if (gen == _openGen) await controller.setPlaybackSpeed(_rate);
        if (gen == _openGen) await controller.setVolume(_volume0to100 / 100);
        if (gen == _openGen) await controller.setLooping(false);
        if (gen == _openGen && autoplay) {
          await controller.play();
        }
      } catch (e) {
        if (gen == _openGen) {
          await _haltPlayback();
          errorText = '$e';
          _log.w('background fvp open failed $mediaKey: $e');
        }
      }
      // Only dispose a controller we actually replaced and that is no longer
      // installed (a newer open may have taken over meanwhile).
      if (old != null && old != controller && old != _fvp) {
        old.dispose();
      }
    }
    if (gen != _openGen) return;
    isInitializing = false;
    _notify();
  }

  /// Halts the CURRENT runtime AND unloads its media.
  ///
  /// A refused/failed open (empty uri, unresolved WebDAV host, backend error)
  /// must never leave the previous file sounding under a ghost [file]: a bare
  /// `pause()` would let the autoplay path resume the stale media. Unloading
  /// releases the decoder/file handle while keeping `file`/`errorText` as the
  /// failure record; the next successful open re-creates the runtime.
  Future<void> _haltPlayback() async {
    try {
      if (backend == PlayerBackend.mediaKit) {
        await _mk?.stop();
      } else {
        final controller = _fvp;
        if (controller != null) {
          if (_fvpListener != null) controller.removeListener(_fvpListener!);
          _fvpListener = null;
          _fvp = null;
          await controller.dispose();
        }
      }
    } catch (e) {
      _log.w('background halt failed: $e');
    }
    isPlaying = false;
    completionPending = false;
    position = Duration.zero;
    duration = Duration.zero;
  }

  Future<void> play() async {
    // A real play is a definite transport state: it ends the completion hold
    // even when there is nothing to resume (a refused open unloaded the
    // runtime), otherwise the mirror would stay stood down.
    completionPending = false;
    if (_ended) {
      await replay();
      return; // replay() already resumed playback.
    }
    // No loaded runtime (a refused/failed open unloaded it): playing would
    // either be a no-op or resume stale media. The host re-opens on the next
    // successful target; here it is simply nothing to start.
    if (backend == PlayerBackend.mediaKit) {
      if (_mk == null) return;
      await _mk!.play();
    } else {
      if (_fvp == null) return;
      await _fvp!.play();
    }
  }

  Future<void> pause() async {
    // An explicit pause is the owner's transport decision: it must END the
    // completion hold. Leaving the latch set stood the transport mirror down
    // for good after a pause that interleaved with a completion.
    completionPending = false;
    if (backend == PlayerBackend.mediaKit) {
      await _mk?.pause();
    } else {
      await _fvp?.pause();
    }
  }

  /// True STOP (not just pause): unloads the media and releases the
  /// decoder/file handle while keeping the warm native instance (MediaKit
  /// Player, FVP warm-empty) for the next open. Used when 副音 is switched
  /// off so the subsystem reaches a definite stopped state instead of leaving
  /// the previous file loaded — and invalidates any in-flight open, which a
  /// bare pause could never do.
  Future<void> stop() async {
    _resetStepBurst();
    // A newer generation: an open racing this stop must not publish its file
    // or configure a runtime we just unloaded.
    _openGen++;
    _ended = false;
    if (backend == PlayerBackend.mediaKit) {
      await _mk?.stop();
    } else {
      final controller = _fvp;
      if (controller != null) {
        if (_fvpListener != null) controller.removeListener(_fvpListener!);
        _fvpListener = null;
        _fvp = null;
        await controller.dispose();
      }
    }
    file = null;
    errorText = null;
    isInitializing = false;
    isPlaying = false;
    completionPending = false;
    position = Duration.zero;
    duration = Duration.zero;
    _notify();
  }

  Future<void> seek(Duration target) async {
    // A seek means "no longer parked at the natural end": drop BOTH latches so
    // a following [play] resumes AT the sought position instead of re-entering
    // [replay] (which would jump to 00:00), and so the completion hold stops
    // standing the transport mirror down. The cross-file continuation parks the
    // pair inside the file that is already open, where no re-open would ever
    // clear them.
    _ended = false;
    completionPending = false;
    final clamped = _clamp(target);
    if (backend == PlayerBackend.mediaKit) {
      await _mk?.seek(clamped);
    } else {
      await _fvp?.seekTo(clamped);
    }
  }

  Future<void> backward(int seconds) async {
    await stepRelative(-seconds * 1000);
  }

  Future<void> forward(int seconds) async {
    await stepRelative(seconds * 1000);
  }

  /// One relative STEP (← / →, double-tap, the PotPlayer tier seek).
  ///
  /// media_kit hands mpv the SAME native relative keyframe seek the foreground
  /// hook uses (`stepSeekArgs`): mpv coalesces a held burst itself and a
  /// keyframe step costs one frame decode instead of a precise seek decoding
  /// every frame from the previous keyframe. The secondary runtime used to do
  /// an ABSOLUTE `hr-seek` here, which is why stepping 副音 felt laggy.
  ///
  /// fvp has no relative seek, so it falls back to an ABSOLUTE landing computed
  /// with the shared [StepIntent] accumulator (a held key must not re-target
  /// the same millisecond while the decoder catches up).
  ///
  /// [floorMs] / [ceilingMs] are the file-local seek window the shared control
  /// view publishes under 仅当前 + 高同步. Both branches clamp through
  /// [clampStepTargetWithinWindow] so a step can never leave the window the
  /// slider is bound to (the runtime pauses 副音 at the edge, which read as a
  /// stuck video while the audio kept its own position).
  ///
  /// An UNRESOLVED duration is not a zero-length media: `stepSeekSentDelta`
  /// would clamp a backward delta to 0 and `exactStepTargetMs` any press to the
  /// head. Both are wrong, so the press falls back to a plain absolute seek,
  /// which is exactly what this path did before the relative-step change.
  Future<void> stepRelative(
    int deltaMs, {
    int? floorMs,
    int? ceilingMs,
  }) async {
    if (deltaMs == 0) return;
    final durMs = duration.inMilliseconds;
    final active = _stepBurstTimer?.isActive ?? false;
    final baseMs = _stepIntent.baseFor(
      reportedMs: position.inMilliseconds,
      lockIntentMs: null,
      deltaMs: deltaMs,
      active: active,
    );
    if (durMs <= 0) {
      final int target = clampStepTargetWithinWindow(
        targetMs: baseMs + deltaMs,
        floorMs: floorMs,
        ceilingMs: ceilingMs,
      );
      final int landing = target < 0 ? 0 : target;
      _stepIntent.note(landing, deltaMs: deltaMs);
      _armStepBurst();
      await seek(Duration(milliseconds: landing));
      return;
    }
    if (backend == PlayerBackend.mediaKit) {
      final platform = _mk?.platform;
      if (platform is media_kit.NativePlayer) {
        final int anchor = baseMs.clamp(0, durMs);
        final int windowed = stepDeltaWithinWindow(
          baseMs: anchor,
          deltaMs: stepSeekSentDelta(
            reportedMs: baseMs,
            deltaMs: deltaMs,
            durationMs: durMs,
          ),
          floorMs: floorMs,
          ceilingMs: ceilingMs,
        );
        _stepIntent.note(
          (anchor + windowed).clamp(0, durMs),
          deltaMs: deltaMs,
        );
        _armStepBurst();
        await platform.command(stepSeekArgs(windowed));
        return;
      }
    }
    final target = clampStepTargetWithinWindow(
      targetMs: exactStepTargetMs(
        baseMs: baseMs,
        deltaMs: deltaMs,
        durationMs: durMs,
      ),
      floorMs: floorMs,
      ceilingMs: ceilingMs,
    );
    _stepIntent.note(target, deltaMs: deltaMs);
    _armStepBurst();
    await seek(Duration(milliseconds: target));
  }

  void _armStepBurst() {
    _stepBurstTimer?.cancel();
    _stepBurstTimer =
        Timer(kStepBurstWindow, () => _resetStepBurst(clearOsd: false));
  }

  /// Whether a frame step can do anything: a video file is open.
  ///
  /// Shared with the caller's pre-step hook: 副音 is usually audio, and the
  /// pause + transport hold it raises would stop the pair for a step that
  /// no-ops, with nothing left to clear the hold.
  bool get frameStepApplies {
    final f = file;
    return f != null && f.type == ContentType.video;
  }

  /// One FRAME step on the secondary engine, mirroring the foreground's
  /// PotPlayer semantics: pause first, then advance/rewind one frame.
  ///
  /// The caller (the shared control bridge) owns flipping `bgAutoPlay` off
  /// through the single transport entry; this method only touches the engine.
  /// A non-video file is a no-op (the foreground guards the same way).
  Future<void> frameStep({required bool forward}) async {
    if (!frameStepApplies) return;
    await pause();
    if (backend == PlayerBackend.mediaKit) {
      final platform = _mk?.platform;
      if (platform is media_kit.NativePlayer) {
        await platform.command([forward ? 'frame-step' : 'frame-back-step']);
      }
      return;
    }
    await _fvp?.step(frames: forward ? 1 : -1);
  }

  Future<void> setRate(double rate) async {
    if (rate == _rate) return;
    _rate = rate;
    if (backend == PlayerBackend.mediaKit) {
      await _mk?.setRate(rate);
    } else {
      await _fvp?.setPlaybackSpeed(rate);
    }
  }

  Future<void> setVolume(int volume0to100) async {
    if (volume0to100 == _volume0to100) return;
    _volume0to100 = volume0to100;
    if (backend == PlayerBackend.mediaKit) {
      await _mk?.setVolume(volume0to100.toDouble());
    } else {
      await _fvp?.setVolume(volume0to100 / 100);
    }
  }

  /// Natural-end handling: reseek to the start and resume. Clears the
  /// completed latch first so [play]'s ended-guard doesn't re-enter [replay].
  Future<void> replay() async {
    _ended = false;
    await seek(Duration.zero);
    await play();
  }

  void _fireCompleted() {
    if (_ended) return;
    _ended = true;
    completionPending = true;
    isPlaying = false;
    _notify();
    onCompleted?.call();
  }

  /// Test seam: deliver the natural-end signal without a native backend.
  @visibleForTesting
  void debugFireCompleted() => _fireCompleted();

  /// Test seam: the generation token a superseding open/stop bumps. A stale
  /// `open()` compares against it and stands down when it moved.
  @visibleForTesting
  int get debugOpenGeneration => _openGen;

  // ── MediaPlayer bridge (shared controls read this while targeted) ──

  /// Builds a base [MediaPlayer] view of this engine for the shared control
  /// surface. Base only — the controls never downcast it, and the real
  /// video widgets read the raw controllers instead.
  ///
  /// [seekCeilingMs] caps every seek issued THROUGH THIS VIEW (slider,
  /// keyboard, gestures, step buttons) at a file-local position — the 仅当前
  /// + 高同步 bound keeping bg within the fg file 0–100%. [seekFloorMs] is its
  /// paired lower bound (the position mapped to fg 00:00; before it 副音 does
  /// not exist). Null = free. Internal engine seeks (alignment, tiling,
  /// mapping, replay) bypass the view and are unaffected.
  MediaPlayer asMediaPlayer({
    int? seekFloorMs,
    int? seekCeilingMs,
    Future<void> Function()? beforeFrameStep,
  }) {
    // The seek window is also the strict-step window: the OSD and the burst
    // accumulator must show the landing the picture can actually reach, not a
    // target the clamp below silently shortens.
    int clampToWindow(int ms) {
      final floor = seekFloorMs;
      final ceiling = seekCeilingMs;
      if (ceiling != null && floor != null && floor > ceiling) {
        // Empty playable window (the whole file sits outside the fg window):
        // park at the window edge instead of an out-of-range position.
        return ceiling;
      }
      if (floor != null && ms < floor) ms = floor;
      if (ceiling != null && ms > ceiling) ms = ceiling;
      return ms;
    }

    Future<void> seekCapped(Duration target, {bool resetStep = true}) async {
      // An absolute or keyframe seek leaves the strict-step burst by definition.
      // The exact-step path passes `resetStep: false` so it keeps its own sum.
      if (resetStep) _resetStepBurst();
      await seek(Duration(milliseconds: clampToWindow(target.inMilliseconds)));
    }

    return MediaPlayer(
      isInitializing: isInitializing,
      isPlaying: isPlaying,
      externalSubtitles: const [],
      position: position,
      duration: duration,
      buffer: duration, // no buffer tracking for the secondary runtime
      width: 0,
      height: 0,
      saveProgress: () async {},
      play: play,
      pause: pause,
      backward: (seconds) => stepRelative(
        -seconds * 1000,
        floorMs: seekFloorMs,
        ceilingMs: seekCeilingMs,
      ),
      forward: (seconds) => stepRelative(
        seconds * 1000,
        floorMs: seekFloorMs,
        ceilingMs: seekCeilingMs,
      ),
      // Strict (exact-landing) step: the engine's seek already lands exactly
      // (_mk.seek / mdk seekTo), but the BURST accumulation must live here, not
      // on the view (a new view is built per control event). Without it a held
      // Alt+arrow re-targets the same millisecond while the engine decodes.
      exactStepRelativeImpl: (deltaMs) {
        final totalMs = duration.inMilliseconds;
        if (totalMs <= 0) return Future<void>.value();
        final active = _stepBurstTimer?.isActive ?? false;
        final baseMs = _stepIntent.baseFor(
          reportedMs: position.inMilliseconds,
          // No position lock on the secondary runtime: the fallback is the
          // picture's own position (the step target above is not a scrub).
          lockIntentMs: null,
          deltaMs: deltaMs,
          active: active,
        );
        final targetMs = clampToWindow(exactStepTargetMs(
          baseMs: baseMs,
          deltaMs: deltaMs,
          durationMs: totalMs,
        ));
        _stepIntent.note(targetMs, deltaMs: deltaMs);
        _stepTargetMs = targetMs;
        _armStepBurst();
        return seekCapped(Duration(milliseconds: targetMs), resetStep: false);
      },
      stepIntentTargetMs: () => _stepTargetMs,
      stepBackward: () async {
        if (!frameStepApplies) return;
        await beforeFrameStep?.call();
        await frameStep(forward: false);
      },
      stepForward: () async {
        if (!frameStepApplies) return;
        await beforeFrameStep?.call();
        await frameStep(forward: true);
      },
      seek: seekCapped,
    );
  }

  @override
  void dispose() {
    _resetStepBurst();
    _trailingNotify?.cancel();
    _trailingNotify = null;
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    if (_fvp != null && _fvpListener != null) {
      _fvp!.removeListener(_fvpListener!);
    }
    _fvpListener = null;
    _fvp?.dispose();
    _fvp = null;
    _mk?.dispose();
    _mk = null;
    _mkVideo = null;
    super.dispose();
  }

  Duration _clamp(Duration target) {
    if (duration <= Duration.zero) return target;
    if (target < Duration.zero) return Duration.zero;
    if (target > duration) return duration;
    return target;
  }

  void _notifyThrottled() {
    final now = DateTime.now();
    final elapsed = now.difference(_lastNotify);
    if (elapsed >= _kNotifyInterval) {
      _notify();
      return;
    }
    // Keep a trailing notify so a coalesced burst never loses its LAST sample:
    // without it a dropped final position/state tick leaves the UI and the
    // mirror effect permanently stale.
    _trailingNotify ??= Timer(_kNotifyInterval - elapsed, () {
      _trailingNotify = null;
      _notify();
    });
  }

  void _notify() {
    _trailingNotify?.cancel();
    _trailingNotify = null;
    _lastNotify = DateTime.now();
    notifyListeners();
  }
}
