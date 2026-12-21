import 'package:flutter/foundation.dart';
import 'package:iris/features/background_playback/model/domain/background_mapping.dart';
import 'package:iris/features/background_playback/services/background_lock_mapping.dart';
import 'package:iris/features/background_playback/services/bg_projection.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;

/// Publishes the 副音-target projection for the shared slider.
///
/// The slider reads its `MediaPlayer` synchronously during build, while the
/// queue's durations are an async resolve. This notifier is fed ahead of the
/// frame and exposes the pure [BgProjection] as a [ValueListenable].
///
/// Two entry points on purpose: durations change rarely (a queue rebuild or a
/// probe write-back), the foreground position changes every tick. The position
/// path only projects when a timeline for THIS queue is known.
class BgProjectionNotifier {
  BgQueueTimeline? _timeline;
  Object? _queueIdentity;

  /// The latest projection, or null while this queue's timeline is not
  /// resolved yet (the slider then shows the engine view).
  final ValueNotifier<BgProjection?> projection =
      ValueNotifier<BgProjection?>(null);

  /// Feeds the durations resolved for [queueIdentity].
  ///
  /// The identity check is the point: `useFuture` PRESERVES the previous data
  /// when its future changes, so right after a queue rebuild the OLD queue's
  /// durations are still available. Projecting the new queue with them would
  /// name the wrong file.
  void updateDurations({
    required Object queueIdentity,
    required BgQueueTimeline timeline,
  }) {
    _queueIdentity = queueIdentity;
    _timeline = timeline;
  }

  /// Recomputes from the stored timeline at one foreground moment.
  void updatePosition({
    required Object queueIdentity,
    required int currentIndex,
    required int currentLocalMs,
    required int offsetMs,
    required Repeat repeat,
    int? fgMs,
    bool currentScope = false,
    List<MappingSegment> mappings = const [],
  }) {
    final timeline = _timeline;
    if (timeline == null || !identical(queueIdentity, _queueIdentity)) {
      projection.value = null;
      return;
    }
    projection.value = BgProjection.project(
      timeline: timeline,
      currentIndex: currentIndex,
      currentLocalMs: currentLocalMs,
      offsetMs: offsetMs,
      repeat: repeat,
      fgMs: fgMs,
      currentScope: currentScope,
      mappings: mappings,
    );
  }

  void dispose() => projection.dispose();
}
