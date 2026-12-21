# 0003 - A tag source's uuid is authoritative on import

- Status: accepted

## Context

A `tagMembers` scenario source references a tag by `tag_uuid` (portable) and
`tag_id` (local cache). On import the tag section runs first, so a tag from the
same export normally exists by uuid. But local ids are per-database
autoincrements: when the tag section is skipped, or its tag could not be
imported, the exporting database's id number can still name an UNRELATED local
tag. Falling back to it silently binds the source to the wrong tag - the import
looks successful and the queue plays the wrong files.

## Decision

`_resolveImportedTag` treats a non-empty uuid as authoritative: if no local tag
carries it, the source is dropped and counted in the import report. The local
id is consulted only when the export has no uuid at all (a same-database
restore written before the uuid existed).

## Consequences

- A skipped tag section costs its tag sources instead of corrupting them.
- Same-database restores without a uuid keep working through the id.
- The report says a source was skipped, so the loss is visible.
