# 0002 - Transient speed is live but never touches the regular restore memory

- Status: accepted
- Date: 2026-11-28

## Context

Two defects shared one cause:

- The top-region long press activated with `updateRate(transientRate)`, which
  routes through `applyRateChange` and therefore wrote `rateBeforeReset`.
- During the drag only `transientRate` changed, so the label followed the finger
  but playback did not: both backends read `rate`.

`rateBeforeReset` is the memory used by the desktop Z key and by the ring dial
corner (ADR 0001). Letting a temporary override rewrite it makes "restore the
last regular speed" restore a speed the user never chose regularly.

## Decision

- Only explicit regular-rate paths write `rateBeforeReset` (`applyRateChange`,
  plus the atomic `applySpeedReset` and `rollbackRatePreview`); every transient
  and dial path uses a no-memory setter.
- Add no-memory setters: one updates `rate` and `transientRate` in memory for
  each transient step; another writes only `rate` and persists, for activation
  restore and for the dial corner.
- A transient hold is live: every step writes `rate` in memory so the backends
  follow. Release restores `playbackRateBeforeTransient` with the no-memory
  setter and persists once, which also flushes the final `transientRate`.

## Consequences

- One storage write per hold instead of one per frame.
- A mid-hold app teardown leaves the persisted state at the pre-hold rate,
  which is the correct regular rate.
- The regular memory survives any number of transient holds unchanged.
- The gesture overlay's cleanup path must use the same no-memory restore.

## Rejected

- **Keep using `updateRate` everywhere**: simplest, but permanently leaks the
  transient value into the Z/dial memory.
- **Drive the player from `transientRate` while active**: would add a second
  live-rate source in the backends and a race with `rate`.
- **Persist every transient step**: identical symptom to the held X/C keys —
  UI jank from re-encoding the whole settings blob many times per second.
