import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/services/background_lock_mapping.dart';
import 'package:iris/features/background_playback/services/bg_projection.dart';
import 'package:iris/features/background_playback/services/bg_projection_notifier.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;

/// P4: the slider reads synchronously, the queue durations resolve async. The
/// notifier publishes the projection ahead of the frame and must never
/// project a queue with another queue's durations.
void main() {
  late BgProjectionNotifier notifier;

  setUp(() => notifier = BgProjectionNotifier());
  tearDown(() => notifier.dispose());

  test('a queue change re-projects with the resolved durations', () {
    final queueA = <String>['a', 'b'];
    notifier.updateDurations(
      queueIdentity: queueA,
      timeline: BgQueueTimeline(const [40000, 40000]),
    );
    notifier.updatePosition(
      queueIdentity: queueA,
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.all,
      fgMs: 50000,
    );
    expect((notifier.projection.value!.target as BgNaturalTarget).fileIndex, 1);

    // A rebuilt queue with different durations lands elsewhere.
    final queueB = <String>['a', 'b', 'c'];
    notifier.updateDurations(
      queueIdentity: queueB,
      timeline: BgQueueTimeline(const [10000, 10000, 10000]),
    );
    notifier.updatePosition(
      queueIdentity: queueB,
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.all,
      fgMs: 50000,
    );
    final target = notifier.projection.value!.target as BgNaturalTarget;
    expect(target.fileIndex, 2);
    expect(target.localMs, 0);
  });

  test('stale durations for a previous queue are never published', () {
    final queueA = <String>['a', 'b'];
    notifier.updateDurations(
      queueIdentity: queueA,
      timeline: BgQueueTimeline(const [40000, 40000]),
    );
    // `useFuture` still holds queue A's data right after the rebuild.
    final queueB = <String>['x', 'y', 'z'];
    notifier.updatePosition(
      queueIdentity: queueB,
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.all,
      fgMs: 50000,
    );
    expect(notifier.projection.value, isNull,
        reason: 'projecting B with A durations would name the wrong file');
  });

  test('an unknown duration does not fabricate a position', () {
    final queue = <String>['a', 'b'];
    notifier.updateDurations(
      queueIdentity: queue,
      timeline: BgQueueTimeline(
        const [40000, 40000],
        unknownIndices: const {1},
      ),
    );
    notifier.updatePosition(
      queueIdentity: queue,
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.all,
      fgMs: 50000,
    );
    expect(notifier.projection.value!.target, isNull);
  });
}
