# 0042 - Source sync runs on explicit events, never in a resolve read path

- Date: 2026-12-16
- Status: accepted
- Private history: working tree (2026-12-16)
- Superseded by: none

## Context

ADR 0033 made the 副音 source set an explicit mode, but its gate lived in
`ensureBackgroundPlaybackWorkspace()`: every caller that merely wanted the
workspace id ran the automatic-mode `syncBackgroundScenarioSources` write.
That helper is called by `BackgroundScenarioPool.resolvePage / indexOf / window
/ windowAt`, by `BackgroundPlaybackStore._bgScenarioId()` while persisting a
position, by `ensureScenarioSurfaceId`, and by the explicit mode actions.

A queue page read or a position save could therefore rewrite source rows and
signal `notifyQueueRefetch`, re-entering the sync observer. The source set
looked read-only, but reads had writes and refetch side effects; manual vs
automatic mode was also decided inside paths that did not represent a user or
lifecycle event.

## Decision

- `ensureBackgroundPlaybackWorkspace()` only ensures/creates/claims the current
  context's workspace row. It never writes source rows and never signals a
  queue refetch.
- `syncBackgroundWorkspaceSources({bool forceSync = false})` is the explicit
  sync entry. It applies the existing mode gate: never in `custom`; in
  `manual` only when `forceSync` is set; in `automatic` on an explicit event.
  The mirror still writes only on change and signals one queue refetch when it
  changed; it returns whether it changed.
- Sync runs on these explicit events only:
  - startup after the identity store load (`app_startup.dart`);
  - entry/workspace activation and the return to the default pair
    (`AppIdentityActions`);
  - source-mode / sync-mode actions and the explicit refresh button
    (`background_source_mode_actions.dart`);
  - a foreground source-row edit. `PlaybackScenarioStore` carries an optional
    `sourceRowsChanged` hook, attached by `BackgroundPlaybackBootstrap.init` to
    `syncBackgroundSourcesAfterForegroundEdit`; the hook runs after add,
    batch-add, add-tag, remove, clear and workspace-override mutations, and
    syncs only when the edited scenario is the current paired foreground
    workspace.
- `POOL-18` pins the no-write read path and the edit-event trigger.

## Consequences

- Resolving the 副音 queue, locating a file in it, sliding its window and
  persisting its position are pure with respect to `scenario_sources`.
- A foreground source edit still reaches the mirror without waiting for a
  restart; edits to a saved scenario or to 副音's own rows are not mirror
  events.
- ADR 0033's modes and row contract stand; only its read-path trigger is
  superseded by this record.
- Tests that exercise a queue resolve must stage the sync with the explicit
  helper (or one of the event hooks) instead of relying on the old side effect.

## Rejected alternatives

- Syncing from `BgQueueSyncObserver` or a timer: still a hidden side effect and
  it would write after the first page was already read.
- Hooking only the Sources page buttons: drag/drop append, browse add, manual
  override and workspace load all edit source rows through the store.
- Keeping the check in resolve and only skipping writes when equal: the read
  path would still hold sync authority and could signal on the next mismatch.
