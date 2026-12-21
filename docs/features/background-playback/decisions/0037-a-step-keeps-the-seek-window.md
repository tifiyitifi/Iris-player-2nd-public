# 0037 - A step keeps the seek window, and an unknown duration is not zero

- Date: 2026-12-14
- Status: accepted
- Private history: working tree (2026-12-14)
- Superseded by: none

## Context

`asMediaPlayer` publishes a file-local seek window (`seekFloorMs` /
`seekCeilingMs`) under 仅当前 + 高同步 and documents that it caps EVERY seek
issued through the view: slider, keyboard, gestures, step buttons.

When the step path moved from an absolute `seek(position ± delta)` to a native
relative keyframe seek (ADR 0024), the window clamp was left behind: the
relative delta bypassed `clampToWindow`. A step could then park the picture
outside the window; the runtime's own guard pauses Sub Audio at the edge, so the
visible symptom was a video that stopped while the audio had moved somewhere
else, plus an OSD landing that disagreed with the picture.

The same helper change made an UNRESOLVED duration dangerous: `stepSeekSentDelta`
bounds the anchor into `[0, duration]`, so with `durationMs == 0` a backward
delta became zero (a no-op on media_kit), and `exactStepTargetMs` clamped any
press to `lastSeekableMs(0) == 0` (a jump to the head on fvp).

## Decision

- `clampStepTargetWithinWindow` / `stepDeltaWithinWindow` are the single pure
  mapping from "step delta" to "windowed landing" (absolute for fvp, signed
  delta for media_kit). Both engine branches clamp through them.
- The bridge passes its window into `stepRelative`; the engine's internal
  `backward` / `forward` stay window-free, matching the documented contract that
  internal seeks bypass the view.
- `durationMs <= 0` is treated as "length unknown", not as "length zero": the
  press falls back to a plain absolute seek so it still moves, exactly as the
  path behaved before the relative-step change.
