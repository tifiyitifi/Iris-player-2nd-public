# 0045 - A looping file phases from its own head, and a scrub never resyncs

- Date: 2026-12-18
- Status: accepted
- Private history: working tree (2026-12-18)
- Superseded by: none

## Context

`resolveCycleTarget` is shared by the runtime mirror and `BgProjection`, so the
drawn position and an executed seek can never disagree about the cycle. For
`Repeat.one` it took `(fgMs - offsetMs) % fileDurMs`. But `offsetMs` is the
queue-VIRTUAL offset (`fg - bgVirtual`, pinned in the runtime as
`alignVirtualOffset`), and a file at index N starts at the sum of the durations
before it. The modulo therefore ran on the queue axis while the result was used
as the file's LOCAL axis: whenever the looping file was not the first entry, the
phase was shifted by the prefix. With equal durations the prefix is a whole
number of cycles, which is why the tests (all `currentIndex: 0`) never saw it.
The drift detector folds by the cycle length, so a pair stuck at the wrong phase
looked "in sync" and was never repaired.

Separately, the one-shot stall latch is fed
`settled: !fgJump && !bgJump && !fgLanding && !bgLanding`. `isScrubbing` only
gated `resolveBgMirrorAction`. During a slow drag the foreground moves by less
than the jump slack per tick, so a sample looks settled while the drift grows
past the threshold; the latch then seeked (or rolled) the Sub Audio timeline
mid-drag - exactly what LOCK-5 forbids.

## Decision

- The `Repeat.one` landing subtracts `timeline.offsetOf(currentIndex)` before
  the modulo: the phase is measured from the looping file's head, and the
  returned virtual landing still carries the prefix.
- `nextStallResync` takes the scrub state itself and never resyncs while it is
  true; the caller passes `isScrubbing`. The release's own seek event re-runs
  the chain, so nothing is lost.

## Consequences

- A looping pair stays in phase for any open file, and the projection and the
  mirror agree on it.
- A scrub drag can no longer move the Sub Audio timeline; after release the
  pair aligns through the release's event as before.
- The unit tests name the prefix case and the scrub case directly.

## Rejected alternatives

- Folding the drift by the cycle only: it hides the phase error instead of
  fixing it.
- Adding the prefix to `offsetMs` at the call sites: every caller would have to
  know the open file's index, and the projection and the mirror would have to
  agree on it separately - the one-shared-function guarantee would be lost.
- Checking `isScrubbing` only in the caller's `settled` expression: the rule
  then lives in a 1100-line widget instead of the pure function that owns the
  latch, and could not be unit-tested.
