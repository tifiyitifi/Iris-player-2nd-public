# 0043 - The Sub Audio runtime owns its queue; retire the provider/feed shell

- Date: 2026-12-16
- Status: accepted
- Private history: working tree (2026-12-16)
- Superseded by: none

## Context

The C1/C2 stages built a second `ScenarioPlaybackProvider` instance for 副音
(`PlaybackProviderRegistry.background`) with a `BackgroundPlaybackFeed` sink.
After the scenario cutover, every production queue read goes through
`BackgroundScenarioPool` + `BackgroundPlaybackStore`, and the shared surfaces
address the background scenario directly. The only remaining production use of
the second provider was `bookCurrent` (writing the scenario's current item);
the feed still built a one-row `BgQueueWindow.ofList([entry.file])`. That shell
looked like a second owner of the 副音 queue and invited future changes to wire
two authorities.

At the same time, two C3 acceptance checks were still open: a bounded cost for
副音 step/jump and playback continuity when the queue panel closes.

## Decision

- `BackgroundPlaybackStore` + `BackgroundScenarioPool` are the ONE 副音 queue
  and transport engine. `PlaybackProviderRegistry` holds only the foreground
  scenario provider (plus the legacy/tag providers); the second background
  provider instance and `BackgroundPlaybackFeed` / `backgroundFeedAllowed` are
  deleted.
- Scenario-position writes become one explicit helper,
  `bookBackgroundCurrentOccurrence`, using the id-explicit
  `PlaybackStore.setCurrentItemFor` for the paired background workspace.
  `BackgroundPlaybackBootstrap.init` attaches it as the store's
  `ScenarioPositionBookkeeper`; the store's direct write remains only as the
  store-free fallback. ADR 0027's single-writer intent stands; its second
  provider mechanism is superseded by this record.
- C3 acceptance: a step inside the held window performs zero `resolvePageFor`
  reads, and a step/jump across the boundary performs at most one
  (`test/bg_step_cost_test.dart`, `debugResolvePageForCalls` test seam).
  Closing the queue panel unmounts only the panel and leaves the engine playing
  the same file (`test/bg_panel_close_test.dart`).
- `FIX-6` (the one-row feed autoplay fix) is superseded by `FIX-12`; its test
  file is removed with the feed shell.

## Consequences

- There is one place to change 副音 queue/transport behaviour: the store and
  pool. No shared-surface change can accidentally target a dead provider feed.
- `ScenarioPlaybackProvider` keeps its generic context seams for the foreground
  and context tests, but the registry no longer constructs a background
  instance.
- The position write remains delegated through a seam, so store-free tests and
  the store's fallback keep working.

## Rejected alternatives

- Filling the provider feed with a full window: it would add a second queue
  authority next to the pool/store, duplicate the bounded read on every move,
  and risk resurrecting the two-writer drift ADR 0027 removed.
- Leaving the one-row feed behind a flag: it is dead production code whose
  comments claim ownership the runtime does not give it.
- Making the store read every move from the provider: the engine needs a
  synchronous per-frame window; an async projection would only recreate the
  current mirror with extra resolves.
