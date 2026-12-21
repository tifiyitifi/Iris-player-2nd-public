# 0056 - A refused projected commit drops its preview

- Status: accepted
- Date: 2026-12-19

## Context

`BgProjectedSliderView.finishSeek` kept a non-dragging preview on the dropped
landing until the projection published a different target. When
`requestProjectedSeek` refused the write (the run turned off, the row left the
queue), the projection never moved, so the thumb stayed on a landing that never
happened.

## Decision

`requestProjectedSeek` reports whether it wrote. A refused commit clears the
preview, handing the thumb back to the projection.

## Consequences

- The bar can only show a landing the runtime accepted.
- An accepted commit keeps its preview until the projection publishes it,
  exactly as before.
