# 0017 - A scenario surface addresses a target, not the active scenario

- Date: 2026-12-12
- Status: accepted
- Private history: working tree (2026-12-12)
- Superseded by: none

## Context

The scenario browser is one interface layer with several pages (queue,
sources, browse, preview, search). Every page resolved its scenario from the
same global `PlaybackScenarioStoreState.activeScenarioId`, and
`openManagerFromQueue()` even wrote it (`setActiveScenario`) before showing
the manager. That was correct while only the foreground could own the
surface.

副音 is a second playback instance with its own scenario. Its dock panel is
being upgraded from a read-only list to the same surface, and both surfaces
can be mounted at the same time (the Windows dock is always-on while the
foreground queue popup is open). With one shared active id and one shared
`queueOverrideMode` slot, opening "Manage scenario" from the 副音 panel would
have switched the foreground's active scenario and page.

## Decision

- `ScenarioSurfaceTarget { foreground, background }` names the instance a
  surface addresses. Pages take it as a parameter (default: foreground) and
  resolve their scenario id through it instead of reading `activeScenarioId`
  directly.
- The foreground target keeps the historical meaning of `activeScenarioId`.
  The background target resolves the workspace paired with the current
  playback context (an independent entry's own row, else the default
  background workspace), read-only; callers that need the row to exist use
  the async `ensureScenarioSurfaceId`.
- `openManagerFromQueue()` writes the active scenario ONLY for the foreground
  target. A 副音 panel never hijacks the foreground runtime.
- The browser's temporary page slots (`queueOverrideMode`, browse seed,
  preview id/return mode, manager-entered flag) are keyed by target. The
  persisted `mode` stays global: it is a user preference of the manager, not
  per-instance state.

## Consequences

- The 副音 dock can open the same manager / browse / preview pages as the
  foreground popup without touching the foreground's active scenario or page.
- Foreground call sites are unchanged in behavior: the default target is the
  foreground and every slot falls back to it.
- The search page remains foreground-only for now; it is wired to the target
  when 副音 search is enabled.

## Rejected alternatives

- A second `ScenarioBrowserStore` instance for 副音: the modes are the same
  user interface, and two stores would diverge on the persisted manager mode.
- Passing the scenario id everywhere and nothing else: the page-switch slots
  (search / manage / browse) are instance state too, and they are exactly what
  a concurrently-mounted second surface would corrupt.
- Letting `openManagerFromQueue` keep writing `activeScenarioId` and restoring
  it afterwards: a restore races the foreground's own writes and is invisible
  to the foreground provider in between.
