import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/speed/model/speed_dial_toggle.dart';

void main() {
  group('resolveDialSpeedToggle', () {
    test('a non-1.0 regular rate toggles back to 1.0', () {
      final r = resolveDialSpeedToggle(
        rate: 1.5,
        rateBeforeReset: 1.5,
        transientRate: 2.0,
      );
      expect(r.target, 1.0);
      expect(r.usesTransientFallback, isFalse);
    });

    test('at 1.0 the last custom regular rate is restored', () {
      final r = resolveDialSpeedToggle(
        rate: 1.0,
        rateBeforeReset: 1.5,
        transientRate: 2.0,
      );
      expect(r.target, 1.5);
      expect(r.usesTransientFallback, isFalse);
    });

    test('with no custom regular rate the transient speed is the fallback', () {
      final r = resolveDialSpeedToggle(
        rate: 1.0,
        rateBeforeReset: 1.0,
        transientRate: 2.0,
      );
      expect(r.target, 2.0);
      expect(r.usesTransientFallback, isTrue);
    });

    test('no target means there is nothing to toggle', () {
      final r = resolveDialSpeedToggle(
        rate: 1.0,
        rateBeforeReset: 1.0,
        transientRate: 1.0,
      );
      expect(r.target, 1.0);
      expect(r.usesTransientFallback, isTrue);
    });
  });
}
