# 0026 - The Sub Audio queue is the background scenario's resolved page

- Date: 2026-12-10
- Status: accepted
- Private history: working tree (2026-12-10)
- Superseded by: 0033 (shuffle is persisted on the workspace's own scenario, not applied as a view override)

## Context

ADR 0025 gave the 副音 workspace its own source set, but every 副音 queue
consumer still went through the reserved tag's VIEW (`TagViewResolver`,
`ignoreScenario: true`): the runtime window, the queue panel and the queue-sync
observer. Two descriptions of one list can disagree the moment the workspace
has a folder source, a different sort, or a shuffle the tag view does not
carry, and the tag-view resolve materializes the whole stream just to take one
page from it.

## Decision

- `BackgroundScenarioPool` pages the 副音 workspace through
  `PlaybackScenarioStore.resolvePageFor` — the SAME bounded page read the
  foreground queue uses. `windowAt(i)` reads page `i ~/ size`;
  `window(around:)` anchors a GLOBAL display index.
- `window(aroundFile:)` locates a file by IDENTITY (indexed occurrence
  recovery, `resolveItemByOccurrenceFor`) instead of scanning: a numeric index
  is only valid against the order it was taken in, and a bounded read cannot
  search the stream for a key.
- The 副音 store's local shuffle is an `order` / `shuffleSeed` VIEW override on
  the page read. No scenario row is written, and the override keeps the
  O(pageSize) indexed read: `resolvePageFor` forwards order/seed to
  `resolvePageIndexed` (the stored rows are the base order; the permutation is
  lazy).
- The queue panel data source pages the same stream; its current row is the
  loaded-page match, else the same occurrence recovery.
- The queue-sync observer folds BOTH the coalesced tag-membership signal
  (`BgPoolRevision`, still relevant because the tag is a source) and the
  scenario store's `sourceScanRevision` (`notifyQueueRefetch`, definition
  edits).
- `resolveBackgroundCandidates`, the local Fisher-Yates permutation and
  `renumberVirtualIndexes` are removed.

## Consequences

- One data set for the runtime and the panel; a mirrored foreground source is
  visible in both.
- `POOL-1` and `POOL-2` are superseded; `POOL-11` records the new case.
- `BgQueueWindow` keeps its shape, so the store's step/jump math is unchanged.
- The reserved tag stays a default source (ADR 0025); VM overlay stays off.

## Rejected alternatives

- Keeping the tag view for the panel while the runtime pages the scenario.
  That is the two-data-sets problem this ADR removes.
- Locating `aroundFile` by walking the stream. It materializes the library on
  every order change.
- Persisting the 副音 shuffle into the scenario now. The store's shuffle
  fields retire with the second playback provider; until then the override is
  the zero-write bridge.
