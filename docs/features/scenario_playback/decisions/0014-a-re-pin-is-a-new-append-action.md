# 0014 - A re-pin is a new append action

- Status: accepted
- Date: 2026-12-03

## Context

A head/tail drop of a file or folder that was already in the queue only updated
its `placement`; it kept the original `created_at` (and `batch_id`). The custom
order groups rows into append blocks by that identity and orders the head block
newest-first, so a row re-dropped onto the head stayed below every newer head
block and read as "the drop did nothing". A folder source had the same defect
through its `created_at`.

## Decision

- An explicit head/tail drop of an already-stored row or source is a new append
  action: it gets a fresh `created_at` (and `batch_id` for explicit rows), even
  when its placement is unchanged, and therefore joins the newest end of that
  block.
- A middle-band drop (`updatePlacement`) only unpins; it keeps the original
  append identity because the middle block is base-sorted and never reads it.
- A recursive promotion without a head/tail drop keeps the original identity.

## Consequences

- Re-dropping an old file onto the head moves it to the top of the head block,
  as SCN-30 promises.
- Repeated head/tail drops of the same item are not no-ops for recency, but the
  queue content is still unchanged (the feedback dialog still says "0 new").
- The resolver's generation signature already covers `created_at`/`batch_id`,
  so the persisted custom index is rebuilt.

## Rejected

- **Key the block on `placement` only**: a re-drop would still not move within
  the block.
- **Restamp on every re-add, including the middle band**: that would shuffle the
  middle block's identity and rewrite rows for a drop that changes nothing.
