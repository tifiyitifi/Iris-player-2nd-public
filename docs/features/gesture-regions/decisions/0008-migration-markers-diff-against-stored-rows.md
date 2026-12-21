# 0008 - Migration markers diff against the stored rows

- Status: accepted
- Date: 2026-12-18

## Context

The one-time migrations (0004/0006/0007) keep their result in `AppState`
marker fields. On the metadata-settings path, `AppStore.load()` normalized the
materialized state and then adopted that NORMALIZED snapshot as the write
baseline (`_lastPersistedRows`). `_persistChangedRows` writes only the fields
that differ from that baseline, so the marker rows were treated as already
stored and never reached `setting_values`.

The next launch materialized the markers as their `false` default and ran the
migrations again. A seek cell the user had turned off was re-armed on every
launch, and an install that still held the old ten-minute window kept it
forever: the first branch treats a positive stored window as a user choice, so
the 0006 correction was skipped.

## Decision

The rows-path baseline is the materialization of what the DB actually holds
(`StateBridge.encodeRows(fromDb)`), taken BEFORE `_normalizeLoaded`. The
portable `autoResize` seed adds only the row it really wrote to that baseline.
A later mutation then diffs the migrated values - markers included - against
the stored rows and persists them in the same write.

A marker therefore lands with the user's next settings write, not at load
time. Until then the migration simply re-runs with the same input; it is
idempotent.

## Consequences

- Turning the guard off (or choosing a window) survives the next launch.
- The old ten-minute default is corrected once, on the first mutation after
  the upgrade.
- A run that never writes a setting keeps re-running the migration in memory;
  nothing is lost and nothing is written.
- The legacy blob path is unchanged: it rewrites the whole state, so its
  markers were already persisted.
