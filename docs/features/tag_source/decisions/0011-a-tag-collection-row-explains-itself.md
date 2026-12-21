# 0011 - A tag collection row explains itself

- Status: accepted
- Date: 2026-12-19

## Context

In the scenario sources manager a tag source row carries `storageId = ''` and
no path. Tapping it opened Layer-2 browse on an empty storage, and selecting it
for "Play selected items" built a folder spec with an empty storage and path -
both dead ends with no feedback.

## Decision

A tag collection row is not a folder: a tap explains where its members live
(the tag library) instead of browsing, and the play-selected action is
disabled for it (the play-selected builder also skips it defensively). Removing
the row stays available through the ordinary remove action.

## Consequences

- No empty browse page and no empty queue source can come from that row.
- A mixed selection containing a tag row disables play-selected with no
  partial action; the user removes the tag row or plays it from the tag view.
