# 0048 - Shared surfaces dispatch to the addressed instance

- Date: 2026-12-18
- Status: accepted
- Private history: working tree (2026-12-18)
- Superseded by: none

## Context

The second-scenario cutover made the queue, sources, browse, preview and
search pages ONE implementation addressed by `ScenarioSurfaceTarget`. Several
seams kept a foreground default behind that address:

- a queue mutation re-validated `ScenarioPlaybackProvider(store)` with no
  scenario override, i.e. the ACTIVE (foreground) scenario, while the Sub
  Audio runtime was never told its queue changed (`bumpPlaybackVersion` is not
  what its sync observer listens to - that is `sourceScanRevision`);
- a directory tap in a queue-override panel wrote the persisted manager mode,
  which the panel does not render (it renders `queueOverrideModes[target]`);
- the keyboard folder-sort was the one order write that skipped
  `onSurfaceOrderChanged`, so the Sub Audio window kept the old order and
  identity-checked taps were refused;
- the parked projected slider previewed on a TAP but never committed (the
  preview latches `dragging` until a release that a tap never sends), and a
  cancelled drag left the same latch;
- a latched restart request demoted the user's next manual track switch to the
  automatic anchoring rule (POOL-9 says a manual switch starts at head);
- the runtime's duration list is `useFuture` data: on a queue rebuild it still
  held the OLD queue's durations while the new queue identity was already
  passed down, so the projection (and mirror) could map the new order with the
  old durations;
- a frame step on an audio file paused it and raised the transport hold before
  the engine's own no-op guard ran;
- the stacked desktop time row read the foreground clock next to a projected
  副音 slider.

## Decision

- `ScenarioQueueBinding` owns the post-mutation reaction
  (`syncAfterQueueMutation`): the foreground re-validates its active item (B3),
  the Sub Audio binding signals the source revision its runtime reconciles
  from. The shared data source never constructs a provider itself.
- A queue-override panel navigates through its override slot, never the
  persisted mode.
- Every order write (menu, checkbox, keyboard) calls
  `onSurfaceOrderChanged`.
- The projected slider commits a tap through `finishSeek` and clears an
  uncommitted preview on cancel.
- A user switch is manual regardless of a latched restart.
- Resolved durations are used only for the queue they were resolved for
  (`resolvedDurationsForQueue`); a rebuilt queue stands down until its own
  resolve completes.
- A frame step asks the engine whether it applies before the caller pauses or
  raises the hold.
- The stacked time row reads the same projected view as its slider.

## Consequences

- A mutation in the Sub Audio queue reaches the Sub Audio runtime and never
  moves the foreground provider; a removal of the playing file pauses per
  `replaceQueue` instead of silently switching tracks.
- The projected bar has no dead tap and no frozen thumb after a cancel.
- A duration backfill keeps the mirror alive (same queue identity); a reorder
  stands down briefly instead of mapping the wrong files.

## Rejected alternatives

- Revalidating with `ScenarioPlaybackProvider(scenarioIdOverride: ...)` for the
  background: the provider is the FOREGROUND feed; advancing the Sub Audio
  scenario through it would feed the video's player.
- Making the panel render the persisted mode: the persisted mode is a user
  preference of the manager, not per-instance state (ADR 0017).
- Keying the projection cache on the duration list contents: two different
  orders can share the same multiset of durations.
