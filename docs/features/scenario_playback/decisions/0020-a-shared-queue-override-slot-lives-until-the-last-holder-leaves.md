# 0020 - A shared queue-override slot lives until the last holder leaves

- Date: 2026-12-18
- Status: accepted
- Private history: working tree (2026-12-18)
- Superseded by: none

## Context

`ScenarioBrowserStore.queueOverrideModes` is keyed by `ScenarioSurfaceTarget`
(0017), but a target can have two queue-override surfaces mounted at the same
time: the always-on playlist dock and the floating queue popup are both
`foreground`, and the 副音 dock and the floating 副音 panel are both
`background`. A mounting browser seeded the slot to `queue` and its unmount
unconditionally removed the entry, so closing one surface threw the other
surface back to the queue page (or, when the other was the dock, reset a page
the user was still reading). Opening the second surface also reset the first
one to the queue.

## Decision

- The slot is reference-counted per target: a mounting queue-override browser
  calls `acquireQueueOverride(target)` and its unmount calls
  `releaseQueueOverride(target)`. The entry is removed only when the last
  holder leaves; a release with no holder is a no-op.
- `acquireQueueOverride` seeds the slot at `queue` only when the slot is
  EMPTY. A second surface of the same target joins the open page instead of
  resetting it; both surfaces keep showing the same page of the same playback
  instance (the slot was never a per-surface page).
- `resetQueueOverride` stays as the explicit force-reset (tests/teardown) and
  clears the holder count as well, so later releases cannot underflow.

## Consequences

- Closing the popup leaves the dock on its page; closing the dock leaves the
  popup on its page; the persisted manager mode is still never touched.
- A newly opened popup shows the page the dock is currently on (e.g. Sources
  after Manage was opened in the dock) rather than always starting at the
  queue. That is the cost of sharing one slot per target.
- Independent navigation per surface would need a per-surface token threaded
  through the pages and data sources; that is deliberately out of scope until
  the shared page proves wrong.

## Rejected alternatives

- Per-surface tokens (one slot per mounted panel): gives independent pages
  but requires a token parameter through the coordinator, all five pages and
  the paged data sources, and it splits the two views of one playback
  instance into divergent states.
- Seeding `queue` on every mount: opening a second surface would still reset
  the first one's page, which is the same bug on mount instead of unmount.
