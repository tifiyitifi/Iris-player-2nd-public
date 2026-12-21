# 0027 - The playback provider owns the Sub Audio scenario position; the store owns the window

- Date: 2026-12-10
- Status: accepted
- Private history: working tree (2026-12-10)
- Superseded by: 0043 (the 副音 runtime keeps its queue/transport in store+pool; the position write is an explicit bookkeeper helper, not a second playback provider)

## Context

The unified playback provider (C1/C2) can now be bound to the 副音 workspace,
but two components could write that workspace's `scenario_state` row:

- `BackgroundPlaybackStore._persistCurrentOccurrence`, on every queue move
  (step, jump, refresh, completion, gate re-open);
- `ScenarioPlaybackProvider._persistCurrent` / `advanceTo`, the same write the
  foreground performs.

Two writers of one cursor is the drift this whole unification exists to
remove: whichever lands last wins, and the queue panel, the resume lookup and
the provider's locate cache then disagree about the current item. Retiring the
store's queue fields entirely (the original C4 sketch) does not work either:
the engine and the mapping/timeline math read `queue` / `currentIndex`
synchronously every frame, while the provider resolves asynchronously through
the scenario index.

## Decision

- Exactly ONE writer of the 副音 scenario's current occurrence at runtime:
  `ScenarioPlaybackProvider` (the registry's `background` instance).
  `BackgroundPlaybackBootstrap.init` attaches it to the store as a
  `ScenarioPositionBookkeeper`; the store's own `setCurrentItemFor` call
  remains only as the store-free fallback (unit tests, early boot).
- The store KEEPS the synchronous working set the engine reads: `queue`,
  `queueWindowStart`, `queueTotal`, `currentIndex`, transport, gate, mapping
  session, alignment, pair and ratios. The window is a cache of the scenario's
  page, refreshed by the store's move paths from `BackgroundScenarioPool`.
- `bgRepeat` and `shuffleSeed` stay VIEW state: repeat is a MIRROR of the
  scenario's repeat mode (the scenario is the authority; the cycle command
  writes it once and updates the mirror for synchronous UI), shuffle is a
  non-persisted page-read override that is never written back to the scenario.
- The provider's position publish is the 副音 context's own signal, not the
  foreground's (`PlaybackPositionSignal.instance`).

## Consequences

- C4 retires the DUPLICATED AUTHORITY, not the window: the direct scenario
  position write becomes the provider's, shuffle stays unpersisted, and
  `bgRepeat` remains a mirror the scenario owns. The queue fields remain as the
  runtime's cache.
- The 副音 bar position is now produced by the same locate path as the
  foreground's.
- Store-free tests keep working through the fallback; the delegation is pinned
  by `test/bg_position_bookkeeper_test.dart`.

## Rejected alternatives

- Provider owns the window and the store mirrors it (the original C4): the
  engine's per-frame reads would become async or need a mirror anyway, so the
  same state would move, not disappear - while every move would cost an extra
  resolve.
- Store keeps writing and the provider never books for 副音: then the provider's
  next/previous/advanceTo (the unified step the UI is supposed to use) would
  silently desynchronize from the runtime.
- Both writing with "last write wins": the drift is exactly the reported class
  of bug this removes.
