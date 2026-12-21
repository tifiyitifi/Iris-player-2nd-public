# 0032 - The parked projection is slider-local

- Date: 2026-12-11
- Status: accepted
- Private history: working tree (2026-12-11)
- Superseded by: none

## Context

ADR 0031 had the parked projection published through the shared
`MediaPlayer` override (`BackgroundTargetMediaScope`). That override wraps the
whole controls subtree AND the gesture layer, so while the pair was parked it
handed every consumer a view whose `seek` only previews and whose capability
stubs are the engine's base class. Three regressions followed:

- gesture seeks (double-tap, swipe) silently did nothing - they call
  `player.seek`, which only moved the preview;
- the More menu's jump-to-time dialog seeks the player it is handed - same
  no-op;
- the subtitle / audio-track / sync menus disappeared, because the projected
  view reports no track-selection capability while the user is watching the
  foreground.

The projection only ever meant to describe the PROGRESS AXIS.

## Decision

- `BackgroundTargetMediaScope` publishes the engine view only while the pair
  is the TRANSPORT target (`bgTransportTarget`) - its pre-projection meaning.
- The parked projection is consumed slider-locally by
  `useBgProjectedSliderView`: it returns the projected position, duration,
  buffer, a preview-only `seek` and the one-shot `finishSeek`, or null when the
  player's own view applies. Each progress surface (the linear slider, the
  circle slider, the phone ring dial) merges it into its own build.
- Everything else in the bar - gestures, the jump dialog, the menus,
  transport, capability flags - keeps the surrounding (foreground) view.
- A projected release always commits through the one-shot, never through the
  preview `seek`, even when the release is not at the end.

## Consequences

- Dragging the projected bar previews and commits once; double-tap/swipe and
  the jump dialog keep driving the video; the track menus stay available.
- The projection's preview state is per progress surface, not per controls
  subtree.
- `MediaPlayer.withTransportFrom` / `withPosition` are gone: the slider merges
  the projected fields itself.

## Rejected alternatives

- Keep the shared override and special-case `seek` by scrub state: the gesture
  layer would still project, and a non-drag seek would commit to the parked
  engine from a gesture meant for the video.
- Delegate the capability getters to the foreground through a forwarding
  subclass: it would show the video's menus while the bar claims to target
  副音, and the seek ambiguity above would remain.
