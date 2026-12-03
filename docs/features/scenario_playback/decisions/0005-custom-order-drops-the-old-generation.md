# 0005 - Switching to the custom order drops the old generation

Status: accepted

## Context

`buildQueueIndex` refuses to build for the custom order (0004), but it returned
0 without touching the generation built for the previous order. Queue page
reads go through `ensureQueueIndex`, which caches the zero answer, yet four
readers resolve `currentBuildId` themselves: the tag view, tag intersection
counts, VM group search and occurrence recovery. Those readers kept serving the
pre-custom rows, so the list (live walk) and the recovered current item could
disagree - for example a current item that is no longer in the queue, with
`establishCurrentPosition` unable to find it.

## Decision

When the order is custom, `buildQueueIndex` clears the scenario's persisted
generation (`clearScenario`) before returning 0. The direct readers resolve the
build id through one guard that answers 0 for a custom order, which also covers
the cold-start window before a build call has run.

## Consequences

- The custom queue is consistently unindexed: every reader falls back to the
  same live walk.
- A generation built for the previous order cannot survive a mode switch, on
  disk or in the readers' in-memory caches.
- Switching back to a concrete order rebuilds normally: the cleared signature
  forces the next build.

## Alternatives rejected

- Guarding only the four readers: correctness holds, but the old generation and
  its blobs stay on disk with nothing able to use them.
- Rebuilding a custom-aware index: rejected in 0004.

## Superseded by

Superseded by: 0011 - a custom order now HAS a generation, so switching orders
rebuilds it (the signature carries the order flag and each row's placement and
append batch). The old generation is evicted by the build instead of a clear.
