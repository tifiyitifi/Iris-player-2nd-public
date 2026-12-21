import 'package:iris/features/background_playback/model/domain/background_mapping.dart';
import 'package:iris/features/background_playback/resolver/active_mapping_resolver.dart';
import 'package:iris/features/background_playback/resolver/mapping_binding.dart';
import 'package:iris/features/background_playback/services/background_lock_mapping.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;

/// What the 副音 target would play at one foreground moment.
sealed class BgProjectionTarget {
  const BgProjectionTarget();
}

/// A landing on the natural 副音 queue.
class BgNaturalTarget extends BgProjectionTarget {
  const BgNaturalTarget({
    required this.fileIndex,
    required this.localMs,
    required this.virtualMs,
    required this.wrapped,
  });

  final int fileIndex;
  final int localMs;
  final int virtualMs;

  /// True when the target overflowed and wrapped back to the queue head.
  final bool wrapped;

  @override
  String toString() =>
      'BgNaturalTarget(file: $fileIndex, local: $localMs, virtual: $virtualMs, wrapped: $wrapped)';
}

/// A landing inside a saved A/P/B mapping, which outranks the natural timeline
/// for its whole span.
class BgMappedTarget extends BgProjectionTarget {
  const BgMappedTarget({
    required this.storageId,
    required this.path,
    required this.localMs,
  });

  final String storageId;
  final String path;
  final int localMs;

  @override
  String toString() =>
      'BgMappedTarget($storageId:$path, local: $localMs)';
}

/// One row of the tiled 副音 slider.
class BgProjectionRow {
  const BgProjectionRow({
    required this.index,
    required this.startMs,
    required this.durationMs,
    this.greyed = false,
  });

  /// Queue index this row draws.
  final int index;

  /// Virtual start of the row.
  final int startMs;

  final int durationMs;

  /// "No media" row: the non-looping list ended here.
  final bool greyed;

  @override
  String toString() =>
      'BgProjectionRow($index, $startMs+$durationMs, greyed: $greyed)';
}

/// One pure frame of the 副音-target UI.
///
/// The slider must show what 副音 WOULD play at the current foreground moment
/// even while the engine is parked outside the effective range, so nothing here
/// reads the engine or any store: the inputs are the queue's durations, where
/// the engine currently is, the pair's offset and the active saved mappings.
/// It composes the existing pure pieces (the queue timeline, the lock mapping,
/// [ActiveMappingResolver]) instead of re-deriving them.
class BgProjection {
  const BgProjection({
    required this.timeline,
    required this.currentIndex,
    required this.currentLocalMs,
    required this.currentVirtualMs,
    required this.fgMs,
    required this.mapping,
    required this.target,
    required this.continuation,
    required this.exhausted,
    required this.rows,
  });

  final BgQueueTimeline timeline;

  final int currentIndex;
  final int currentLocalMs;

  /// The foreground moment this frame was projected at (null while unknown).
  ///
  /// A projected seek commit re-pins the pair offset from it: the dropped
  /// landing and this anchor are what make the new offset exact, so the bar
  /// does not spring back to the pre-drag position.
  final int? fgMs;

  /// The engine's own position on the timeline, or null when its file's
  /// duration is unknown.
  final int? currentVirtualMs;

  /// The saved mapping in effect at the foreground moment, if any. A mapping
  /// with no [target] is a silence span.
  final MappingSegment? mapping;

  /// Where the foreground moment maps to, or null when the foreground clock is
  /// unknown / the mapping is silent.
  ///
  /// [BgNaturalTarget] honours the 副音 list's own cycle (ADR 0029): under
  /// `Repeat.one` it always names the looping file, under `none` it clamps.
  final BgProjectionTarget? target;

  /// Cross-file continuation under the same offset (null for a mapped span).
  final ({int index, int localMs})? continuation;

  /// The non-looping list ran past its end: nothing more is playable.
  final bool exhausted;

  /// The tiled rows the slider draws.
  final List<BgProjectionRow> rows;

  /// Derives the projection for one foreground moment.
  ///
  /// [timeline] is the queue's resolved duration axis (with its unknown
  /// entries marked): the runtime already keeps one, and a projection built
  /// from a different one could disagree with the mirror.
  /// [fgMs] is the foreground position on ITS file (null while unknown);
  /// [offsetMs] is the pair's alignment (fg - bg). [currentScope] bounds a
  /// backward wrap to the current foreground window (仅当前).
  static BgProjection project({
    required BgQueueTimeline timeline,
    required int currentIndex,
    required int currentLocalMs,
    required int offsetMs,
    required Repeat repeat,
    int? fgMs,
    bool currentScope = false,
    List<MappingSegment> mappings = const [],
  }) {
    final currentVirtualMs =
        timeline.tryVirtualPositionOf(currentIndex, currentLocalMs);

    final mapping =
        fgMs == null ? null : ActiveMappingResolver.effectiveAt(mappings, fgMs);

    BgProjectionTarget? target;
    ({int index, int localMs})? continuation;
    var exhausted = false;

    if (fgMs != null) {
      if (mapping != null) {
        final bgStart = mapping.bgStartMs;
        if (mapping.isPlayMedia && bgStart != null) {
          target = BgMappedTarget(
            storageId: mapping.bgStorageId ?? '',
            path: mapping.bgPath ?? '',
            localMs: fgMs + MappingBinding.offsetMsOf(mapping),
          );
        }
      } else {
        final lock = resolveCycleTarget(
          fgMs: fgMs,
          offsetMs: offsetMs,
          timeline: timeline,
          currentIndex: currentIndex,
          repeat: repeat,
          wrapBackward: !currentScope,
        );
        target = BgNaturalTarget(
          fileIndex: lock.fileIndex,
          localMs: lock.localMs,
          virtualMs: lock.virtualMs,
          wrapped: lock.wrapped,
        );
        // A landing is only drawn when the axis under it is trusted: a wrap
        // needs every duration (the modulo over an understated total names the
        // wrong entry), a plain landing needs the prefix through its file. An
        // unknown duration must STAND DOWN, never fabricate a position (the
        // 「开启副音把播放进度归 0」 class).
        final bool trusted = lock.wrapped
            ? timeline.fullyKnown
            : timeline.mappingUsableThrough(lock.fileIndex);
        if (!trusted) target = null;
        exhausted = repeat == Repeat.none &&
            timeline.totalMs > 0 &&
            bgVirtualTargetMs(fgMs: fgMs, offsetMs: offsetMs) >=
                timeline.totalMs;
        // Repeat.one loops the open file: the engine owns the replay, so the
        // projection never promises a continuation onto another file.
        continuation = repeat == Repeat.one
            ? null
            : resolveBgContinuation(
                fgMs: fgMs,
                offsetMs: offsetMs,
                timeline: timeline,
                wrap: repeat == Repeat.all,
              );
      }
    }

    final naturalTarget = target is BgNaturalTarget ? target : null;
    final rows = <BgProjectionRow>[];
    if (repeat == Repeat.one) {
      // Repeat.one tiles ONE file: the slider is that file, looped.
      if (currentIndex >= 0 && currentIndex < timeline.length) {
        rows.add(BgProjectionRow(
          index: currentIndex,
          startMs: 0,
          durationMs: timeline.durationsMs[currentIndex],
        ));
      }
    } else {
      for (var i = 0; i < timeline.length; i++) {
        rows.add(BgProjectionRow(
          index: i,
          startMs: timeline.offsetOf(i),
          durationMs: timeline.durationsMs[i],
          greyed: exhausted && naturalTarget?.fileIndex == i,
        ));
      }
    }

    return BgProjection(
      timeline: timeline,
      currentIndex: currentIndex,
      currentLocalMs: currentLocalMs,
      currentVirtualMs: currentVirtualMs,
      fgMs: fgMs,
      mapping: mapping,
      target: target,
      continuation: continuation,
      exhausted: exhausted,
      rows: List<BgProjectionRow>.unmodifiable(rows),
    );
  }
}
