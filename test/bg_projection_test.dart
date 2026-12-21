import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/domain/background_mapping.dart';
import 'package:iris/features/background_playback/model/enum/mapping_action.dart';
import 'package:iris/features/background_playback/services/background_lock_mapping.dart';
import 'package:iris/features/background_playback/services/bg_projection.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;

/// D: the 副音-target slider draws a PURE projection of the pair's clocks -
/// never `engine.position` - so it can follow the foreground while the engine
/// is parked outside the effective range.
void main() {
  const fileA = 40000;
  const fileB = 40000;

  test('outside the range the projection follows the foreground', () {
    // The engine still sits at the head of file 0 (parked); the foreground is
    // already 50 s in with a 10 s offset.
    final p = BgProjection.project(
      timeline: BgQueueTimeline(const [fileA, fileB]),
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 10000,
      repeat: Repeat.all,
      fgMs: 50000,
    );

    final target = p.target as BgNaturalTarget;
    expect(target.fileIndex, 1,
        reason: 'the bar follows the foreground, not the parked engine');
    expect(target.localMs, 0);
    expect(p.currentVirtualMs, 0, reason: 'the engine did not move');
  });

  test('a mapped segment outranks the natural timeline inside its span', () {
    final mapping = MappingSegment(
      action: MappingAction.playMedia,
      fgStartMs: 0,
      fgEndMs: 5000,
      bgStorageId: 'st1',
      bgPath: 'B/x.mp4',
      bgStartMs: 30000,
      bgEndMs: 35000,
    );

    final p = BgProjection.project(
      timeline: BgQueueTimeline(const [fileA, fileB]),
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.all,
      fgMs: 2000,
      mappings: [mapping],
    );

    final target = p.target;
    expect(target, isA<BgMappedTarget>());
    expect((target as BgMappedTarget).path, 'B/x.mp4');
    expect(target.localMs, 32000,
        reason: 'fg 2 s + the segment offset (30 s - 0 s)');
    expect(p.continuation, isNull,
        reason: 'the mapping, not the natural timeline, decides this span');

    // Outside the span the natural timeline is back.
    final outside = BgProjection.project(
      timeline: BgQueueTimeline(const [fileA, fileB]),
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.all,
      fgMs: 6000,
      mappings: [mapping],
    );
    expect(outside.target, isA<BgNaturalTarget>());
  });

  test('repeat one tiles the single file', () {
    final p = BgProjection.project(
      timeline: BgQueueTimeline(const [fileA, fileB, fileA]),
      currentIndex: 1,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.one,
      fgMs: 1000,
    );

    expect(p.rows, hasLength(1));
    expect(p.rows.single.index, 1);
    expect(p.rows.single.startMs, 0,
        reason: 'the looped file is the whole tiled timeline');
  });

  test('a non-looping list greys the rows past the end', () {
    final p = BgProjection.project(
      timeline: BgQueueTimeline(const [fileA, fileB]),
      currentIndex: 1,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.none,
      fgMs: 100000,
    );

    expect(p.exhausted, isTrue);
    expect(p.rows.last.greyed, isTrue,
        reason: 'nothing is playable past the end of a non-looping list');

    // Control: the same moment wraps under Repeat.all.
    final looping = BgProjection.project(
      timeline: BgQueueTimeline(const [fileA, fileB]),
      currentIndex: 1,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.all,
      fgMs: 100000,
    );
    expect(looping.exhausted, isFalse);
    expect(looping.rows.any((r) => r.greyed), isFalse);
    expect((looping.target as BgNaturalTarget).wrapped, isTrue);
  });

  test('repeat one never continues to the next file', () {
    final p = BgProjection.project(
      timeline: BgQueueTimeline(const [fileA, fileB]),
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.one,
      fgMs: 50000,
    );

    final target = p.target as BgNaturalTarget;
    expect(target.fileIndex, 0, reason: 'one loops the open file');
    expect(target.localMs, 10000);
    expect(p.continuation, isNull,
        reason: 'the engine owns the loop replay, not the continuation');
    expect(p.exhausted, isFalse);
  });
}

