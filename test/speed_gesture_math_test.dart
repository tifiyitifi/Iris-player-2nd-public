import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/speed/model/enum/speed_gesture_mode.dart';
import 'package:iris/features/speed/model/speed_gesture_math.dart';

void main() {
  group('SpeedGestureSession', () {
    test('the tenths bar is active by default and horizontal steps are 0.1', () {
      final session = SpeedGestureSession(
        mode: SpeedGestureMode.dualAxis,
        initialIndex: 9, // 1.0
      );
      final first = session.update(const Offset(64, 0));
      expect(first.row, SpeedGestureRow.tenths);
      expect(first.index, 10, reason: '1.0 + one tenth = 1.1');
      final back = session.update(const Offset(0, 0));
      expect(back.index, 9);
    });

    test('a tenths step carries into the whole bar', () {
      final session = SpeedGestureSession(
        mode: SpeedGestureMode.dualAxis,
        initialIndex: 18, // 1.9
      );
      expect(session.update(const Offset(64, 0)).index, 19,
          reason: '1.9 + 0.1 = 2.0');
    });

    test('swiping up selects the whole bar and horizontal steps are 1.0', () {
      final session = SpeedGestureSession(
        mode: SpeedGestureMode.dualAxis,
        initialIndex: 9, // 1.0
      );
      final switched = session.update(const Offset(0, -48));
      expect(switched.row, SpeedGestureRow.whole);
      expect(switched.index, 9, reason: 'switching rows never changes the rate');
      final stepped = session.update(const Offset(64, -48));
      expect(stepped.index, 19, reason: '1.0 + one whole = 2.0');
      expect(stepped.row, SpeedGestureRow.whole);
    });

    test('swiping down returns to the tenths bar without changing the rate', () {
      final session = SpeedGestureSession(
        mode: SpeedGestureMode.dualAxis,
        initialIndex: 9,
      );
      session.update(const Offset(0, -48));
      session.update(const Offset(64, -48));
      final back = session.update(const Offset(0, 0));
      expect(back.row, SpeedGestureRow.tenths);
      expect(back.index, 19, reason: 'the composed rate survives the switch');
      expect(back.rowOffset, 0, reason: 'the new row is re-anchored');
    });

    test('a whole bar step preserves the tenths digit', () {
      final session = SpeedGestureSession(
        mode: SpeedGestureMode.dualAxis,
        initialIndex: 18, // 1.9
      );
      session.update(const Offset(0, -48));
      expect(session.update(const Offset(64, -48)).index, 28,
          reason: '1.9 + one whole = 2.9');
    });

    test('rates are clamped to 0.1..10.0', () {
      final low = SpeedGestureSession(
          mode: SpeedGestureMode.dualAxis, initialIndex: 0);
      expect(low.update(const Offset(-640, 0)).index, 0);
      final high = SpeedGestureSession(
          mode: SpeedGestureMode.dualAxis, initialIndex: 99);
      expect(high.update(const Offset(640, 0)).index, 99);
      high.update(const Offset(640, -48));
      expect(high.update(const Offset(6400, -48)).index, 99);
    });

    test('single axis ignores vertical travel and stays on tenths', () {
      final session = SpeedGestureSession(
        mode: SpeedGestureMode.singleAxis,
        initialIndex: 9,
      );
      expect(session.update(const Offset(0, -240)).index, 9);
      final stepped = session.update(const Offset(64, -240));
      expect(stepped.index, 10);
      expect(stepped.row, SpeedGestureRow.tenths);
    });

    test('a dead zone suppresses tiny horizontal jitter', () {
      final session = SpeedGestureSession(
        mode: SpeedGestureMode.dualAxis,
        initialIndex: 9,
      );
      expect(session.update(const Offset(7, 0)).index, 9);
    });

    test('speedCoarseFine splits wheels', () {
      expect(speedCoarseFine(0), (coarse: 0, fine: 1));
      expect(speedCoarseFine(9), (coarse: 1, fine: 0));
      expect(speedCoarseFine(19), (coarse: 2, fine: 0));
      expect(speedCoarseFine(99), (coarse: 10, fine: 0));
    });
  });

  group('shouldOpenTransientSpeedWindow', () {
    test('the transient window opens after a deliberate vertical switch', () {
      expect(
        shouldOpenTransientSpeedWindow(
          total: const Offset(0, -48),
          mode: SpeedGestureMode.dualAxis,
        ),
        isTrue,
      );
      expect(
        shouldOpenTransientSpeedWindow(
          total: const Offset(0, -20),
          mode: SpeedGestureMode.dualAxis,
        ),
        isFalse,
      );
      expect(
        shouldOpenTransientSpeedWindow(
          total: const Offset(23, 0),
          mode: SpeedGestureMode.dualAxis,
        ),
        isFalse,
      );
      expect(
        shouldOpenTransientSpeedWindow(
          total: const Offset(24, 0),
          mode: SpeedGestureMode.dualAxis,
        ),
        isTrue,
      );
    });

    test('single-axis vertical travel never opens the two-bar window', () {
      // It changes nothing in that mode, so a window the user cannot drive
      // would just pop up and sit there.
      expect(
        shouldOpenTransientSpeedWindow(
          total: const Offset(0, -80),
          mode: SpeedGestureMode.singleAxis,
        ),
        isFalse,
      );
      expect(
        shouldOpenTransientSpeedWindow(
          total: const Offset(24, 0),
          mode: SpeedGestureMode.singleAxis,
        ),
        isTrue,
      );
    });
  });
}
