# 0010 - The picture adjustment carries a scope: this playback or every playback

- Status: accepted
- Date: 2026-12-13

## Context

0002 kept the adjustment session-scoped because "every video stays flipped"
reads as a bug. In practice viewers often watch a run of videos that all need
the same mirror, rotation or color, and resetting on every media change forces
them to redo the adjustment each time. The trap 0002 named is real, but it is a
default-behaviour problem, not a reason to remove the carry-over entirely: the
user asked for an explicit, visible choice.

The panel is also hard to reach while watching: the More menu is the only
entry, and a viewer adjusting the picture wants a single key.

## Decision

`VideoTransformState` gains a `scope` field (`VideoTransformScope.once` /
`.always`), defaulting to `always`. It is runtime-only like the rest of the
state:

- a media change resets the picture only under `once`;
- under `always` the whole adjustment (orientation and color) carries into the
  next video;
- switching back to `once` does not touch the current picture; the reset
  happens on the next media change;
- `resetAll` clears the six picture fields and keeps the scope;
- an app restart still starts neutral, so nothing survives a launch.

The desktop PotPlayer scheme binds `Alt+V` to open the panel. PotPlayer's own
`Ctrl+Z` / `Ctrl+P` (the flips themselves) stay free for future parity, and
`Alt+K` (rotation options) is not taken.

The panel shows the scope selector, a scope-dependent hint, and a collapsible
explanation of the feature and the default shortcut.

## Consequences

- The default behaviour changes from "reset on every media change" to "carry
  until reset"; the selector makes the choice visible.
- No persistence, no Drift change, no meta-settings row.
- The More menu entry and the keyboard share one panel opener.
- The rule register gains scope rows and VT-13/VT-28 are annotated: their
  media-change clause now describes the `once` branch.

## Rejected

- Persisting the adjustment across launches: the 0002 trap, and the user
  explicitly declined it.
- A third scope (per scenario, per folder): the two the user asked for cover
  the practice; anything finer is a per-file profile feature.
- Binding `Ctrl+Z` / `Ctrl+P` to the panel: those are PotPlayer's direct flip
  keys and should stay available for that meaning.
- A `;`-prefixed sequence: `Alt+V` is free, single-chord and faster.
