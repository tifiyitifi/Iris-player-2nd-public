# 0028 - Sync happens on events; a tick only detects a stall

- Date: 2026-12-11
- Status: accepted
- Private history: working tree (2026-12-11)
- Superseded by: none

## Context

高同步 (`linked` + `high`) used to run a continuous drift correction on
EVERY position sample: any settled sample whose mapped gap exceeded 500 ms
issued a seek in the master's direction. That made the pair follow each other
per tick, with three costs:

- Every autonomous 副音 move (a `Repeat.one` loop, a continuation, a reopen)
  looks like drift, so the correction fought it and the latch machinery
  (`bgSystemSeekSeq`, `fgSystemSeekSeq`, `suppressUntil`, `pendingStep`) grew
  to swallow each self-inflicted landing.
- A looping file is a whole cycle behind after each loop, so the correction
  dragged it to the file end instead of letting it loop.
- The pair was never allowed to have an offset of its own: each tick rewrote
  it, so a genuine stall could never accumulate enough to be told apart from
  ordinary playback.

## Decision

- Synchronization is EVENT-level. The shared events are: play/pause, seek
  (drag release, jump, keyboard, step), item/segment switch, alignment and
  rate. Ticks issue no commands.
- A settled position sample never re-anchors the offset and never seeks. The
  offset changes only on an event (a jump's landing, an alignment, a file
  switch). `resolveBgMirrorAction` returns `none` for a settled sample once
  the offset is ready; it still anchors the FIRST settled sample that
  establishes it.
- A tick may DETECT a stall (one runtime stopped advancing) and the caller
  issues at most ONE resync seek per stall: `nextStallResync` latches after the
  seek and re-arms only when the drift falls back inside the threshold
  (2 s). It is deliberately coarse and one-shot: enough to recover a frozen
  follower, not a per-tick correction.
- `bgRateLock` only makes both players run at one rate; it is not a sync
  promise. When the rates differ the seek events are not mirrored (the pair
  behaves like `low`).
- Consecutive skips may accumulate error: a seek event is a target for the
  receiving side, which applies its own repeat/cycle rules. Exact equality
  between "ten forward skips" and "one direct jump" is not required.

## Consequences

- LOCK-4 (drift correction is forward-only) is superseded by LOCK-11.
- `test/bg_continuous_sync_test.dart` is retired; the surviving
  `bgMasterMaySeekFg` cases move to `test/bg_stall_resync_test.dart`.
- A stalled follower is pulled once, then left alone until the pair is back
  in sync; a follower that cannot catch up is not seeked every tick.
- The cycle-aware landing of `Repeat.one` (a separate decision) becomes
  possible: between events the offset is stable, so a loop can be recognised
  as a whole cycle instead of drift.

## Rejected alternatives

- Keep the per-tick correction but raise its threshold: the offset would
  still be rewritten every tick, so the threshold could never be reached.
- Drop stall detection entirely: the "enabling 副音 freezes the foreground
  counter" class returns with no recovery until the user acts.
- Correct every tick but only for the follower direction: still fights
  autonomous playback and still rewrites the offset.
