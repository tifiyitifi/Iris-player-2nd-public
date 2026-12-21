# 0049 - A Sub Audio search plays on the Sub Audio instance

- Status: accepted
- Date: 2026-12-18

## Context

The queue, sources and browse pages became shared surfaces addressed by a
`ScenarioSurfaceTarget` (0048), but the search page they open stayed
target-blind. `MediaSearchDataSource` always ran the foreground actions: the
play-options dialog overrode the SystemPlaying workspace, append added to it,
selection actions overrode or appended the foreground queue, and the back /
park paths wrote `queueOverrideModes[foreground]`.

From the Sub Audio panel that is destructive: a search result could replace
the video's workspace while the user was watching it, and returning from the
search moved a concurrently open foreground manager instead of the panel that
opened it.

## Decision

`MediaSearchDataSource` carries the `ScenarioSurfaceTarget` of the surface
that opened it (the page already knows it).

- On the background target a row tap lands on the Sub Audio runtime: resolve
  the row in the searched scenario (the Sub Audio workspace) and hand it to
  `playBgResolvedItem`, which owns the window slide, the same-file guard and
  the refusal messages. Virtual merged groups only explain that Sub Audio
  plays real single files.
- The foreground override actions are not offered: no play-options dialog,
  no Override / Append / Open-in-library trailing entries, no selection
  actions (multi-select is disabled).
- The queue return writes the addressed instance's override slot:
  `setQueueOverrideMode(queue, target)`.
- A parked search session is resumed only by the same target; a session
  parked by the other instance is discarded, and a background session is
  never declared stale by the GLOBAL foreground override revision.

## Consequences

- Playing from a Sub Audio search can no longer disturb the foreground.
- The Sub Audio search has fewer actions than the foreground one (no append /
  multi-select yet); adding them means giving the background runtime its own
  append entry, not reusing the foreground one.
- The parked session remains one slot: opening a search on the other
  instance discards the parked one.
