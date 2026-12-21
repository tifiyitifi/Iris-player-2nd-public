import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/services/projection_offset_memory.dart';

/// P2: the projected bar keeps following the foreground across a 作用范围
/// miss, so the display offset must survive the pair's teardown - but never a
/// queue rebuild or an explicit restart.
void main() {
  test('leaving the effective range keeps the projection offset', () {
    final memory = ProjectionOffsetMemory();
    final queue = <String>['a', 'b'];

    memory.update(
      queueIdentity: queue,
      runSeq: 3,
      offsetReady: true,
      offsetMs: 5000,
    );
    expect(memory.offsetMs, 5000);

    // Out of scope: the pin and the derived lock offset are gone.
    memory.update(
      queueIdentity: queue,
      runSeq: 3,
      offsetReady: false,
      offsetMs: 0,
    );
    expect(memory.offsetMs, 5000,
        reason: 'the display keeps the last real offset');

    // Back in range: a new event updates it.
    memory.update(
      queueIdentity: queue,
      runSeq: 3,
      offsetReady: true,
      offsetMs: 7000,
    );
    expect(memory.offsetMs, 7000);
  });

  test('an explicit restart clears the projection offset', () {
    final memory = ProjectionOffsetMemory();
    final queue = <String>['a'];

    memory.update(
      queueIdentity: queue,
      runSeq: 3,
      offsetReady: true,
      offsetMs: 5000,
    );
    memory.update(
      queueIdentity: queue,
      runSeq: 4,
      offsetReady: false,
      offsetMs: 0,
    );
    expect(memory.offsetMs, isNull, reason: 'a restart is a new pair');
  });

  test('a queue rebuild clears the projection offset', () {
    final memory = ProjectionOffsetMemory();

    memory.update(
      queueIdentity: <String>['a'],
      runSeq: 3,
      offsetReady: true,
      offsetMs: 5000,
    );
    // A rebuilt queue is a NEW list instance even with the same entries.
    memory.update(
      queueIdentity: <String>['a'],
      runSeq: 3,
      offsetReady: false,
      offsetMs: 0,
    );
    expect(memory.offsetMs, isNull);
  });
}
