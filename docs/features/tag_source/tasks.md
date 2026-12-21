# Tag source - tasks

## Done in this change

- Pinned Tags entry in the MediaDb list, excluded from selection and sorting.
- Two-level tag browser: tags -> active members, default tag-added descending,
  asc/desc + ordinary media sorts, paging, vanished-member skipping.
- Whole-tag play from a tapped member, tapped file first.
- `tagMembers` scenario source with per-storage expansion, provider cache keyed
  by membership revision, tag-aware placeholder and signature invalidation.
- v56 migration: tag uuid/revision, source tag columns, table recreation and two
  partial unique indexes.
- Tag delete cascades scenario sources; import/export resolves by uuid; legacy
  pre-v49 `tag` rows stay dropped.
- Add-tag-as-source action in the scenario browse page; tag sources are skipped
  by the search bridge.

## Open work

- The tag lib page loads and sorts EVERY member of a tag on each page request;
  a tag with very many members pays O(n log n) per page. A revision-keyed
  in-memory cache would make paging cheap.
- The MediaDb entry's tag count is fetched once on mount; it does not refresh
  while the page stays open.
- Tag-aware scenario search: the three search bridges currently skip
  `tagMembers` sources.
- Multi-select/bulk actions inside the tag library (`supportsSelection` is
  false).
- Tag-source icon/label polish in the manage page (currently a plain title).
- Reusing the tag library browser as the scenario source picker (this version
  uses a compact dialog with the same tag order).
- Origin attribution for tag content: the derived queue index stores only the
  media node id, so `ScenarioResolver._originsForRow` could not match a
  `tagMembers` source (its parent row stores `storageId = path = ''`).
  Resolved by the membership reverse lookup (decision 0012, `TAGS-28`), but
  the INDEXED reconstruction path still has no executable test - it needs a
  persisted queue build, so `TAGS-28` carries `-:` until one exists.

## Accepted gaps

- The scenario's own sort orders a tag source; the tag's tag-added order is a
  browser concern. A user who wants a stable tag-added queue should keep the
  scenario sort on name or use the tag view feature.
- A tag source whose membership is empty resolves to one grey placeholder.
