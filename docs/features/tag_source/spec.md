# Tag source - specification (EARS)

## Pinned entry

- When the MediaDb tab is ready, the system shall show a pinned Tags entry above
  the storage libraries.
- The system shall not treat the pinned entry as a library row (no selection,
  rename, delete, sort position or `media_libs` write).
- While tag_play is unavailable, the system shall hide the pinned entry.

## Tag library

- When the user opens the pinned entry, the system shall list tags in the tag
  sheet's display order (pinned tags first).
- The system shall show each tag's active member count.
- When the user opens a tag, the system shall show every active member, with
  retention applied.
- The system shall default the member order to tag-added newest first.
- The system shall allow ascending/descending direction and the ordinary media
  sort fields (name, size, duration, modified).
- The system shall page the member list and omit members whose media node no
  longer exists.
- When the user taps a member file, the system shall play the whole tag's
  ordered member list, starting at the tapped file.
- The tag library shall not invoke the player's tag view (`TagPlayController`),
  bind a scenario, or depend on the "ignore scenario" preference.

## Scenario source

- The system shall let a scenario reference a whole tag as a source of kind
  `tagMembers`.
- The system shall persist the tag's portable uuid and accept the local id as a
  same-database fallback.
- When resolving a `tagMembers` source, the system shall expand it into one
  segment per storage that currently holds active members.
- The system shall resolve those segments with the scenario's own sort, dedup
  and exclude rules, exactly like folder sources.
- When the tag's membership changes, the system shall change the scenario
  definition signature so a persisted queue generation is rebuilt.
- When a tag is deleted, the system shall delete scenario sources that reference
  it.
- When importing a scenario, the system shall resolve a `tagMembers` source by
  the tag uuid; an unresolved tag shall be dropped and reported.
- The system shall keep dropping pre-v49 `tag` sources.
