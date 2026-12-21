# 0016 - A tag is a scenario source resolved per storage

- Status: accepted

## Context

Tags are already a view over a scenario (`TagViewResolver`). A scenario also
needs to reference a whole tag as a source of media. The source-provider
contract and the persisted shared-order index are single-storage, while a tag can
span storages and its membership lives in `tag_play`.

## Decision

Add `ScenarioSourceKind.tagMembers`. A persisted tag source carries the local
`tag_id` and the portable `tag_uuid`, with empty storage/path. At segment-build
time the resolver expands the row into one single-storage segment per storage
that currently has active members.

`TagMembersSourceProvider` enumerates the tag's active members for that storage
and sorts them with the scenario comparator. Synthetic rows keep the parent
source id so origins still point at the real source.

`video_tags` gains `uuid` and `membership_revision`. The revision is bumped in
the same transaction as every membership write and is mixed into
`definitionSignatureWithStorages` together with the member storages, so a
removal invalidates a persisted generation.

The legacy table-level `UNIQUE(scenario_id, storage_id, path)` is replaced by
two partial unique indexes: path rows by `(scenario_id, storage_id, path)`,
tag rows by `(scenario_id, tag_id)`.

## Consequences

- Import/export resolves a tag source by uuid, never by the local id or name.
- A pre-v49 `tag` source is still dropped; the new kind has a different name and
  identity.
- The tag's own added-at order is a browser concern; scenario sorting still
  orders the queue.
