# 0005 - Alt arrows step by the configured seconds exactly

- Status: accepted
- Date: 2026-12-05
- Supersedes: 0004

## Context

0004 split the exact step across two chords: Alt+Left/Right was a fixed one
second, while Alt+Shift+Left/Right used the configured base step. In use the
fixed second was a second, unrelated ladder: the one step size the user tunes
(`AppState.seekStepSeconds`) only applied to the less reachable chord, and the
main Alt key ignored it. Alt+Shift was also a second chord for the same idea,
so the default table carried a modifier combination it did not need.

The exact-seek mechanism itself was right: the `step-exact` source lands on the
requested millisecond on both backends, shares the `StepIntent` burst, and
persists the requested target at the tail.

## Decision

- Alt+Left/Right binds the configured `seekStepSeconds` step (default 5s) with
  the exact landing, repeatable while held.
- Alt+Shift+Left/Right is deliberately UNBOUND in the default table. The combo
  stays recordable, so a user may bind any action to it in the editor.
- The dedicated fixed one-second action is removed: no binding reached it after
  the change, and an unreachable action would leave a dead row in the editor.

## Consequences

- `rules.md` supersedes KEY-1/KEY-2 with KEY-5; KEY-3 (held accumulation) and
  KEY-4 (tail persistence) still hold and now cite this record too.
- A user override that named the removed fixed-one-second action is skipped by
  the keybind codec (unknown action) instead of leaving a dead key.
- `scripts/check-window-rules.ps1` stays the gate.
