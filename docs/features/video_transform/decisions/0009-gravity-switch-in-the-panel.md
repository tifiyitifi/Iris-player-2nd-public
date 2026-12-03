# 0009 - The gravity switch lives in the picture-adjustment panel

- Status: accepted
- Date: 2026-11-27

## Context

The player's More -> picture adjustment panel is session-scoped: mirror,
rotation and color reset when the media changes (0002). The new gravity switch
is a persisted, app-wide preference, so putting it in that panel mixes two
lifetimes on one surface.

The user asked for the entry there anyway, next to the manual rotation controls:
that is where a viewer looks when the picture is sideways.

## Decision

The panel hosts one global row, rendered only on mobile:

- it reads and writes `AppState.followGravityOrientation` (the same field as the
  Settings row), not `VideoTransformState`;
- "Reset all" and the per-item resets never touch it;
- the panel's session-only hint stays true for the other rows and does not
  claim the gravity row is session-scoped.

## Consequences

- One preference, two entry points, one store field; no dual write path.
- The row is visible on a surface that otherwise resets; a user could believe it
  resets too. The row is placed above the session hint block so the orders are
  visually distinct.
- The feature does not add anything to the picture-adjustment reset logic or the
  screenshot transform.

## Rejected

- **A separate panel**: a second More entry for one switch adds navigation cost
  and hides the control from the place the user asked for.
- **A session-scoped gravity flag**: the user expects the choice to stick across
  videos and launches.
