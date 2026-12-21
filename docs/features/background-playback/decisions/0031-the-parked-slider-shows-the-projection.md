# 0031 - The parked slider shows the projection

- Date: 2026-12-11
- Status: accepted
- Private history: working tree (2026-12-11)
- Superseded by: 0032 (the projected axis and its one-shot commit stand)

## Context

ADR 0030 keeps the shared controls on Sub Audio outside its 作用范围, but the
slider still had nothing to show there: the engine is parked (its clock is not
the video's), and publishing the engine view would display a frozen file the
user is not watching. The user's requirement is explicit: the progress bar
follows the foreground and shows what Sub Audio WOULD play at that moment - the
theoretical projection - and the controls stay usable.

A naive projection slider has three traps. A drag tick would seek the engine
(and persist an occurrence) hundreds of times. A release that only moves the
queue leaves the offset untouched, and since the projection is a pure function
of (foreground moment, offset), the thumb springs back to the pre-drag
landing. And the seek window the audible slider uses is file-local to the
ENGINE's open file, so it is meaningless on a projected different file.

## Decision

- The projected slider's axis is the PROJECTED FILE's local axis: position,
  duration and buffer are that file's, with the foreground's transport on top
  (`withTransportFrom`). The projection is a pure function of the foreground
  moment, the pair offset, the queue timeline and the repeat mode.
- It is fed by an INDEPENDENT effect at the top of the runtime scope, not from
  the mirror sample path: the mirror returns early exactly in the parked states
  the projection is for. The offset comes from the display memory (ADR 0028's
  P2), so it survives a 作用范围 miss.
- The projection is published as a `ValueListenable` through a dedicated
  `BgProjectionScope` (an InheritedWidget): the consuming control scope may
  build while the runtime scope is absent, and hook order forbids a
  conditional listenable hook.
- A seek PREVIEWS (immutable `MediaPlayer`, so the scope holds the preview in
  local state); a release commits ONCE: one store write that re-pins both
  offset forms AND queues the lock target, then persists the occurrence.
- A mapped span or an unknown-duration target stands down to the foreground
  view: there is no duration to draw and the mapped file may not be the
  engine's.
- The seek window applies only while the published view is the engine's
  (`bgTransportTarget`); the projected axis is never clamped by it.

## Consequences

- Outside 作用范围 the bar follows the foreground on Sub Audio's projected
  file; dragging previews, releasing lands the engine there and keeps it
  aligned.
- The slider rebuilds per tick while parked (the projection changes per tick);
  the audible path already did.
- Saved mapping bands are not projected yet - the segments live outside the
  runtime scope (`MappingScope`), so a mapped span falls back to the
  foreground view until they are published downward.
- Tiled queue rows are out of scope for the local axis; P6 draws file-local
  boundary ticks and mapping bands instead.

## Rejected alternatives

- Show the parked engine's position: it is a frozen clock that does not answer
  what Sub Audio would play.
- Commit the lock target without re-pinning the offset: the bar springs back.
- Commit per drag tick: floods the backend and writes the occurrence
  constantly.
- Use the queue-virtual axis: the user reads the bar as one file's time, and a
  virtual axis needs the dual-time display the VM already has.
- Re-read mappings inside the runtime scope: a second DB read of the same
  timeline, owned elsewhere.
