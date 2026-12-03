# 0015 - An append batch is explicit and transferable

Date: 2026-12-03
Status: accepted

## Context

Decision 0009 groups a head/tail append into one block. The grouping key was
`batch_id` when present, otherwise the stored `created_at` second. The drag-drop
writer passed no batch id, so every drop used the second fallback. A large drop
inserts row by row; crossing a second split it into two blocks, and the head's
newest-first ordering then rotated the batch. The same stamps also order the
blocks after a settings backup/restore, but the importer rebuilt sources and
explicit items with `DateTime.now()` and re-derived `addOrder`, so a restored
custom queue reordered its head/tail blocks.

## Decision

1. One head/tail drop stamps every explicit row with one generated `batch_id`.
   Middle drops keep the null batch, so their global `addOrder` timeline and
   the pre-v55 shape are unchanged.
2. Settings transfer preserves the exported append stamps (`createdAt`,
   `batchId`) for explicit items and `createdAt` for sources. A custom queue
   therefore restores the block order it was exported with. `addOrder` stays a
   per-batch insertion counter and is re-derived in JSON order, so a skipped
   duplicate compacts it instead of leaving a gap.
3. The second-precision `created_at` fallback remains for legacy rows and
   hand-edited exports; it is no longer the primary identity of a new batch.

## Consequences

- A drop that takes longer than a second still lands as one block.
- A backup restore no longer reorders head/tail blocks.
- Older exports without stamps keep the previous `now`/re-derived behavior.
