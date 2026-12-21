# 0041 - Surface changes reach the runtime, and one picture action serves every surface

- Date: 2026-12-15
- Status: accepted
- Private history: working tree (2026-12-15)
- Superseded by: none

## Context

Two consequences of the shared-surface cutover were still open:

1. The 副音 queue's order menu writes the scenario row directly
   (`setSortFor` / `toggleShuffleFor` / `shuffleRefreshFor` / duplicate policy /
   source-internal), then called `BackgroundQueueBinding.onSurfaceOrderChanged`,
   which only refreshed the cached `shuffle/shuffleSeed/bgRepeat` mirror. The
   runtime still held its previous `store.queue` window until an unrelated
   refetch (or a refused row tap) re-resolved it, so next/prev followed the OLD
   order after the user re-sorted the 副音 queue.
2. The layout-aware picture toggle added for the control-bar menu was not
   shared: the quick bar and the segment-edit panel still called
   `setShowBgVideo(true) + cycleDisplayTarget()`. In pip/split the foreground
   picture never leaves, so those buttons could not hide the floating pane and
   flipped an irrelevant display target.

## Decision

- `BackgroundPlaybackStore.onSurfaceOrderChanged(scenarioId)` is the single
  surface-change entry: it refreshes the repeat/shuffle mirror from the
  scenario row AND reloads the runtime window in the new order around the file
  that is playing (the numeric window offsets are only meaningful in the order
  they were read in). `BackgroundQueueBinding.onSurfaceOrderChanged` delegates
  to it, and every order/definition menu toggle in the shared queue reports
  through the binding.
- `toggleBgPicture()` is the single picture action and `bgPictureShown` the
  single derived state: fullscreen arms `showBgVideo` and flips the display
  target; pip/split toggle `showBgVideo` only. The control-bar menu, quick bar
  and segment-edit panel all call it and render from the same derived state.

## Consequences

- The order menu's refresh (`fetchPage(0, pageSize)`) happens after the runtime
  window has already been re-resolved around the playing file.
- A new surface that offers picture or order actions calls the store action and
  the binding hook instead of composing the primitives itself.

## Rejected alternatives

- Letting the first refused row tap or the queue-sync observer repair the
  runtime window: the stale order stays visible until a user action fails.
- Giving each surface its own layout branch for the picture button: that is how
  the quick bar and the editor drifted from the menu.
