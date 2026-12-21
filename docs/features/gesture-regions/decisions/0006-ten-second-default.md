# 0006 - The guard window defaults to ten seconds

- Status: accepted
- Date: 2026-12-08
- Supersedes: 0004 (window default only)

## Context

The first guard release shipped a ten-minute window. That is long compared to
the problem it solves: the guard only has to swallow a late second tap that the
double-tap recognizer already gave up on (Flutter's double-tap timeout is
300 ms). Ten minutes makes the double-tapped region ignore deliberate single
taps for so long that it feels broken, and the rest of the screen was never
blocked anyway.

Stored layouts already contain the old value, and the first migration marker is
already true, so changing the constant alone would leave existing installs on
ten minutes forever.

## Decision

- `kDefaultTapGuardSeconds` is 10.
- `AppState.gestureTapGuardWindowMigrated` is a second one-time marker.
  `_normalizeLoaded` calls `correctSeekTapGuardWindow` while it is false: an
  armed seek cell holding exactly `kLegacyTapGuardSeconds` (600) moves to the
  current default. Any other stored value is kept as a user choice.
- The marker persists like the first one: with the next state write or
  `dispose`.

## Consequences

- Fresh installs and old installs converge on ten seconds after one boot.
- A user who deliberately chose exactly 600 s loses it once; every other
  custom window survives.
- The window remains configurable up to 23:59:59.

## Rejected

- **Keeping ten minutes**: too long for a guard that only needs to cover a
  late second tap.
- **One-shot swallow (ignore exactly the next single tap)**: no time window to
  explain, but it would also eat a deliberate tap right after a double tap and
  is harder to reason about in the guide.
- **Rewriting 600 on every load**: would override a later explicit choice.
- **No migration**: existing installs would never see the new default.
