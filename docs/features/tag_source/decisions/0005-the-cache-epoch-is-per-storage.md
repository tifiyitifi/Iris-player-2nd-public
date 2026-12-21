# 0005 - The cache epoch is the touched storage's revision

- Status: accepted

## Context

0004 keyed the tag-member cache on `media_content_revision`. Every real media
mutation path passes its storage scope to
`PlaybackScenarioStore.bumpSourceScanRevision`, which increments only
`media_rev:scope:<id>` for the touched storages; the global counter does not
move. After a scoped rescan the cache key was therefore unchanged, and
TAGS-19's promise held only in tests that injected the epoch directly.

## Decision

- `TagMembersSourceProvider.cacheEpoch` receives the source's `storageId`,
  and the runtime wires it to the per-storage revision
  (`PlaybackScenarioStore._mediaScopeRevision`).
- The cache key stays per `(tagId, storageId)`: a per-storage epoch is the
  exact owner of that entry.
- An unattributed change (no storage scope) bumps the global revision, which
  the scenario generation signature already reads; the tag cache is
  additionally covered by the membership revision and the scoped type set.

## Consequences

- A rescan of one storage invalidates the tag-member cache for the sources in
  that storage, and no other.
- The wiring, not a test-injected value, is what the register now checks: the
  provider test asserts the storage id reaches the epoch callback.

## Rejected alternatives

- Bumping the global revision on every scoped scan as well: it would rebuild
  every scenario generation for a one-storage change, which the scoped
  revisions exist to avoid.
- Folding the storage revision into the provider's key as a string: the
  callback already receives the storage, so the provider stays a pure cache.
