# Speed - design

## Two speeds, two memories

The app keeps three rate fields in `AppState`:

```
rate                       // the actual playback rate, drives both backends
rateBeforeReset            // last explicit non-1.0 regular rate (Z + dial)
transientRate              // last temporary rate chosen by the top long press
playbackRateBeforeTransient // the regular rate to restore after a hold
```

Only explicit regular-rate paths write `rateBeforeReset`: `applyRateChange` for a
normal non-1.0 change (X/C, picker, bottom-region gesture), plus the atomic
`applySpeedReset` (Z toggle) and `rollbackRatePreview` (picker cancel). Transient
holds and the dial corner call no-memory setters instead, so a temporary speed
can never be promoted into the regular memory and then served back as if the
user had chosen it as a regular speed.

## Dial corner target

The corner does not read `transientRate` first. It resolves, in order:

```
rate != 1.0                  -> 1.0
rateBeforeReset != 1.0       -> rateBeforeReset
otherwise                    -> transientRate
```

This is desktop `Z` semantics plus one phone-only fallback. The fallback exists
because a phone has no X/C keys: without it, a fresh install (both memories at
1.0) would have a dead speed corner. Tradeoff: after the fallback applies the
transient rate, that value is NOT copied into `rateBeforeReset`, so a later
long-press speed change is picked up by the next fallback. The in-app
known-issues dialog says so explicitly (SPD-5).

## Transient live apply

A top long press is a temporary override, not a settings edit:

1. remember the current regular rate;
2. set `rate` and `transientRate` in memory on every gesture step (no storage
   write, no `rateBeforeReset` write) so both backends follow the finger;
3. on release, write `rate = playbackRateBeforeTransient` and persist once —
   this also flushes the final `transientRate`.

`PlayerUiStore.isTransientSpeedActive` marks the window; the gesture overlay's
cleanup uses the same no-memory restore so a mode flip cannot leak a temporary
rate into the regular memory.

## Session-kind dispatch

`dualAxisSpeedPanIntent` receives the active session kind and accepts only that
session's action: `updateTransientSpeed` for a transient hold,
`updatePlaybackRateFromSelector` for the regular window. A custom layout that
assigns the other session's action to the only speed axis gets no change rather
than the wrong writer. The regular window carries its own in-memory open flag,
so it also enters the dual-axis dispatcher when no transient flag is set.

## Two-bar session

`SpeedGestureSession` (pure, unit-tested) replaces "dominant axis = value axis":

- state: current index into `speedStops` (0..99), active row (whole/tenths),
  per-row horizontal anchor, vertical switch anchor;
- `update(total)` first checks vertical travel against `kSpeedRowSwitchDy`.
  Up selects the whole row, down selects the tenths row. A switch re-anchors
  BOTH axes so the composed value does not jump;
- horizontal travel is measured from the active row's anchor. 64px = one step:
  one tenth on the tenths row, one whole on the whole row. It is applied to the
  SAME linear index, which is why tenths carry into whole and whole steps keep
  the tenths digit;
- `singleAxis` skips switching and keeps the legacy horizontal 0.1 mapping.

The selector renders two horizontal bars from `speedCoarseFine(index)`. Only
the active bar follows the row offset; the other stays put and is dimmed.

## Why vertical no longer changes the value

The old gesture used the dominant axis: horizontal = 0.1, vertical = 1.0. That
made the vertical wheel hard to discover and meant a diagonal drift silently
switched what the gesture meant. With two horizontal bars, vertical movement
only chooses WHICH bar the horizontal movement edits, which is predictable and
matches the two-wheel picker metaphor already used by the rate dialog.

## Invariants

- Only explicit regular-rate paths (`applyRateChange`, `applySpeedReset`,
  `rollbackRatePreview`) write `rateBeforeReset`.
- No transient or dial operation writes `rateBeforeReset`.
- One storage write per completed transient hold, never per frame.
- Row switching never changes the rate by itself.
- `speedStops` stays the single source of truth: index 0..99, rate 0.1..10.0.
- Both gesture engines (region and classic) use the same session.
- No Drift schema change; no new persisted setting.

## Data model

```
SpeedGestureSession {
  mode, index, row = tenths,
  rowDxAnchor, rowBaseIndex, rowDyAnchor
}
update(total) -> (index, row, rowOffset)
```
