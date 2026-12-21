# 0001 - The guard is per region, not whole-screen

- Status: accepted
- Date: 2026-12-06
- Supersedes: none

## Context

The user's report is a single tap misfiring while they double-tap the same seek
area repeatedly with one hand. A whole-screen "ignore all single taps for ten
minutes" would also work for that case, but it would strand the control bar
everywhere else on the screen: the tap layout's toggle regions, the outside
fallback and the click-to-arm gate would all stop responding.

## Decision

The guard is scoped to the normalised rect of the double-tapped region. A
double tap in the left seek cell locks only that cell; a tap on the right seek
cell, the play/pause cell, or any other area still toggles the panel normally.

## Consequences

- The user must enable the guard on each double-tap region they want protected.
  This is intentional: a tag-strip double tap should not disable tap-to-toggle.
- Region identity is the rect, not the list index, because the editor rebuilds
  the grid and reorders cells (see `design.md`).
- The guide can advertise a per-region window, which matches what the runtime
  actually does.

## Rejected

- **Whole-screen lock**: simpler state, but it makes the control bar unreachable
  by tap for the whole window and contradicts the local nature of the misfire.
- **A global on/off in Settings**: the reported case is region-specific; a
  global switch would have to be re-explained every time a layout changes.
