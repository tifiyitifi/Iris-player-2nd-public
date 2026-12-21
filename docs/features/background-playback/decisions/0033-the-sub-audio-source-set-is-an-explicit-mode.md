# 0033 - The Sub Audio source set is an explicit mode

- Date: 2026-12-12
- Status: accepted
- Private history: working tree (2026-12-12)
- Superseded by: 0042 (the sync runs on explicit events, never during a queue resolve; the modes and row contract still hold)

## Context

ADR 0025 made the 副音 workspace a real scenario: its default source set is
the reserved 「副音备选」 tag plus a source-level mirror of the paired
foreground workspace. `syncBackgroundScenarioSources` re-applied that set on
every queue resolve, so it behaved as a permanent condition rather than a
seed: loading any other scenario into 副音 (or editing its sources) was
overwritten on the next resolve.

The product now treats 副音 as a second scenario play with a restricted
feature set. The user must be able to choose what feeds it, and the default
must stay exactly today's behavior.

## Decision

- The background workspace row carries two explicit modes:
  - `BackgroundSourceMode`: `tagOnly`, `tagAndForeground` (default),
    `foregroundOnly`, `custom`.
  - `BackgroundSyncMode`: `automatic` (default) or `manual`.
- Both columns are nullable with no backfill: NULL means the default pair, so
  existing installs behave identically (schema v57).
- The sync gate runs only when the source mode is not `custom` AND (the sync
  mode is `automatic` OR the caller forces a refresh). 「同步刷新」 is the
  forced call.
- In the three synced modes the sources page is READ-ONLY (with a 「切换为自选」
  entry); editing is the `custom` mode's job. Loading any scenario switches to
  `custom` after a confirmation, because the next sync would otherwise
  discard the loaded definition.
- Shuffle is persisted on the scenario (`order` + `ScenarioState.shuffleSeed`),
  like repeat already is. The 副音 store's shuffle fields stop being the
  authority (they stay as a synchronous read mirror); the pool no longer
  applies a view override.
- A one-time migration writes the old in-memory shuffle into the scenario when
  it was ON and the scenario is still sequential, so an enabled shuffle is
  never silently disabled by the upgrade.

## Consequences

- Default = tag + fg mirror + automatic sync = ADR 0025's behavior. Nothing
  changes for an existing install until the user picks another mode.
- `custom` is the entry for "load any scenario as 副音" and for saving it back
  as a normal `userSaved` scenario (Save As copies definition + state; the
  default name carries a localized 「副音 」 prefix).
- The reserved tag stays a source in the synced modes; it is the product's
  default candidate pool, not a bypass.

## Rejected alternatives

- A boolean `definitionOwnedByUser` latch inferred from the source rows: it
  cannot express tag-only vs tag+mirror vs mirror-only, and "the rows happen
  to look like the seed" is a fragile way to know who owns the definition.
- Keeping the sync permanent and forbidding scenario loads: it removes the
  very capability the second-instance model was built for.
- Storing the modes in KV instead of the scenario row: the gate runs during
  the synchronous queue-resolve entry, before any async KV read, and the
  definition belongs to the scenario (per entry, copied with it).
