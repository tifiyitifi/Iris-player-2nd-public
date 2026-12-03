import 'package:iris/models/store/app_state.dart';

/// The orientation request the app hands to the platform.
///
/// The first three are Flutter's legacy requests; the `sensor*` values are the
/// Android `SCREEN_ORIENTATION_*` modes that ignore the system rotation lock.
enum AppOrientationRequest {
  device,
  landscape,
  portrait,
  sensorFull,
  sensorLandscape,
  sensorPortrait;

  /// Whether this request needs the Android sensor channel.
  bool get isSensor =>
      this == AppOrientationRequest.sensorFull ||
      this == AppOrientationRequest.sensorLandscape ||
      this == AppOrientationRequest.sensorPortrait;

  /// `MainActivity` wire name; null for a legacy request.
  String? get sensorWireName => switch (this) {
        AppOrientationRequest.sensorFull => 'fullSensor',
        AppOrientationRequest.sensorLandscape => 'sensorLandscape',
        AppOrientationRequest.sensorPortrait => 'sensorPortrait',
        _ => null,
      };
}

/// Resolves the user's axis plus the gravity switch into one request.
///
/// Gravity never changes the AXIS, only its source: OFF keeps the axis on the
/// system preference (which honours the rotation lock), ON moves it to the
/// sensor so the second direction becomes reachable.
AppOrientationRequest resolveAppOrientation({
  required ScreenOrientation runtime,
  required bool followGravity,
}) {
  if (!followGravity) {
    return switch (runtime) {
      ScreenOrientation.device => AppOrientationRequest.device,
      ScreenOrientation.landscape => AppOrientationRequest.landscape,
      ScreenOrientation.portrait => AppOrientationRequest.portrait,
    };
  }
  return switch (runtime) {
    ScreenOrientation.device => AppOrientationRequest.sensorFull,
    ScreenOrientation.landscape => AppOrientationRequest.sensorLandscape,
    ScreenOrientation.portrait => AppOrientationRequest.sensorPortrait,
  };
}

/// The request the gesture-region editor uses while it needs landscape and the
/// one it restores afterwards.
///
/// The editor must not write `SystemChrome` directly: that would overwrite the
/// sensor request the gravity switch installed and leave the app in `USER_*`
/// (rotation-lock-honouring) mode until the next setting change. [sensorAvailable]
/// is Android-only because no other platform has the `iris/orientation` channel,
/// so the legacy request stays in place there.
AppOrientationRequest gestureEditorOrientationRequest({
  required bool forceLandscape,
  required ScreenOrientation runtime,
  required bool followGravity,
  required bool sensorAvailable,
}) {
  return resolveAppOrientation(
    runtime: forceLandscape ? ScreenOrientation.landscape : runtime,
    followGravity: followGravity && sensorAvailable,
  );
}
