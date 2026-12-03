# Gravity orientation - design

## Why an Android channel is required

Flutter's `SystemChrome.setPreferredOrientations` maps a list to Android
`ActivityInfo` constants:

| Flutter list | Android constant |
| --- | --- |
| `[]` | `SCREEN_ORIENTATION_UNSPECIFIED` |
| `landscapeLeft` | `SCREEN_ORIENTATION_LANDSCAPE` |
| `landscapeLeft, landscapeRight` | `SCREEN_ORIENTATION_USER_LANDSCAPE` |
| `portraitUp, portraitDown` | `SCREEN_ORIENTATION_USER_PORTRAIT` |
| all four | `SCREEN_ORIENTATION_FULL_USER` |

The `USER_*` constants honour the user's rotation lock. With the lock on, the
app is stuck in the one landscape (or portrait) direction, which is the reported
"only one landscape direction" symptom.

Android also exposes `SENSOR_*`, which ignore the lock:

| Request (`AppOrientationRequest`) | Android constant |
| --- | --- |
| `sensorFull` | `SCREEN_ORIENTATION_FULL_SENSOR` |
| `sensorLandscape` | `SCREEN_ORIENTATION_SENSOR_LANDSCAPE` |
| `sensorPortrait` | `SCREEN_ORIENTATION_SENSOR_PORTRAIT` |

Flutter has no API for them, so a small `iris/orientation` method channel sets
`Activity.requestedOrientation` directly. This is the same mechanism VLC
Android uses (`VideoPlayerOrientationDelegate.OrientationMode`); its
`FULL_SENSOR` and `SENSOR_LANDSCAPE` entries are the reference, not the code.

## One funnel

`use_orientation.dart` is the only caller. It reads two narrow fields:

```
runtimeOrientation      (ScreenOrientation)
followGravityOrientation (bool)
```

and resolves one `AppOrientationRequest` through
`resolveAppOrientation(runtime:, followGravity:)`. `AppOrientationApplier.apply`
is the only writer:

- a sensor request goes to the channel;
- a legacy request goes to `SystemChrome.setPreferredOrientations`.

Nothing else may call either API, so the two paths can never overwrite each
other out of order.

## Mapping

```
switch OFF                    switch ON
device   -> deferred          device   -> sensorFull
landscape-> landscape axis    landscape-> sensorLandscape
portrait -> portrait axis     portrait -> sensorPortrait
```

The axis setting keeps its meaning; gravity only changes whether the axis
follows the sensor or the system preference.

## Platform gate

`use_orientation.dart` runs the funnel only on Android/iOS (the existing mobile
guard). The channel itself answers `notImplemented` elsewhere; desktop builds
never reach it. `AppState.followGravityOrientation` still round-trips through
settings transfer, but `PlatformKeyPolicy` strips it from desktop imports.

## Activity lifecycle

The manifest already declares `configChanges="orientation|screenSize"`, so
changing `requestedOrientation` does not recreate the activity; Flutter receives
new metrics and `MediaQuery.orientationOf` flips. A failed assignment is caught
in `MainActivity` and answered as an error; Dart ignores it (best effort), so
the app keeps the current orientation.

## Invariants

- Exactly one orientation writer per change (the gesture-region editor's
  temporary landscape force included).
- OFF is byte-for-byte the legacy path.
- No sensor polling in Dart; the OS owns hysteresis.
- No backend, video surface or saved-frame change.
- The setting lives in `AppState` and the meta settings stack; no Drift change.
- The picture-adjustment session state is untouched by the gravity row.

## Data model

```
AppState {
  ScreenOrientation preferredOrientation   // existing
  ScreenOrientation runtimeOrientation     // existing
  bool reuseLastOrientation                // existing
  bool followGravityOrientation = true     // new
}
```
