# 0003 - The window is runtime-only

- Status: accepted
- Date: 2026-12-06
- Supersedes: none

## Context

The guard window is a comfort state tied to the current viewing session. A
ten-minute window is long enough that persisting it could outlive the session
that created it; a user could reopen the app the next day with a region that
still ignores taps and no visible reason why.

## Decision

The armed window lives in a hook ref (`TapSuppressionWindow`) inside
`useRegionGesture`. It is not written to `AppState`, the metadata rows or the
legacy blob. Leaving the player page or restarting the app clears it. The
configuration (switch + seconds) is persisted with the region; only the armed
window is not.

## Consequences

- No schema or settings-transfer change is needed for the window.
- A restart always returns to a tappable screen.
- A user who leaves the player and comes back loses the lock; they can simply
  double tap again.

## Rejected

- **Persist the end timestamp**: would survive restarts but needs a wall-clock
  write on every double tap, a clock-skew policy, and a way to explain an
  expired-looking lock after a long break.
- **Persist a duration countdown**: replaying time while the app is dead is
  misleading and has the same clock problems.
