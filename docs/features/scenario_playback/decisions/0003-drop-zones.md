# 0003 - Drop zones: 35% vertical append strip, 35/30/35 horizontal bands

Status: accepted

## Context

The desktop drop target split only vertically: the top strip appended, the rest
overrode and played. Users wanted the append strip itself to choose the end of
the queue.

## Decision

The vertical split keeps the configurable `playback.dropAppendPercent` share
(default changed from 30 to 35). Inside that strip the width is split into three
bands:

- left 35%: switch to the custom order and pin the dropped files/folders to the
  head;
- middle 30%: keep the current order and merge the batch normally;
- right 35%: switch to the custom order and pin the batch to the tail.

Below the strip the drop still overrides and plays. An unknown width or height
degrades to override (the safe "play" action). The overlay paints the three
labels so the choice is visible before the drop.

The menu "Add to queue" paths (search / media library / storage browser) have no
horizontal position: in a scenario already in the custom order they append to
the tail; otherwise they keep the current merge behaviour.

## Alternatives rejected

- 50/50 split: the middle "merge in the current order" action had no home.
- A separate mode switch before every drop: the drop position already expresses
  the intent, and a left/right drop must not silently do nothing.
- Applying the head/tail pin outside the custom order: placements are only
  meaningful when the queue has a head/middle/tail shape.
