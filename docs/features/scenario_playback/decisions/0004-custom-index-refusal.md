# 0004 - The custom order refuses the persisted derived index

Status: accepted

## Context

The persisted queue index stores a scenario's base order as a monotonic
interleave of per-storage shared orders (`SingleBaseOrder` / `MultiBaseOrder`).
The custom order pins arbitrary batches to the head and tail, which breaks that
monotonicity. Encoding the pinned blocks as fake ranks would make the reader
serve a different sequence than the walk.

## Decision

`ScenarioResolver.buildQueueIndex` returns 0 immediately when the scenario order
is custom. Every page read falls back to the legacy walk, which materializes the
accepted stream once and is cached in memory by `_cacheKey`. `ensureQueueIndex`
caches the zero answer for an unchanged signature, so a custom queue does not
re-walk on every page.

`definitionSignatureWithStorages` mixes the custom flag, so switching out of
custom invalidates the signature and lets the next read build the index again.

## Consequences

- A very large custom queue pays the first full walk when it is first paged.
- `indexedTotalCount` / `resolveItemAtIndex` report "unavailable" and the
  provider falls back to `resolvePage`, exactly like other unindexable queues.

## Alternatives rejected

- Extending the index format with pinned head/tail overlays: changes the on-disk
  format, the reader and the golden tests for a mode whose queue is usually
  small (a dropped batch).
- Silently reordering the custom queue into the base order for the index: would
  make the persisted generation disagree with the walk.

## Superseded by

Superseded by: 0011 - the custom order is stored as a sequence of append blocks,
so the index no longer refuses it. The reasoning below still records why the one
global merge shape could not express the custom order.
