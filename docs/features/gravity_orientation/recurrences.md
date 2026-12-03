# Gravity orientation - recurrences

Symptoms and couplings that keep coming back. Keep each entry short and link the
rule it touches.

## "Only one landscape direction"

The app requested `landscapeLeft + landscapeRight`, Flutter turned that into
`SCREEN_ORIENTATION_USER_LANDSCAPE`, and the user had the system rotation lock
on. `USER_*` honours the lock, so one direction is all that is reachable. This
is the symptom the feature exists for (GO-5).

Do not "fix" it by adding a single-direction `landscapeLeft`: that only moves the
problem to the other hand.

## "The app ignores my rotation lock"

`SENSOR_*` deliberately bypasses the user lock. The switch is the opt-in, and it
is ON by default, so a user who wants the lock back must turn it off (GO-15).
Never apply a sensor mode while the switch is OFF.

## The picture-adjustment panel resets everything

The panel is session-scoped by design, and "Reset all" clears the store. The
gravity row is a global preference, so it must read `AppState`, not
`VideoTransformState`, and must not be part of the reset (GO-11).

## Two orientation writers

`SystemChrome.setPreferredOrientations` and the Android channel both call
`Activity.requestedOrientation`. If any widget other than `use_orientation.dart`
starts calling either one, the last writer wins and the switch appears to do
nothing intermittently (GO-6, GO-7).

## Large-screen Android 16

Apps targeting SDK 36 lose orientation restrictions on displays with a smallest
width of 600dp or more. Phones are unaffected; tablets and unfolded foldables
follow the system. This is an accepted gap, not a bug to chase (GO-16).
