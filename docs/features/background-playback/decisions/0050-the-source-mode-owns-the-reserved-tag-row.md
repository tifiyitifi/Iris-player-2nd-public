# 0050 - The source mode owns the reserved tag row

- Status: accepted
- Date: 2026-12-18

## Context

`syncBackgroundScenarioSources` rebuilds the 副音 workspace's source rows from
its mode (0033). The rebuild deliberately preserved the reserved
「副音备选」 tag row so its id stays stable across syncs, but that preservation
did not depend on the mode wanting the tag. Switching an existing workspace to
`foregroundOnly` therefore left the tag row in place - the mode said "the
foreground mirror alone" while the 副音 queue kept playing the tag's members.
The same happened with an unresolved foreground: the early return only
ensured the tag and never removed it.

The existing test for `foregroundOnly` started from an empty workspace, so it
never saw a tag row to drop.

## Decision

The reserved tag row is preserved only while the mode includes it
(`tagAndForeground` / `tagOnly`). In `foregroundOnly` it is treated like any
other row that left the set: removed by the rebuild, and removed by the
unresolved-foreground path as well (which keeps the mirrored rows - an
unresolved foreground is not an empty one).

## Consequences

- The source set always matches the mode, including after switching modes on
  an existing workspace.
- The tag row's id is still stable while the mode keeps it, so a sync does not
  churn its identity.
- The mirror rows keep their existing rebuild behavior (new ids).
