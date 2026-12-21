# 0006 - An appended import resolves to the existing uuid

- Status: accepted

## Context

`TagPlayCoder`'s append mode kept the existing tag and, when the imported
name was taken, created a renamed copy (`Favorites (1)`) that carried the
SAME portable uuid. `ScenarioCoder` resolves a tag source by uuid alone
(0003), scanning `video_tags` in `createdAt` order, so it returned the older
row: an imported scenario could play the pre-existing tag's members. Two rows
also shared one identity, which `sourceIdentityKey` (`tag:<uuid>`) treats as
the same source.

## Decision

An import that finds an existing tag with the imported uuid reuses that row:
append merges the imported members into it and keeps the local row's own
metadata (name, retention, resume window). The uuid remains the identity; no
mapping between coders is needed.

## Consequences

- One portable identity maps to one row, so the scenario coder's uuid lookup
  is unambiguous.
- Append mode may merge into an existing tag instead of creating a renamed
  copy when the export is the same tag; that is the identity the export
  declares.
- Within one payload, later entries of a duplicated uuid resolve to the row
  the earlier entry created.

## Rejected alternatives

- Minting a new uuid for the renamed copy and passing a mapping to the
  scenario coder: the coders are independent singletons and would need shared
  per-import state for a fact the uuid already expresses.
- Resolving by name as a tiebreaker: names are not identity (renames, the
  append suffix).
