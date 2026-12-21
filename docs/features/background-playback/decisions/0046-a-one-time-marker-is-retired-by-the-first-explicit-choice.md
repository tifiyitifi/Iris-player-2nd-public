# 0046 - A one-time marker is retired by the first explicit choice

- Date: 2026-12-18
- Status: accepted
- Private history: working tree (2026-12-18)
- Superseded by: none

## Context

Two legacy migrations infer from stored shapes and are guarded by a shared
marker:

- the shuffle adoption (ADR 0038): "scenario sequential, no seed, cached mirror
  ON" means the pre-scenario-owned shuffle was never adopted;
- the resource reset (E): while `bg.resourceDefaultsV2` is absent, the stored
  `keepWarm`/`startArmed` rows are ignored and both flags read false.

Both markers were only written by the migration itself (the shuffle marker also
by the store's own shuffle button). A write made on the SHARED queue surface
goes straight to the scenario row and then calls `onSurfaceOrderChanged`: the
adoption saw exactly the shape that write produces (sequential + no seed) and
rewrote the user's choice back to shuffled with the old seed. For the resource
flags, the shared marker made an untouched pre-reset row authoritative again:
opting in to ONE flag resurrected the other.

## Decision

- A surface order write retires the shuffle adoption: `onSurfaceOrderChanged`
  syncs with `adoptLegacyShuffle: false` and writes the marker (best effort -
  the mirror sync must not depend on the settings module being writable).
- Each resource-flag setter writes BOTH rows: its own new value and the other
  flag's effective current value, then the shared marker. The reset stays
  marker-based and the pure `bgResourceFlagsAfterReset` is unchanged.

## Consequences

- An explicit choice on any queue surface can never be undone by a legacy
  inference, and a later launch keeps it.
- Upgraded installs keep the reset for the flag they never touched.
- Load still performs no AUX write (the startup deadlock stays fixed).

## Rejected alternatives

- Writing the marker only in the shuffle button: the shared surface is the
  other writer, and it is the one that produced the reported shape.
- Two separate markers for the resource flags: one more persisted field for
  the same outcome; writing both rows keeps the existing schema.
- Rewriting the rows during `load()`: it deadlocked startup (see the
  `_mergeAuxRows` comment).
