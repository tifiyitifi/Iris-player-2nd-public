import 'package:flutter_test/flutter_test.dart';
import 'package:iris/hooks/use_region_gesture.dart';
import 'package:iris/models/store/gesture_region.dart';

/// A dual-axis speed session must not die when a custom layout disables the
/// horizontal long-press pan: the vertical entry may still carry the action.
/// It must also never borrow the OTHER speed session's writer: a transient
/// hold and the regular selector persist different state.
void main() {
  test('prefers the horizontal pan when it is enabled', () {
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.updateTransientSpeed,
        vertical: GestureActionType.none,
        session: SpeedPanSession.transient,
      ),
      GestureIntent.longPressPanHorizontal,
    );
  });

  test('falls back to the vertical pan when horizontal is none', () {
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.none,
        vertical: GestureActionType.updatePlaybackRateFromSelector,
        session: SpeedPanSession.regular,
      ),
      GestureIntent.longPressPanVertical,
    );
  });

  test('a non-speed horizontal action never steals the speed axis', () {
    // The gesture editor lets a custom layout put seek/volume on the horizontal
    // long-press pan while the vertical one still holds the speed action. Only
    // the axis assigned a speed action may drive the session.
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.seekForward,
        vertical: GestureActionType.updateTransientSpeed,
        session: SpeedPanSession.transient,
      ),
      GestureIntent.longPressPanVertical,
    );
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.adjustVolume,
        vertical: GestureActionType.updatePlaybackRateFromSelector,
        session: SpeedPanSession.regular,
      ),
      GestureIntent.longPressPanVertical,
    );
  });

  test('a non-speed vertical action never claims the session', () {
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.seekForward,
        vertical: GestureActionType.adjustVolume,
        session: SpeedPanSession.transient,
      ),
      isNull,
    );
  });

  test('a transient session ignores the regular selector action', () {
    // The two writers persist different state. Feeding a transient hold through
    // updatePlaybackRateFromSelector rewrote rateBeforeReset; feeding the
    // regular window through the transient writer lost the user's choice.
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.updatePlaybackRateFromSelector,
        vertical: GestureActionType.updateTransientSpeed,
        session: SpeedPanSession.transient,
      ),
      GestureIntent.longPressPanVertical,
    );
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.updatePlaybackRateFromSelector,
        vertical: GestureActionType.none,
        session: SpeedPanSession.transient,
      ),
      isNull,
    );
  });

  test('a regular session ignores the transient action', () {
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.updateTransientSpeed,
        vertical: GestureActionType.updatePlaybackRateFromSelector,
        session: SpeedPanSession.regular,
      ),
      GestureIntent.longPressPanVertical,
    );
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.updateTransientSpeed,
        vertical: GestureActionType.none,
        session: SpeedPanSession.regular,
      ),
      isNull,
    );
  });

  test('both disabled keeps the gesture disabled', () {
    expect(
      dualAxisSpeedPanIntent(
        horizontal: GestureActionType.none,
        vertical: GestureActionType.none,
        session: SpeedPanSession.transient,
      ),
      isNull,
    );
  });
}
