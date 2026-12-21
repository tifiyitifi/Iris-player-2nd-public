# Tag source - design

## Two surfaces, one membership store

Tag membership remains only in `video_tags` / `video_tag_members`. Nothing in
this feature copies member rows.

### Browser

`TagLibLoader` is a pure, injected pipeline:

- level 1: `TagPlayRepository.tags()` + `memberCountsByTag()` +
  `tagPlayDisplayOrder(tags, pinnedTagIds)`;
- level 2: `TagPlayRepository.activeMembersOf(tagId)` -> canonical media keys ->
  `MediaNodeRepository.nodesByMediaKeys()` -> filter playable/present -> sort ->
  page.

The data source is a normal `PaginatedBrowserDataSource`, so the page inherits
the shared browser's paging, breadcrumbs, back/home and tile rendering. The
only additions are the tag icon at level 1 and the tag-added sort at level 2.

Playing a file builds explicit `FileItem`s in the visible order, with the tapped
file first (the explicit-item API starts the first file). Membership is not
rewritten.

### Scenario source

`scenario_sources` gains `tag_id` and `tag_uuid`. A tag source stores
`storage_id = path = ''`, `recursive = true`, `kind = tagMembers`.

`TagMembersSourceProvider` receives the already-expanded per-storage source and
resolves:

1. membership revision (cheap, from `video_tags.membership_revision`);
2. the media-content epoch (a rescan bumps it) and the scoped media types;
3. cached active member node ids for `(tagId, storageId)` when revision,
   epoch and scope all match;
4. filter present playable files, sort with `ScenarioOrderComparator`.

`ScenarioResolver._buildSegments` expands one persisted tag row into one
`_SourceSegment` per storage returned by `tagMemberStorages`. Synthetic rows keep
the parent id, so `OriginReference` still points at the real source. When no
storage has members, one placeholder segment is emitted.

`definitionSignatureWithStorages` mixes `tagId`, `tagUuid` and the membership
revision, and adds the tag's member storages to its `storages` set. That is what
lets the persisted shared-order index see the real storages and rebuild after a
membership edit.

## Schema (v56)

- `video_tags.uuid` - portable identity; backfilled for existing rows.
- `video_tags.membership_revision` - monotonic counter bumped in the same
  transaction as add/remove/sweep.
- `scenario_sources.tag_id` / `tag_uuid`.
- `scenario_sources` is recreated without the legacy
  `UNIQUE(scenario_id, storage_id, path)`; two partial unique indexes replace
  it:
  - path rows: `(scenario_id, storage_id, path) WHERE tag_id IS NULL`;
  - tag rows: `(scenario_id, tag_id) WHERE tag_id IS NOT NULL`.

## Invariants

- A tag is identified across databases by `uuid`, never by its local id or name.
- A scenario generation is invalid when the tag membership revision changes.
- A tag source never duplicates membership data.
- The tag library is scenario-independent browsing; the player's tag view is a
  different feature and is not invoked here.
