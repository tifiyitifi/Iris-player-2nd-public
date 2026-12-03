# 0001 - Gravity orientation is screen-level, via Android sensor modes

- Status: accepted
- Date: 2026-11-27

## Context

The reported problem: with the system rotation lock on, turning the phone to the
other landscape direction does not rotate the app, so the picture stays
sideways. The app already offered `device` / `landscape` / `portrait`, but
Flutter maps the two-element lists to `SCREEN_ORIENTATION_USER_LANDSCAPE` and
`USER_PORTRAIT`, which honour the user's lock.

Two designs were considered:

1. **Screen-level sensor modes** (`SENSOR_*`), the whole window and its controls
   rotate with gravity.
2. **Picture-level rotation** (accelerometer plus `RotatedBox` on the video
   surface), where only the video pixels rotate and the controls stay put.

## Decision

Use design 1. A persisted boolean, `followGravityOrientation`, upgrades the
existing mode to `FULL_SENSOR` / `SENSOR_LANDSCAPE` / `SENSOR_PORTRAIT` through a
small `iris/orientation` channel. OFF keeps the legacy `SystemChrome` path.

The mapping lives in a pure function (`resolveAppOrientation`) and the only
writer is `AppOrientationApplier`, so the channel and `SystemChrome` can never
race.

This mirrors VLC Android's `VideoPlayerOrientationDelegate.OrientationMode`,
which lists `SENSOR` and `SENSOR_LANDSCAPE` alongside the fixed directions and
sets `Activity.requestedOrientation`.

## Consequences

- The whole UI (controls, overlays, dialogs) rotates with the picture, which is
  what a viewer expects; a picture-only rotation would leave the controls
  sideways.
- The switch must be discoverable and reversible, hence the Settings row and
  the picture-adjustment row (both write the same field).
- The system rotation lock is deliberately bypassed while ON. The default is ON,
  so this is a behaviour change for existing installs; the switch is the escape
  hatch.
- Android 16 ignores orientation restrictions on large screens; that is an
  accepted gap, documented in `tasks.md`.

## Rejected

- **Accelerometer + `RotatedBox`**: adds a sensor dependency, needs debounce and
  hysteresis in Dart, rotates only the picture while the controls stay sideways,
  and does not make the second landscape direction reachable for the UI.
- **A single-direction `landscapeLeft`/`landscapeRight`**: fixes one hand by
  breaking the other.
- **Making `device` always sensor-following without a switch**: a user who
  locked the system rotation would have no way back.
