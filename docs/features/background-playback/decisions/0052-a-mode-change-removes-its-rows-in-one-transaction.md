# 0052 - A mode change removes its rows in one transaction

- Status: accepted
- Date: 2026-12-18
- Extends: 0025, 0050

## Context

`syncBackgroundScenarioSources` rebuilds the 副音 workspace's source set inside
one transaction when a foreground is resolved. Its early branch - no resolved
foreground - also has to drop the reserved tag row when the mode no longer
wants it (`foregroundOnly`), but it removed the matching rows one by one
OUTSIDE a transaction. A failure between two removals (a locked database, a
DAO error) would leave the workspace with a half-dropped tag set.

## Decision

Every write path of the sync batches its removals in one transaction,
including the early branch.

## Consequences

- A failed mode change leaves the source set exactly as it was.
- The success path and its return value are unchanged.
