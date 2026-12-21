# 0034 - Two scenario plays and one scheduler

- Date: 2026-12-12
- Status: accepted
- Private history: working tree (2026-12-12)
- Superseded by: none

## Context

The product model for 副音 is: hold TWO scenario plays at the same time -
one foreground, one background - plus a scheduler that plays them together
(alignment, projection, mixing). If both are scenario plays, the user-facing
capabilities should be identical; what differs is a product decision about
what 副音 needs, not an architectural limit.

The current code had drifted into a read-only 副音 panel: its browser was a
bespoke list with no search, sort, source editing or save, and the scenario
browser addressed one global active scenario. The reasons were historical
(one active id, one override slot), not fundamental.

## Decision

- `PlaybackInstance` = a scenario plus a transport. The foreground and 副音
  are two instances; the scheduler is the only component that talks to both
  (it owns alignment, the projected timeline and the mix).
- A scenario surface addresses a TARGET (`ScenarioSurfaceTarget`), never the
  global active scenario (ADR 0017 of scenario_playback).
- Capability parity is the DEFAULT: the same queue page and data source render
  both instances. A `ScenarioSurfacePolicy` carries an explicit CLOSED list;
  an empty list means everything. 副音 closes only what the product does not
  expose - today: VM merge, set-as-active-foreground, open-in-new-window, the
  storagedb scenario tab.
- Differences are data, never a capability fork:
  - which scenario id the surface resolves,
  - the current-item input (副音 adds the mapped segment above engine and
    natural queue),
  - the transport a row tap drives,
  - the scheduler-owned display (offset / projection / mapping bands).
- 副音's source set is an explicit mode (`BackgroundSourceMode` /
  `BackgroundSyncMode`, ADR 0033), and its shuffle/repeat live on its own
  scenario row.

## Consequences

- The 副音 dock can open the same manager, browse, preview and search pages as
  the foreground popup without touching the foreground runtime.
- The closed list is the single place a future restriction is added; a new
  capability is available to both sides unless it is listed.
- The 副音 queue keeps resolving real single files (ADR 0002/0025): VM merge is
  on the closed list, and the resolver already opts background rows out.
- Save As / Load are the ordinary scenario commands with the 副音 target; the
  default save name carries a localized 「副音」 prefix.

## Rejected alternatives

- Keeping a bespoke read-only 副音 browser: it duplicates every future queue
  feature and can never reach parity.
- An interface with per-instance `supported/unsupported` methods: it makes
  divergence the default shape (every new method must be declared twice) -
  the closed list inverts that.
- One shared `MediaPlayer` view for both instances: the parked projection
  experiment showed it leaks the projection into gestures and menus
  (ADR 0032).
