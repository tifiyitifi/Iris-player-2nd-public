# 0009 - A head/tail append stacks the newest batch first

Status: accepted

## Context

The custom order resolves as `head + middle + tail + placeholders`, and decision
0002 made every real block a globally sorted block: rows pinned to the same side
are ordered by the scenario's base field, "never on append time".

That rule is invisible-safe only while a block has one batch in it. A user who
drops onto the player's head band expects the batch at row 1, and the app reported
an unchanged *position* even though the append landed:

- a head-pinned batch of old files (mtime 2020-2024) is sorted BELOW a head-pinned
  batch of newer files, so the dropped rows appear tens of positions down;
- the append report says "N → N+3 (3 new)", but the top of the queue still shows
  the previous rows, so the drop reads as "adding to the head does nothing";
- the queue refreshes in place and keeps its page, so nothing moves the viewport
  to the new rows either.

The reported symptom is exactly this: "4 old share rows play fine, but dragging
anything to the head never adds it" while the database grew by the dropped count.

## Decision

A head or tail block is ordered by APPEND RECENCY at the block level, and by the
base comparator only INSIDE a block:

```
head block:  [newest append] … [oldest append]
middle:      the ordinary globally sorted block (unchanged)
tail block:  [oldest append] … [newest append]
placeholders last (unchanged)
```

- A "block" is one append action: a folder source, or one explicit batch
  (`batchId`, else the row's `created_at` second). A block keeps the base sort
  internally, so a dropped folder's files still read in the chosen field order.
- The middle band keeps decision 0002's rule: it merges into the ordinary block
  and is sorted by the base comparator (that is what "middle" means).
- Blocks with no recency (`created_at` NULL, rows written before the column) are
  the oldest, so a legacy scenario keeps its stored demographic at the bottom of
  the head block.
- Two appends inside the same second tie on `created_at`; the tie falls back to
  the block's first-seen order, which is the definition's row order. A gesture
  cannot normally produce two appends within one second (the report dialog has to
  be dismissed first).

Consequences:

- The first resolve after the upgrade reorders every existing custom queue (the
  live library has every row pinned to the head, so its whole order changes).
  That is accepted: "at the head" now means what it says.
- `scenario_explicit_items`/`scenario_sources` gain no column and no migration;
  the recency key is already persisted.
- A queue view still needs to REVEAL the batch (decision 0010); ordering alone
  only guarantees the rows are at the right end.

## Alternatives rejected

- **Only reveal the batch, keep the global block sort.** The rows would be
  visible but still sorted into the middle of the head block, so a head drop would
  still not be "at the head"; it would also make the reveal land on an arbitrary
  row.
- **Sort the head block by append time globally (no blocks).** A dropped folder
  would lose its internal base order and could interleave with a dropped file
  batch, and the resolver could no longer express the block sequence the index
  needs (decision 0011).
- **Add an `append_seq` column (schema v55) and order by it.** The existing
  `created_at` already carries the same information at the granularity the
  product needs; a new column would mean a migration plus a backfill for a value
  that can be derived.
- **Reuse `uiSortKey`.** It is the UI sort value at add time (a row-level key),
  not a batch timeline, and it is invisible to the DB enum contract.
