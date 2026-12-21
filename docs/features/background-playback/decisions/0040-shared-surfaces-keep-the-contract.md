# 0040 - Shared surfaces keep the instance's contract

- Date: 2026-12-14
- Status: accepted
- Private history: working tree (2026-12-14)
- Superseded by: none

## Context

Four small regressions shared one shape: a surface shared by both playback
instances (or by the settings renderer) quietly stopped honouring a contract the
instance depends on.

1. The Sub Audio feed calls `replaceQueue` with a one-row window. Its contract
   pauses when the playing file leaves the pool, so a fed entry opened PAUSED
   even when the caller asked for autoplay.
2. The settings section list was built as a `const` child of the page, so a
   `DefVisibility` gate that reads a store (the pip/split rows) was never
   re-evaluated when the store changed; the row only appeared after reopening
   the page.
3. In pip/split the Sub Audio surface painted its opaque plate whenever it had a
   rect, including while it had no picture at all (an open in flight, a backend
   swap) - a black hole over the video for the whole switch.
4. The alignment pin re-derived its queue index with a media-key lookup. Two
   occurrences of one file share that key, and `DuplicatePolicy.allowDuplicate`
   is the default, so a seek issued from the second occurrence was re-pinned to
   the first one's prefix.

## Decision

- `replaceQueue` takes an explicit `autoplayOverride`; `PlaybackFeed.feed`
  forwards the caller's autoplay so the sink's transport decision wins over the
  one-row window heuristic.
- The settings section list subscribes to the gate inputs it consults (it is a
  `HookWidget` now, not a `const` `StatelessWidget` child), so any gate source
  rebuilds it.
- The Sub Audio surface paints its plate only when it has a picture to paint;
  the degradation always leaves one visible picture (ADR 0035).
- `resolveAlignAnchorIndex` accepts the recorded anchor index and prefers it
  while the key still sits there; the key lookup is only the fallback.
