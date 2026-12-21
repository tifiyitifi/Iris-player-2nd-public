# 0024 - Secondary seeks and steps ride the foreground's path

- Date: 2026-12-10
- Status: accepted
- Private history: working tree (2026-12-10)
- Superseded by: none

## Context

The secondary engine was built as a correct second runtime, but its seek path
never got the tuning the foreground hook had accumulated:

- media_kit pins `hr-seek-framedrop=no` and a 32MiB demuxer cache. The
  foreground re-asserts `hr-seek=yes`, `hr-seek-framedrop=yes` and the user's
  cache preset; the 副音 engine kept the defaults, so a precise seek decoded
  every frame to the target and a rewind re-demuxed.
- The foreground's ←/→ is mpv's native RELATIVE keyframe seek
  (`seek <delta> relative+keyframes`), coalesced by mpv itself. The secondary
  engine mapped every step to an ABSOLUTE precise seek of a hard-coded 5 s.
- The frame-step button read the retargeted player, so on 副音 it jumped 5 s
  instead of stepping one frame.
- The fg↔bg transport mirror is state-driven with the control target as
  master. A queue move or frame step that paused 副音 was therefore copied onto
  the video as if the user had pressed pause.
- A manual track switch re-ran the automatic duration rule, even though the
  user had asked for a different track at the current moment.

## Decision

- One pure property map (`mpvSeekTuningProperties`) feeds both engines'
  `applyMpvSeekTuning`; the secondary engine re-applies it when the cache
  preset changes.
- The secondary engine's `forward`/`backward` use the shared native relative
  keyframe step (with `StepIntent` for the fvp fallback).
- Frame step on 副音 mirrors the foreground: pause, then `frame-step` /
  `frame-back-step` (fvp: one frame). A non-video file is a no-op. It never
  pauses the video.
- `BgTransportHold` latches "this pause belongs to a step/frame step" and the
  mirror skips it. An explicit user transport command clears the latch.
- A manual queue move anchors 副音 00:00 at the current foreground moment
  (`resolveOpenAlignAnchor(manual: true)`); the first activation keeps the
  automatic rule.
- The queue panel marks the mapped file (mapped > engine > natural), reuses the
  foreground data source's fetch-generation guard, and re-resolves instead of
  silently dropping a refused row tap.

## Consequences

- Stepping and seeking 副音 costs the same class of work as the foreground:
  one keyframe decode, no full-precision frame walk, no re-demux on rewind.
- `rules.md` gains ENG-5, GATE-12, GATE-13, POOL-9 and MAP-6.
- A queue move no longer changes the video's transport.
- The 5-second constant disappears from the secondary engine.

## Rejected alternatives

- Serializing every `open` in the engine. It broke the documented
  supersession of a slow open (the fvp generation tests stage exactly that)
  and delayed a gate press behind a queue persistence. Generation gating
  stays; the native-open race is handled where it can be observed.
- Giving the secondary engine its own step semantics (5 s, exact). Two
  meanings for one button is the drift this ADR removes.
- Letting the mirror keep its state-driven master semantics for step-induced
  pauses. The user asked for another track, not for the video to pause.
