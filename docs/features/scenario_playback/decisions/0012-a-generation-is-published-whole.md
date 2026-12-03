# 0012 - A generation is published whole, or not at all

Status: accepted

## Context

A persisted scenario generation is two rows: the blob in `scenario_shared_index`
and the build-meta row in `scenario_queue_builds` that every read resolves
through (`currentBuildId` = `MAX(build_id)` for the scenario). `buildQueueIndex`
wrote the meta row inside a transaction and the blob AFTER it, outside that
transaction:

```dart
await dao.transaction(() async { buildId = ...; await dao.writeBuildMeta(...); });
await dao.evictOtherBuilds(scenarioId, buildId);
if (blobs != null) await _writeSharedIndex(buildId, blobs);  // swallowed errors
```

Three states followed from that ordering, and a real-machine run hit the first
two:

- **A read during the build.** `currentBuildId` already named the new build, the
  blob did not exist yet, so the page read logged
  `shared index absent for build=… (the build refused it, or the generation was
  evicted)` and served the legacy walk. A refresh burst (an append followed by
  the in-place queue re-fetch) hit the window twice for the same build id.
- **A failed blob write.** `_writeSharedIndex` logged `shared index write failed`
  and swallowed the error, so the meta row survived pointing at nothing — every
  read walked, with no refusal line to explain it, until the next rebuild.
- **A crash or a kill between the two writes.** The same meta-without-blob state,
  now permanent.

None of these produced a wrong queue — the walk is correct — but they silently
removed the O(total)-per-page cost the index exists to avoid, which is exactly the
symptom a very large queue cannot afford. The plan assumed a custom block blob was
never persisted; a reproduction on a copy of the live database showed the custom
build is fine (a `BlocksBaseOrder` kind-2 blob, 9 blocks, 163/163 rows identical to
the walk). The missing blob was the publication order, not the codec.

## Decision

A generation is published in ONE transaction, and the meta row is never visible
without its blob:

```
transaction:
  build_id = nextBuildId()
  write blob(build_id)          // throws on failure
  write meta(scenario_id, build_id)
  evict the previous generations of this scenario
```

- The blob comes FIRST, so the row a reader resolves already has something to
  read.
- Drift joins every statement executed inside the transaction's zone, so the
  blob insert rolls back with the meta insert.
- `_writeSharedIndex` no longer swallows errors: a failed write rolls the whole
  publication back, and `buildQueueIndex` then drops the scenario's generation
  and its stored signature and returns 0, which every read treats as "no index".
- A build that has nothing to publish (the walk is not representable, or the
  shared tables are not wired) publishes NOTHING — no blob, no meta row, and a
  dropped stale generation — instead of a meta row with an absent blob.
- `_dropGeneration` also sweeps generations no live build owns, so the dropped
  blob does not linger.

## Consequences

- A reader either resolves a generation it can serve or resolves nothing: the
  `shared index absent` line now means what it says (a generation was evicted or
  never built), not "the build is still running".
- Concurrent builds for one scenario are serialized by the transaction and each
  publishes a complete generation; the surviving one is always readable, and the
  GC can never collect a blob that its meta row already protects.
- A refused build now returns 0 instead of a meta-only build id. The store caches
  that zero answer per signature, so a scenario the representation cannot express
  is not re-walked on every page read.
- The custom order's block shape (decision 0011) is unaffected; only WHEN the two
  rows become visible changed.

## Alternatives rejected

- **Keep the meta write first and make readers retry on a missing blob.** Hides
  the window instead of closing it, and a failed write still leaves the broken
  state behind.
- **Write the blob after the meta row but inside the same transaction.** Atomic,
  but the row a concurrent reader resolves would still commit before the blob is
  written if the blob write failed mid-transaction... in fact Drift would roll
  back, so this is equivalent. Blob-first is kept because it matches the reader's
  direction: the row must never exist before the thing it points at.
- **Drop the meta row and keep only the blob, deriving the current generation
  from the blob's `built_at`.** The meta row carries `base_count` and is the GC's
  ownership record; one more table scan per page read would replace a primary-key
  probe.
