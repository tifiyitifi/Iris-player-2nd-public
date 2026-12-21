# 0051 - A projected dial previews every live tick

- Status: accepted
- Date: 2026-12-18

## Context

The parked projection (0031/0032) replaces a slider's DISPLAYED axis and its
one-shot commit. The linear slider and the circle slider route both the live
ticks and the release through the projection (`projected?.seek` /
`projected?.finishSeek`). The ring dial was wired for the display and the
release only: its throttled live tick still called the surrounding
`MediaPlayer`, which while parked is the FOREGROUND player, with a value
computed on the 副音 file's axis. Dragging the dial therefore seeked the video
to a position taken from another file's timeline (and could run it into EOF),
while the release committed a different landing to the projection.

The dial's random corner and its "media unknown" gate read the foreground
clock for the same reason.

## Decision

While the projection is shown, the dial treats it as the whole axis:

- the throttled live tick goes through `projected.seek` (preview only);
- a cancelled drag calls `projected.cancelSeek()`, so an uncommitted preview
  never keeps owning the thumb;
- random jump and the media-unknown / random-ready gates use the projected
  duration and position, not the player's;
- `rawDuration` (zero means unknown) stays separate from the non-zero
  geometry fallback, so an unknown duration is never mistaken for a 1 ms
  media.

The pause/play around the drag keeps its existing behaviour (the same as the
other sliders): the release re-pins the pair and the transport resumes.

## Consequences

- A parked drag can no longer move the foreground playback position.
- The dial shows and commits the same axis.
- The foreground clock is still used when no projection is shown (the pair is
  audible or the controls address the 副音 engine).
