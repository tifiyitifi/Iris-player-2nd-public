import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/speed/model/enum/speed_gesture_mode.dart';
import 'package:iris/features/speed/model/speed_gesture_math.dart';
import 'package:iris/globals.dart' show speedStops;

/// `speedStops` is a 0.1 grid, but a preset chip such as 0.25x is a real
/// playback rate. A speed session must keep that anchor until the finger
/// actually steps; the first dead-zone frame used to snap it to 0.2/0.3 and
/// rewrote the rate under the user's finger.
void main() {
  test('an off-grid anchor survives a dead-zone frame', () {
    final session = SpeedGestureSession(
      mode: SpeedGestureMode.dualAxis,
      initialIndex: 1, // 0.2, the closest stop to 0.25
      initialRate: 0.25,
    );

    final still = session.update(Offset.zero);
    expect(still.index, 1);
    expect(session.hasMoved, isFalse);
    expect(session.rateAt(speedStops, still.index), 0.25);
  });

  test('the first real step lands on the grid', () {
    final session = SpeedGestureSession(
      mode: SpeedGestureMode.dualAxis,
      initialIndex: 1,
      initialRate: 0.25,
    );

    final stepped = session.update(const Offset(64, 0));
    expect(stepped.index, 2);
    expect(session.hasMoved, isTrue);
    expect(session.rateAt(speedStops, stepped.index), 0.3);
  });

  test('a row switch alone keeps the off-grid anchor', () {
    final session = SpeedGestureSession(
      mode: SpeedGestureMode.dualAxis,
      initialIndex: 1,
      initialRate: 0.25,
    );

    final switched = session.update(const Offset(0, -48));
    expect(switched.index, 1);
    expect(session.hasMoved, isFalse);
    expect(session.rateAt(speedStops, switched.index), 0.25);
  });

  test('a session without a supplied rate keeps the legacy grid behaviour', () {
    final session = SpeedGestureSession(
      mode: SpeedGestureMode.dualAxis,
      initialIndex: 1,
    );
    final still = session.update(Offset.zero);
    expect(session.hasMoved, isTrue);
    expect(session.rateAt(speedStops, still.index), 0.2);
  });
}
