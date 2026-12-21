# 0054 - A Sub Audio browse file row plays on the Sub Audio runtime

- Status: accepted
- Date: 2026-12-19
- Extends: 0034, 0036

## Context

A browse surface closed `setAsActiveForeground` for the 副音 target and returned
before `_playBrowseMedia`, so a FILE row tap did nothing at all - silently.
`_playBrowseMedia` already had a 副音 branch (`playBgResolvedItem`), but it was
unreachable.

## Decision

A file row on a 副音 browse resolves in the addressed scenario and lands
through `playBgResolvedItem`, exactly like the queue and preview surfaces. The
capability check still gates every other target.

## Consequences

- A 副音 file row either plays on the 副音 runtime or explains why it cannot.
- The foreground workspace is never retargeted from that surface.
