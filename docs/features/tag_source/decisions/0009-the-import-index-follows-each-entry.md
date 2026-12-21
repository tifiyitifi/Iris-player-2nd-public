# 0009 - The import index follows each entry

- Status: accepted
- Date: 2026-12-18

## Context

A tag import builds its name and uuid lookup maps ONCE from the rows that
exist before the loop, then applies each payload entry. An entry can rename a
row (an overwrite by uuid writes the exported definition onto that row) or
change its identity (an explicit adopt). Later entries then matched the STALE
name: a pre-uuid entry carrying the old name was treated as the same tag and
overwrote the row the previous entry had just renamed, silently discarding
that rename. The uuid map had the same staleness.

## Decision

After each entry the import refreshes both indexes from the STORED row
(re-read by id), removing every old name/uuid entry that pointed at it. The
payload therefore behaves exactly like its entries applied one after another.

## Consequences

- One payload cannot clobber its own earlier rename through a stale name.
- Tag names stay non-unique: a later pre-uuid entry may still create a second
  row with a name another row holds, which is valid (the uuid is identity).
- One extra read per imported tag - imports are not a hot path.
