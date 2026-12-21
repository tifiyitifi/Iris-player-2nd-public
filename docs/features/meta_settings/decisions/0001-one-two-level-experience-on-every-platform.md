# 0001 - One two-level settings experience on every platform

- Status: accepted
- Date: 2026-12-21

## Context

The metadata settings page rendered Play and General as one flat, lazily built
list with decorative group headers. Play alone carries about 86 rows before
platform filtering, so a phone user scrolls past dozens of rarely changed rows
(center-zone actions, hover policy, isolation percentages) to reach a common
one. The groups already exist in the data (`groupHeaderKey` + `sortOrder`);
only the rendering ignored them.

Two cheaper shapes were considered first: collapsing groups in place, and
using the width breakpoint to switch between a phone two-level view and the
desktop flat list.

## Decision

Every platform renders the same two-level master/detail: a group index per
settings tab, then that group's rows behind a back affordance. The layout is
single-column at every width; a wide desktop popup shows the same index, not a
second pane.

Width is not the discriminator. The settings popup's width is derived from the
window (`screenWidth/3` or `/2` capped), so a narrow desktop window or a
landscape phone would flip the layout under the user while nothing about the
task changed.

## Consequences

- The phone and the desktop exercise one code path; a fix applies to both.
- PopScope owns the back step (detail -> index -> popup), including Esc, which
  the popup route now routes through `maybePop`.
- A future desktop two-pane view is additive (a wide-only variant), not a
  rewrite.

## Rejected

- Collapsible headers only - the first level would still be every group plus
  every row, and a phone still scrolls the whole catalog.
- Width-based phone/desktop split - the popup width flips with window size and
  device orientation, not with the user's intent.
- Desktop two-pane in the first version - scope; the single-column
  master/detail is the experience being unified first.
