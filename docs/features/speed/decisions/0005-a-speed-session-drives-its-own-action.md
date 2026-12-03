# 0005 - A speed session drives only its own action

Date: 2026-12-03
Status: accepted

## Context

The dual-axis speed gesture has two independent sessions:

- the transient hold (`activateTransientSpeed` / `updateTransientSpeed`),
  which writes `transientRate` live and restores the regular rate on release;
- the regular window (`showPlaybackRateSelector` /
  `updatePlaybackRateFromSelector`), which writes the user's regular rate and
  its restore memory.

The gesture editor lets every long-press action and every pan axis be assigned
independently. `dualAxisSpeedPanIntent` originally treated both pan actions as
interchangeable "speed" actions and preferred the horizontal axis. A custom
layout could therefore drive a transient hold through the regular writer (it
rewrote `rateBeforeReset`, which was then persisted) or drive the regular
window through the transient writer (the chosen rate was never persisted).

The regular window also had no session flag, so a custom layout with a
non-speed vertical axis could not reach the whole bar at all, or executed a
seek/volume gesture while the speed window was open.

## Decision

1. The pan dispatcher receives the session kind and only accepts the action
   that belongs to it: `updateTransientSpeed` for a transient hold,
   `updatePlaybackRateFromSelector` for the regular window. If no axis carries
   that action, the gesture does nothing rather than borrowing the other
   writer.
2. The regular window carries its own in-memory "open" flag, so a dual-axis
   pan is routed through the same dispatcher even when neither transient flag
   is set. This keeps the two-bar model reachable in custom layouts and keeps
   seek/volume off the speed overlay.
3. Both gesture engines resolve the displayed rate through
   `SpeedGestureSession.rateAt`: the real anchor until the first horizontal
   step, the snapped stop afterwards. The classic engine passes the live rate
   as `initialRate`, so an off-grid preset is not snapped by a dead-zone frame.

## Consequences

- `rateBeforeReset` can no longer be written by a transient hold.
- A regular speed choice persists even when the transient action sits on the
  other axis.
- A custom layout that assigns neither axis the session's action gets no
  speed change; the editor shows the assignment, so the fix is a configuration
  change rather than a silent seek.
- The classic and region engines now share the off-grid anchor rule.
