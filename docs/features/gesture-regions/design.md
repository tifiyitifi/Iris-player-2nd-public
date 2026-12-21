# Gesture regions - design

## Data model

`GestureRegion` (Freezed + JSON) gains two fields:

- `suppressSingleTapAfterDoubleTap` (bool, default `false`);
- `suppressSingleTapSeconds` (int, default `10`).

Both are optional in JSON, so a blob written before the feature loads with the
guard off. `hasActiveTapGuard` is the single predicate shared by the runtime, the
editor and the guide: the action must be real (`!= none`), the checkbox on, and
the window positive.

No Drift schema change is involved: layouts live inside the `AppState` JSON
(legacy blob and metadata `app.*` rows). The new fields flow through
`toJson`/`fromJson` unchanged.

## Topology

`LayoutTopology.rebuildLayoutFrom` re-derives the cell grid after a split-line
drag. It used to keep only the old action type; it now copies the whole matched
`GestureRegion` (action + both guard fields) from the old region with the
largest intersection. A guard therefore follows the cell that inherits the old
region instead of disappearing on the first drag.

## Runtime

`TapSuppressionWindow` (pure Dart) owns a list of `(rect, until)` entries:

- `arm(rect, now, window)` prunes expired entries, drops a non-positive window,
  replaces an existing entry for the same rect, and adds the new one;
- `blocks(pos, now)` prunes and returns true when any armed rect contains `pos`;
- `clear()` drops everything.

Times are parameters so expiry/re-arming are testable without waiting.

`useRegionGesture` owns one window in a hook ref (runtime-only, dies with the
player session). Arming is deliberately split from action dispatch:

1. `onDoubleTapDown` (touch) resolves the double-tap region under the finger.
   If `hasActiveTapGuard` holds, it stores the region as `pendingTapGuard`;
   the action still dispatches here, preserving the existing known limitation.
2. `onDoubleTap` (Flutter confirmed the gesture) arms the window for the pending
   rect. `onDoubleTapCancel` drops the pending entry. A cancelled second press
   therefore cannot lock the region for the configured window.

`onTap` checks `blocks()` before the tap-region hit test and before the
`none` / outside fallback. A blocked tap is swallowed entirely (no controls
toggle, no click-gate arming). The check is per rect, so the untouched part of
the screen still works. The double-tap recogniser is not touched: it keeps
seeing the tap-downs and can still fire the action.

## Editor

`showGestureRegionSettingsSheet` replaces the old pick-one list for the
double-tap intent. It holds local state for action, guard checkbox and duration,
and returns the three values only on "Apply". The wheel is
`CupertinoTimerPicker(mode: hms)` (0-23 h, 0-59 min, 0-59 s). A zero window
disables Apply and shows an inline error. A `none` action hides the guard block
and saves it disabled: there is nothing to arm.

The full-screen editor shows a small amber `touch_app` + `m:ss` marker on
guard-enabled cells, so the configuration is visible before saving.

## Guide

`GuideRegionEntry` carries the two guard fields. `_regionBoxBase` drops the
centre icon when a guard note would collide with it (cell height below 100 px).
The action label stays on the bottom edge, the guard note on the top edge:
"Double tap: taps off for 10:00". Neither can cover the icon or each other.
Regions without an active guard draw nothing extra.

## Invariants

- The guard rect is the region's normalised rect at double-tap time; later line
  drags do not retroactively move an armed window.
- Only confirmed double taps arm; single taps and cancelled double taps do not.
- The lock never persists; a restart starts with no armed rect.
- Changing the selected action to `none` always saves the guard off.

## Defaults and the one-time migration

Seek regions (`seekForward` / `seekBackward`) ship with the guard on in all
four default double-tap layouts (`gesture_layouts_default/left/right.dart`,
through `r(rect, action, tapGuard: true)`).

Old blobs carry no guard fields, so after parsing "never configured" and
"explicitly off" look identical. `AppState.gestureTapGuardMigrated` resolves
that ambiguity once:

- `_normalizeLoaded` (both persistence paths) calls the pure
  `migrateTapGuardDefaults` after grid cleaning and default merging;
- while the marker is false, every profile's `doubleTap` layout gets
  `migrateSeekTapGuard` on each cell (guard on, window normalized to the current
  default when it is 0), and the marker flips to true;
- a second marker, `gestureTapGuardWindowMigrated`, covers installs that already
  ran that migration with the old ten-minute default: `correctSeekTapGuardWindow`
  moves a seek cell still holding exactly `kLegacyTapGuardSeconds` to the current
  default. Any other value is a user choice and stays;
- the markers ride the normal state writes (any mutation, or `dispose`), so a
  later user choice is never overridden. If the app dies before any
  write, the migration simply re-runs idempotently;
- a fresh install starts from the armed defaults, so the markers only matter
  once a stored layout exists.

## Invariants (migration)

- The migration touches only `GestureIntent.doubleTap` regions.
- Only seek actions are armed; `playPause`, tag strip and `none` stay as stored.
- A non-zero custom window survives; only 0 is normalized.
- The window correction touches only armed seek cells holding the legacy default.

## Side-pan partition

The side profiles' vertical-pan layouts are not guard configuration, but they
follow the same default-plus-marker policy:

- `rightSideGestureLayouts` / `leftSideGestureLayouts` fill the full width:
  `[60% brightness | 20% step | 20% volume]` on the right and
  `[20% brightness | 20% step | 60% volume]` on the left;
- the strip nearest the screen centre used to be an explicit `none` region
  (`kRS_40_0_40` / `kLS_60_40_40`, kept as historical constants for the
  comparison);
- `AppState.gestureSidePanMigrated` guards `migrateSidePanPartitions` in
  `_normalizeLoaded`. It compares rect and action only (the guard fields are
  double-tap configuration) and ignores region order; anything that is not
  exactly the old default is a user edit and survives;
- an imported settings snapshot bypasses `_normalizeLoaded` (the settings
  coder applies `AppState.fromJson` verbatim), so a marker can arrive false
  together with the old layout; the next boot migrates it idempotently.

## Invariants (side pan)

- No default side-pan region is `none`.
- The migration touches only `GestureIntent.panVertical` in the two side
  profiles.
- The outer 20% keeps its function under the thumb: volume on the right,
  brightness on the left.

## Copy

The window is a duration, never a clock time. `formatDurationHms` (`mm:ss`) is
the media-timeline shape and stays there; the guard copy goes through
`formatDurationHuman` (`lib/utils/format_duration_human.dart`), which composes
ARB messages (`duration_hms` … `duration_s`) and omits zero units. The sheet
hint, the editor cell badge and the guide label all use it. The wheels keep
their own h/m/s labels.

## Invariants (copy)

- Every rendered window carries a unit word; no bare colon shape.
- Only the units that are non-zero appear.
- Unit words are localized; no caller concatenates them.

