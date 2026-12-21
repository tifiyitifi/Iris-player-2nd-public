import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/background_playback/engine/background_queue_logic.dart';
import 'package:iris/features/background_playback/services/bg_projection.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/background_playback/view/bg_projection_scope.dart';

/// The one progress surface view of the parked 副音 projection.
///
/// Only the position axis and the seek surface differ from the engine view:
/// the transport (play/pause, step, save) stays whatever [MediaPlayer] the
/// surrounding tree provides - the foreground's while the pair is parked.
class BgProjectedSliderView {
  const BgProjectedSliderView({
    required this.position,
    required this.duration,
    required this.buffer,
    required this.seek,
    required this.finishSeek,
    required this.cancelSeek,
  });

  final Duration position;
  final Duration duration;
  final Duration buffer;

  /// Previews the drag (the thumb follows) without touching the engine or the
  /// DB - a per-tick commit would flood both.
  final Future<void> Function(Duration) seek;

  /// Commits ONCE: re-pins the pair offset and queues the lock target.
  final Future<void> Function(Duration) finishSeek;

  /// Drops an uncommitted preview (a cancelled drag).
  ///
  /// A preview that was never committed owns the thumb, so without this a
  /// cancelled gesture would freeze the bar on a landing that never happened.
  final Future<void> Function() cancelSeek;
}

/// One slider-local preview of the thumb.
///
/// [dragging] is true between the first drag tick and the release: while it is
/// set the preview owns the thumb, because the projection still describes the
/// PRE-drag position. After the release the preview only survives until the
/// projection publishes a new target ([baselineTargetMs] differs), so the bar
/// hands the thumb back to the projection instead of freezing on the drop point
/// (the field "drag to 10:00, release, and the bar stays at 10:00 forever").
typedef _SliderPreview = ({
  int index,
  int ms,
  bool dragging,
  int baselineTargetMs,
});

/// Resolves the projected view for one slider, or null when the engine's own
/// [MediaPlayer] applies (audible pair, no UI target, no trustworthy
/// projection).
///
/// Deliberately slider-local: the projection is a DISPLAY of the progress
/// axis. Publishing it through the shared [MediaPlayer] provider would hand
/// every other control in the bar a view whose seek only previews (the jump
/// dialog) and whose capability stubs hide the subtitle/audio menus - the
/// gesture layer must keep driving the video while the pair is parked.
BgProjectedSliderView? useBgProjectedSliderView(
  BuildContext context, {
  bool enabled = true,
}) {
  final bg = useBackgroundPlaybackStore();
  final targets = bg.select(
    context,
    (s) => (ui: s.bgUiTarget, transport: s.bgTransportTarget),
  );
  final projection = BgProjectionScope.maybeOf(context);
  // Drag preview: the view is immutable and the seek only previews, so the
  // thumb needs local state. Keyed by queue index - a projection that moved
  // to another file silently invalidates it.
  final preview = useState<_SliderPreview?>(null);

  final p = projection?.value;
  final target = p?.target;
  final BgNaturalTarget? natural =
      target is BgNaturalTarget ? target : null;
  final bool usable = enabled &&
      targets.ui &&
      !targets.transport &&
      projection != null &&
      p != null &&
      natural != null;
  final int fileIndex = usable ? natural.fileIndex : -1;
  final int fileDurationMs =
      usable && fileIndex >= 0 && fileIndex < p.timeline.length
          ? p.timeline.durationsMs[fileIndex]
          : 0;
  final bool ready = usable && fileDurationMs > 0;
  final int targetMs = ready ? natural.localMs : 0;

  // Hand the thumb back to the projection once it published a target of its
  // own. A committed seek re-pins the offset, and the runtime publishes the new
  // landing on its next sample; from that moment the bar must follow again.
  useEffect(() {
    final current = preview.value;
    if (current == null) return null;
    if (current.dragging) return null;
    final bool stale = !ready ||
        current.index != fileIndex ||
        targetMs != current.baselineTargetMs;
    if (stale) preview.value = null;
    return null;
  }, [ready, fileIndex, targetMs]);

  if (!ready) return null;
  final int prefixMs = p.timeline.offsetOf(fileIndex);
  final int fgAnchorMs = p.fgMs ?? -1;
  final String anchorKey = fileIndex < bg.state.queue.length
      ? backgroundMediaKey(bg.state.queue[fileIndex])
      : '';

  final _SliderPreview? local = preview.value;
  final bool previewApplies = local != null && local.index == fileIndex;
  final int displayMs =
      previewApplies ? local.ms.clamp(0, fileDurationMs) : targetMs;

  return BgProjectedSliderView(
    position: Duration(milliseconds: displayMs),
    duration: Duration(milliseconds: fileDurationMs),
    buffer: Duration(milliseconds: fileDurationMs),
    seek: (d) async {
      preview.value = (
        index: fileIndex,
        ms: d.inMilliseconds.clamp(0, fileDurationMs),
        dragging: true,
        baselineTargetMs: targetMs,
      );
    },
    finishSeek: (d) async {
      final int targetLocalMs = d.inMilliseconds.clamp(0, fileDurationMs);
      if (fgAnchorMs < 0 || anchorKey.isEmpty) {
        // Nothing was committed (no foreground anchor / the row's key is
        // unknown), so the bar must not keep showing a landing that never
        // happened.
        preview.value = null;
        return;
      }
      preview.value = (
        index: fileIndex,
        ms: targetLocalMs,
        dragging: false,
        baselineTargetMs: targetMs,
      );
      // Re-pin so the projection lands where the user dropped it: without it
      // the bar springs back to the pre-drag position.
      final int virtualOffsetMs = fgAnchorMs - (prefixMs + targetLocalMs);
      final bool accepted = await bg.requestProjectedSeek(
        index: fileIndex,
        targetMs: targetLocalMs,
        fileLocalOffsetMs: virtualOffsetMs + prefixMs,
        virtualOffsetMs: virtualOffsetMs,
        anchorKey: anchorKey,
      );
      if (!accepted) {
        // The landing was refused (the run turned off or the row left the
        // queue): hand the thumb back instead of freezing it on a point that
        // never happened.
        preview.value = null;
      }
    },
    cancelSeek: () async {
      // The preview was never committed: hand the thumb back to the projection.
      preview.value = null;
    },
  );
}
