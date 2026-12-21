# 0004 - Seek regions default to the guard, old installs migrate once

- Status: accepted
- Date: 2026-12-06
- Supersedes: none

## Context

The guard shipped opt-in. The reported annoyance (a late second tap toggling
the control bar during rapid seek double-taps) is exactly the seek cells, and
asking every user to find and enable it per profile was the wrong default.

A stored layout from before the feature has no guard fields. After JSON
parsing, "never configured" and "the user turned it off" are both just
`false`, so a naive "always arm seek cells on load" would silently undo an
explicit choice on every restart.

## Decision

- The four default double-tap layouts arm `seekForward` / `seekBackward` cells
  with the default 600 s window; nothing else is armed.
- `AppState.gestureTapGuardMigrated` is a persisted one-time marker.
  `_normalizeLoaded` arms stored seek cells while it is false and always flips
  it to true; the pure function lives in `gesture_editor_models.dart` next to
  the other load normalizers.
- The marker is not persisted eagerly during load (the store's durability gate
  forbids writes before `loadOk`). It rides the next normal state write (any
  mutation) or `dispose`, so the only "lost" case is an app killed before any
  write, where the idempotent migration simply runs again.

## Consequences

- Old users get the same behaviour as fresh installs after one boot.
- Turning the guard off sticks: the marker is already true.
- Imported old bundles bypass `_normalizeLoaded` until the next restart; the
  migration then applies at load.
- Non-seek cells (`playPause`, tag strip, custom actions) keep whatever the
  user stored.

## Rejected

- **Nullable model field (`bool?`) resolved at read time**: no marker needed,
  but it complicates every consumer and the editor's tri-state.
- **Migrating on every load**: would re-arm a region the user disabled.
- **A UI prompt**: a modal asking about a gesture detail is worse than the
  documented default.

Superseded by: 0006 (the window default only; seek default-on and the one-time
migration still stand).
