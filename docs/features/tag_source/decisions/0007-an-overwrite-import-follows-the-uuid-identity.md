# 0007 - An overwrite import follows the uuid identity

- Status: accepted
- Date: 2026-12-18
- Extends: 0003, 0006

## Context

0003 made the uuid the authoritative identity of a tag on import and 0006 made
an APPEND import resolve to the existing uuid row instead of creating a second
row with the same identity. The OVERWRITE path still matched by NAME first:
when the imported tag's name belonged to local row A while its uuid belonged
to row C, A was updated with C's uuid. Two rows then shared one identity, and
the scenario coder's uuid lookup (which row is the tag source?) became
ambiguous - an imported scenario could bind to the wrong tag.

## Decision

An overwrite import that carries a uuid already known locally updates THAT
uuid row with the exported definition. Matching by name remains only for
payloads without a uuid (a pre-uuid export), and such an overwrite keeps the
local row's identity (the uuid is never copied onto a row that does not own
it).

## Consequences

- One uuid always names one row, whichever import mode wrote it.
- A local tag whose name collides with the imported one is left alone; tag
  names are not unique, so two rows may share a display name.
- A pre-uuid export still overwrites by name, preserving the local uuid.
