# 0002 - Group membership is decided before visibility filtering

- Status: accepted
- Date: 2026-12-21

## Context

The flat list assigned a row to the most recent group header *above it* in the
already filtered list, because hidden rows were simply skipped while
rendering. That is invisible while every group renders together, but a
two-level index turns the assignment into a label the user reads.

Concrete failure: `screenshot.mobileDir` (sortOrder 103) has no leader of its
own. On Android the desktop-tools leader above it is filtered out by platform,
so the nearest *visible* leader is Sub Audio's (sortOrder 63) and the
screenshot row would be filed under "Sub Audio Playback".

## Decision

Membership is computed on the full merged catalog: walk the ordered defs of a
section and attach each row to the most recent `groupHeaderKey`. Only
afterwards are members filtered by platform and `DefVisibility`. A group whose
visible members are empty is not rendered; a group whose leader is hidden
keeps its label as long as one member is visible.

The fallback group for rows before any leader exists for safety only; a
register test forbids the catalog from starting ungrouped.

## Consequences

- Hiding a leader never relabels or reorders the rows below it.
- Counts on the index are the filtered member counts, so they change with the
  layout/feature gates exactly like the detail does.
- A new contribution must place its rows after its own leader; the order test
  keeps blocks contiguous.

## Rejected

- Assigning by the nearest visible leader - the Android screenshot row lands
  under Sub Audio.
- Giving every row its own group header - violates the one-leader-per-group
  invariant and makes the index as long as the list.
