# 0022 - A strict step reports the landing the seek can take

- Status: accepted
- Date: 2026-12-03

## Context

Two clamps shorten a Sub Audio seek:

- The bounded A/B window (`asMediaPlayer(seekFloorMs, seekCeilingMs)`) clamps
  every seek issued through the view; the strict-step accumulator only saw the
  unclamped target, so a held Alt+arrow kept raising the OSD past the window
  while the picture stopped at its edge.
- media_kit's tail exact path used `stepSeekTargetMs`, which stops at the media
  duration, while `seek` applies the shared `lastSeekableMs` guard. The OSD and
  the accumulator could therefore report a landing the engine never takes.

fvp already used `exactStepTargetMs` on its tail exact path.

## Decision

- The Sub Audio view clamps the strict-step target with the same window helper
  that `seekCapped` uses, and records the clamped landing in the burst
  accumulator and the OSD target.
- Both backends use `exactStepTargetMs` (which stops at `lastSeekableMs`) for a
  tail exact step; the media_kit path keeps the `step` source so the burst stays
  alive.

## Consequences

- The OSD, the accumulator and the picture agree at the window edges and at the
  media tail.
- A clamped step does not keep accumulating into an unreachable position.

## Rejected

- **Only clamp the seek and leave the OSD nominal**: the user sees a target the
  picture cannot reach, which reads as a broken step.
- **Clamp the accumulator to the media duration**: that still lets a windowed
  run walk past the A/B ceiling.
