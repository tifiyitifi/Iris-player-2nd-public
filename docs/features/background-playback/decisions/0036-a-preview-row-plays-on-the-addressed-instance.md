# 0036 - A preview row plays on the instance that owns the preview

- Date: 2026-12-14
- Status: accepted
- Private history: working tree (2026-12-14)
- Superseded by: none

## Context

The scenario browser is one implementation for two playback instances
(ADR 0034). Its Preview sub-interface resolves a scenario's effective rows and
lets the user play one. That play path was `ScenarioResolvedActions.
playResolvedItem`, which resolves the FOREGROUND workspace, asks for an
Override confirmation when the tapped scenario is not it, replaces the
workspace definition and starts the foreground player.

Reaching that path from the Sub Audio dock (queue -> Manage -> Sources ->
Preview) therefore replaced the video the user was watching and played the
tapped row on the foreground player, while the Sub Audio engine stayed
untouched. ADR 0034 promises the opposite: the dock may open the same manager,
browse and preview WITHOUT touching the foreground runtime.

A second, quieter problem sat behind it: `resolvePage` of a preview applies the
preview's OWN sort view, so `item.virtualIndex` is a position in that view, not
in the instance's resolved order. Handing it to `jumpToOccurrence` would trip
the runtime's identity check and refuse the jump.

## Decision

- `PagedScenarioPreviewDataSource` carries a `ScenarioSurfaceTarget` and routes
  a row tap by it. A tap on the background instance goes through
  `playBgResolvedItem` (`services/bg_resolved_play.dart`).
- `playBgResolvedItem` locates the landing by FILE IDENTITY
  (`BackgroundScenarioPool.indexOf`), never by `virtualIndex`, and calls
  `jumpToOccurrence` with the file's media key. The Sub Audio preview therefore
  plays even when its sort view differs from the queue's.
- A merged (virtual) row has no Sub Audio entry: the tap explains that Sub
  Audio plays single files and asks the user to expand the row.
- A file outside the Sub Audio source set explains itself instead of silently
  doing nothing.
- `ScenarioResolvedActions.playResolvedItem` takes a `target` and ASSERTS it is
  the foreground. A future caller that forgets to route fails loudly in debug
  instead of silently replacing the foreground workspace.
