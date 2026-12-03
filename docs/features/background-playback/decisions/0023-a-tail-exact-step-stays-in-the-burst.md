# 0023 - A tail exact step stays in the burst

Date: 2026-12-03
Status: accepted

## Context

The strict step keeps its landing in a `StepIntent` burst so a held key advances
from the accumulated target instead of re-aiming at a stale position while the
decoder catches up. The non-VM and VM tail branches of the media_kit hook record
the exact landing; the fvp hook did not. Its tail exact step called `seek(...,
'step-exact')`, and fvp's `seek()` only records the accumulator for
`src == 'step'`, so the burst was left stale and the two backends diverged.

## Decision

A tail `StepTailAction.exactStep` records the same landing as the normal exact
path before it seeks: the file target on the single-file path, the segment-local
target on the VM path. Other tail actions (finish, hold) are unchanged.

## Consequences

- The OSD, the burst accumulator and the landed picture agree on both backends.
- No behavior change for a normal (non-tail) step or for a finish/hold tail.
