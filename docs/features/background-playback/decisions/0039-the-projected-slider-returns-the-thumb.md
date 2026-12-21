# 0039 - The projected slider hands the thumb back after a commit

- Date: 2026-12-14
- Status: accepted
- Private history: working tree (2026-12-14)
- Superseded by: none

## Context

The parked Sub Audio projection is a slider-local view (ADR 0032): a drag
previews locally and commits once, re-pinning the pair offset. The local
preview value was written on every drag tick and on the commit, but never
cleared, and the displayed position preferred it whenever the projection's file
index matched.

After a release the thumb therefore stayed on the dropped millisecond while the
projection kept following the foreground, until the target crossed into another
file or the widget remounted.

## Decision

- The preview carries its purpose: `dragging` while a drag is in flight, and the
  projection target that was current when it was committed.
- A drag in flight owns the thumb (the projection still describes the
  pre-drag position).
- After the commit the preview survives only until the runtime publishes a NEW
  target (the re-pinned landing); from that sample on the bar follows the
  projection again.
- A commit that cannot re-pin (no foreground anchor, unknown media key) clears
  the preview instead of holding a landing that never happened.
