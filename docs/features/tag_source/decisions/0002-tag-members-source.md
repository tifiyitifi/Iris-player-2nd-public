# 0002 - Tag members are a scenario source with per-storage expansion

- Status: accepted

## Context

A scenario can already reference folders and files. A tag is a meaningful source
of media, but its membership lives in `tag_play` and spans storages. The
resolver's source-provider contract is single-storage, and the persisted queue
index is built per storage.

## Decision

Add `ScenarioSourceKind.tagMembers`. A persisted row carries `tag_id` (local
cache) and `tag_uuid` (portable identity), with empty `storage_id`/`path` and
`recursive = true`.

At segment build time the resolver expands one tag row into one segment per
storage that currently holds active members. Each segment is resolved by
`TagMembersSourceProvider`, which enumerates the tag's active members for that
storage and sorts them with the scenario comparator. Synthetic rows keep the
parent source id, so origins still point at the real source.

Tag identity is its uuid. `video_tags.membership_revision` is bumped inside every
membership write (add/remove/retention sweep) and mixed into
`definitionSignatureWithStorages`, together with the member storages.

## Consequences

- Two partial unique indexes replace the old table-level path unique.
- A membership edit invalidates the persisted generation on every window.
- Import resolves by uuid; pre-v49 `tag` rows stay dropped.
- The tag's own added-at order remains a browser concern; scenario sorting still
  orders the resulting queue.
