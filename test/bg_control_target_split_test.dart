import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/background_playback_state.dart';
import 'package:iris/features/background_playback/model/enum/control_target.dart';

/// P3: the control target is split in three predicates. This is the truth
/// table they must keep - the terminal states and a closed gate hand the pair
/// back, a 作用范围 miss and a queue end keep the UI target (the controls stay
/// usable) while the engine is no longer audible.
void main() {
  BackgroundPlaybackState state({
    bool enabled = true,
    bool gateOpen = true,
    ControlTarget controlTarget = ControlTarget.background,
    ControlTarget displayTarget = ControlTarget.foreground,
    bool outOfScope = false,
    bool exhausted = false,
    bool queueEnded = false,
  }) =>
      BackgroundPlaybackState(
        enabled: enabled,
        gateOpen: gateOpen,
        controlTarget: controlTarget,
        displayTarget: displayTarget,
        bgOutOfScope: outOfScope,
        bgExhausted: exhausted,
        bgQueueEnded: queueEnded,
      );

  test('an armed, in-gate, in-scope background target owns every predicate',
      () {
    final s = state();
    expect(s.bgPairInEffect, isTrue);
    expect(s.bgUiTarget, isTrue);
    expect(s.bgTransportTarget, isTrue);
  });

  test('a scope miss drops audibility but keeps the UI target', () {
    final s = state(outOfScope: true);
    expect(s.bgPairInEffect, isFalse);
    expect(s.bgUiTarget, isTrue,
        reason: 'the controls stay usable outside 作用范围');
    expect(s.bgTransportTarget, isFalse,
        reason: 'a parked engine must never take play/pause');
  });

  test('a queue end drops audibility but keeps the UI target', () {
    final s = state(queueEnded: true);
    expect(s.bgPairInEffect, isFalse);
    expect(s.bgUiTarget, isTrue);
    expect(s.bgTransportTarget, isFalse);
  });

  test('the stopRestoreFg terminal state hands the pair back', () {
    final s = state(exhausted: true);
    expect(s.bgPairInEffect, isFalse);
    expect(s.bgUiTarget, isFalse,
        reason: 'the run is parked for good until a row tap re-activates it');
    expect(s.bgTransportTarget, isFalse);
  });

  test('a closed gate always reads foreground', () {
    final s = state(gateOpen: false);
    expect(s.bgPairInEffect, isFalse);
    expect(s.bgUiTarget, isFalse);
    expect(s.bgTransportTarget, isFalse);
  });

  test('a disabled subsystem owns nothing', () {
    final s = state(enabled: false);
    expect(s.bgPairInEffect, isFalse);
    expect(s.bgUiTarget, isFalse);
    expect(s.bgTransportTarget, isFalse);
  });

  test('a foreground control target is not the UI target', () {
    final s = state(controlTarget: ControlTarget.foreground);
    expect(s.bgPairInEffect, isTrue);
    expect(s.bgUiTarget, isFalse);
    expect(s.bgTransportTarget, isFalse);
  });

  test('display targeting is independent of the control target', () {
    final s = state(
      controlTarget: ControlTarget.foreground,
      displayTarget: ControlTarget.background,
    );
    expect(s.bgOwnsDisplay, isTrue);
    expect(s.bgUiTarget, isFalse);
  });
}
