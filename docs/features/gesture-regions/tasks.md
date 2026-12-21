# Gesture regions - tasks and accepted gaps

## Open work

- No visual countdown of the armed window; the lock is silent until a tap is
  swallowed. A future OSD could show "single tap locked for m:ss", but it is not
  requested and would add a second timer UI.
- The guard is configured per profile (portrait / landscape / side). A user who
  wants it everywhere must enable it in each profile's double-tap editor.
- `CupertinoTimerPicker` caps the window at 23 h 59 min 59 s. A longer window is
  not expressible through this UI.

## Accepted gaps

- **Classic engine**: no regions means no guard. The setting only exists in the
  region editor; classic mode is unaffected by design (see `decisions/0001`).
- **Runtime-only window**: leaving the player page or restarting the app clears
  the lock (see `decisions/0003`). This is the chosen behaviour, not a bug.
- **Cancelled double tap**: the action still dispatches on the second press-down
  (pre-existing limitation), but the lock does not arm until Flutter confirms the
  double tap. A cancelled press can therefore perform the action once without
  starting the ten-minute window.
- **Guide cells shorter than 100 px**: the centre icon is dropped when a guard
  note is present, so the note and the action label never overlap it.
