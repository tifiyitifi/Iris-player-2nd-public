# Gesture regions - recurrences

## The misfire this feature targets

A double tap only exists if the second press lands inside Flutter's double-tap
timeout. A slightly late second tap is delivered as a single tap first, and the
region's `toggleControls` action flashes the control bar. This is a timing
property of the gesture arena, not a logic bug; the guard is the accepted cure.

## Couplings that keep returning

- **The region rect is the identity of the lock.** The guard stores the
  normalised rect at double-tap time, not the region index. Rebuilding the grid
  (split-line drags) reorders regions, so storing an index would lock the wrong
  cell after an edit.
- **Action preservation and guard preservation are the same problem.** The
  editor rebuilds every cell from the old layout by maximum intersection. Any
  future field added to `GestureRegion` must be copied there too, or a line drag
  silently resets it.
- **The tap dead zone is per-tap and the guard is per-time.** The tap layout's
  `none` cells already swallow taps while the panel is hidden; the guard is the
  temporal, per-rect version and must be checked first so it also covers a
  visible panel.
- **The guide's icon and its labels share one cell.** The guide stacks the
  region icon and two independent text layers. A new note must claim an edge
  opposite the action label; when the cell is too short, dropping the icon is
  cheaper than overlapping it.
- **Arming on the second press-down is too early.** The existing action dispatch
  already accepts that limitation, but a ten-minute lock must be conservative:
  arm only on the confirmed `onDoubleTap`, never on the down that may still be
  cancelled.

## Not a recurrence

The classic engine has no regions, so it has no rect to arm and no guard state.
Switching between engines mid-session simply changes whether the region engine is
the one receiving taps.
