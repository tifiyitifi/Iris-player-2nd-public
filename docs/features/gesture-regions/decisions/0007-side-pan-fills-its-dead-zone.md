# 0007 - The side pan fills its former dead zone

- Status: accepted
- Date: 2026-12-09
- Supersedes: none

## Context

The right-side and left-side gesture profiles reserved the strip nearest the
screen centre as an explicit `none` region: 40% on the right profile (its left
edge) and 40% on the left profile (its right edge). The intent was a resting
zone for the holding hand. On a phone that strip is reachable with the same
thumb that holds the device, and a vertical swipe there did nothing at all - no
feedback, no action - which reads as a broken region rather than a deliberate
dead zone.

## Decision

- The right profile's vertical pan becomes
  `[0-60% brightness | 60-80% step | 80-100% volume]`.
- The left profile becomes
  `[0-20% brightness | 20-40% step | 40-100% volume]`: its dead zone went to
  volume, the nearest function.
- `AppState.gestureSidePanMigrated` is a one-time marker. `_normalizeLoaded`
  replaces a stored pan layout only when it is exactly the old default (rect
  and action, order-insensitive), then flips the marker.

## Consequences

- Every square of the side pan strip now answers.
- A user who deliberately kept the dead zone loses it once.
- The outer 20% keeps its function under the thumb: volume on the right,
  brightness on the left.
- The tap intent keeps its two `none` cells under the holding thumb: a tap is
  a discrete accidental touch, a pan is a deliberate drag.

## Rejected

- **Keep the dead zone**: it is the reported unused space.
- **Move the dead zone to the outer edge**: the outer edge sits under the
  thumb and is the most used part.
- **Rebalance all three functions (40/30/30)**: the requested rule is "give it
  to the nearest function"; a wider inner strip keeps step and volume under
  the thumb.
- **No migration**: stored layouts win over defaults, so existing installs
  would never see the change.
