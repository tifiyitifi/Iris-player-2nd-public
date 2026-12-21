# 0029 - The landing honours the Sub Audio list's own cycle

- Date: 2026-12-11
- Status: accepted
- Private history: working tree (2026-12-11)
- Superseded by: none

## Context

A foreground seek maps onto the 副音 queue through a fixed offset. The old
landing only knew two shapes: wrap the WHOLE queue (`Repeat.all`) or clamp at
the list's ends (everything else). `Repeat.one` fell into the clamp shape even
though the engine replays the open file on completion, so a single-track loop
behaved like a loop while playing and like a non-looping list while seeking:
a foreground seek past the file end parked 副音 on the file's tail instead of
looping. The projection had the same split (it drew one looped row but resolved
the target across the queue).

## Decision

- The 副音 list's repeat mode is the landing authority:
  - `all` - the whole queue, wrapping in both directions;
  - `one` - the CURRENT file, modulo its duration; the queue index never
    changes; a mapped position before the head counts back from the file end;
  - `none` - one-way clamp at the list's ends.
- One shared function (`resolveCycleTarget`) serves the runtime mirror and the
  projection, so the drawn position and the executed seek cannot disagree.
- Under `one` the cross-file continuation is retired (the engine's completion
  path owns the replay) and the 仅当前 A/B seek window is not published (the
  whole file is reachable and the queue axis is the file).
- The one-shot stall detector folds the cycle before comparing
  (`cycleDriftMs`): on a looping file, a whole loop behind is the same moment,
  not a stall.

## Consequences

- A foreground seek on a looping file lands inside it, in both directions.
- The projection, the mirror, the continuation and the window now agree about
  what `Repeat.one` means.
- `bgRepeat` stays a mirror of the scenario's repeat mode (ADR 0027).

## Rejected alternatives

- Treat `Repeat.one` as `Repeat.all` for landings (what the store does for
  user navigation): it walks the queue, which a single-track loop must not do.
- Give the projection its own rule: the drawn and executed positions would
  drift apart exactly when the pair is looping.
- Disable position sync under `one`: the pair would stop following the
  foreground even though the file loops deterministically.
