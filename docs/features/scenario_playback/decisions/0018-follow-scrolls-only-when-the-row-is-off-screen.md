# 0018 - Following a playing row scrolls only when the row is off screen

- Date: 2026-12-15
- Status: accepted
- Private history: working tree (2026-12-15)
- Superseded by: none

## Context

The right-side playlist dock is mounted for the whole session and follows the
playing item: when the current-item token changes, the queue page resolves the
row and centers it with `jumpTo(alignment: 0.5)`. Even when the queue is short
and the next/previous row is already fully visible, that unconditional jump
re-anchors the list and reads as a flash. The user expectation is to highlight
the visible row in place; only a row outside the viewport (or on another page)
needs the viewport to move.

The data source also announces a re-group through the follow token: an
in-place refresh bumps a generation when the loaded row representing the SAME
playing item changes (a VM merge appears/disappears). The baseline row key was
only refreshed on a fetch, so the first content refresh after a plain item
switch compared the new item's row with the previous item's row and
wrongly bumped the generation, causing a second follow jump for one switch.

## Decision

- The follow-on-switch path asks `_goToCurrent` to skip centering when the row
  is on the current page and the item-positions listener reports it fully
  inside the viewport (`itemLeadingEdge >= 0`, `itemTrailingEdge <= 1`).
  Partial rows, off-screen rows and page changes keep the existing centered
  `jumpTo`.
- Initial mount and the explicit "Go to current" button keep centering
  unconditionally: those are explicit locate requests, not switch follows.
- The visibility check runs in the post-frame callback after the frame has
  settled the page; a page change never consults the previous page's
  positions.
- The follow-row baseline also records the playing identity. A refresh after a
  real item switch reseeds that baseline without bumping the re-group
  generation; the generation only moves when the identity is unchanged and the
  loaded row identity changes.

## Consequences

- Next/previous while the target row is fully visible only moves the highlight;
  the dock no longer flashes.
- Off-screen and cross-page switches still center the playing row.
- One item switch produces at most one follow locate; a later duration-backfill
  refresh no longer re-announces a normal switch.
- A partially clipped row still centers, which can move the list; this is the
  conservative boundary of "already visible".

## Rejected alternatives

- Checking visibility inside `_centerCurrent` for every caller: that would stop
  the initial open and the explicit locate button from centering a visible row.
- Trusting `itemPositionsListener` across a page fetch: the listener can still
  report the previous page's rows until the new page lays out.
- Removing the follow-on-switch behavior entirely: off-screen rows would stop
  being brought into view.
