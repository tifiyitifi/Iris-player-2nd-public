# 0035 - Pip and split are real layouts

- Date: 2026-12-13
- Status: accepted
- Private history: working tree (2026-12-13)
- Superseded by: none

## Context

`BgVideoLayout` was born with three values but only `fullscreen` rendered: the
`pip` / `split` choices were persisted placeholders, the settings page still
offered them ("coming soon"), and the surface ignored the field. That violates
the project rule that unavailable functionality is never shown.

The product decision (2026-12-13) is to implement both: picture-in-picture
with a position and a size, and a split with an orientation and per-pane
shares - foreground 70% / Sub Audio 30% as the default.

## Decision

- `resolveBgSurfaceLayout` (`services/bg_surface_layout.dart`) is the single
  geometry authority. Its `fullscreen` branch returns the historical
  foreground rect and fit UNCHANGED, so the old layout is the regression
  baseline.
- **pip** is a window of `bgPipSizePercent` (clamped 15-50, default 30) of the
  area per axis, anchored in a 3x3 cell (`BgPipAnchor`, default bottom-right)
  with an inset clamped to 8-24 px.
- **split** divides the usable axis (`area - 2 px gap`) into the foreground
  share `bgSplitPrimaryPercent` (clamped 30-80, default 70) and the Sub Audio
  remainder, along `BgSplitAxis` (default horizontal: foreground left).
- pip/split are visible on `showBgVideo && bgPairInEffect`; `fullscreen` keeps
  the display-target rule (`bgOwnsDisplay`). The control-bar row follows: in
  fullscreen it flips the shown picture, in pip/split it is show/hide.
- Degradation keeps one picture, never a black window: no Sub Audio picture
  means the foreground keeps the area; no foreground picture (an audio cover)
  or a tiny area (< 120 px shortest side) gives the Sub Audio picture the whole
  area.
- The sub-option rows are gated on the layout (`DefVisibility.registerKey`),
  so a pip row never shows under split.

## Consequences

- The surface widget becomes a dumb positioned renderer: the player resolves
  the rect, the widget only paints it (and an opaque plate under pip/split).
- The four new options are ordinary shared-KV fields of the background state;
  `normalizeLoaded` clamps them like every other persisted preference.
- `settings_section_order_test` pins the new row order, and the background
  playback rule register gains the LAY rows.

## Rejected alternatives

- Two windows / a second route: the surface is a child of the player Stack and
  the product asked for in-player layouts.
- Auto-enabling `showBgVideo` when a layout is selected: the picture toggle
  stays explicit, exactly as in fullscreen.
- Independent per-pane percents: two numbers can disagree (sum != 100) and
  leave an undefined gap; one primary share plus a remainder always tiles.
