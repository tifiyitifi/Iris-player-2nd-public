# 0013 - The VM element permutation is confined to an append block

Status: accepted

## Context

The persisted generation stores the queue's BASE order, then an `element_order`
permutation on the element axis. The permutation exists so a Virtual Media merged
row sits where the TOTALS it displays belong instead of at its first member's
rank (`scenario_vm_total_order_test.dart`).

It was computed over the whole element list. For a globally sorted view that is
a no-op (the base order already is that sort), so the rule looked harmless. A
custom queue is not globally sorted: it is `head blocks + middle + tail`, ordered
by append recency at block level (decisions 0009/0011). The global permutation
therefore re-sorted the pinned batches back into the middle of the display — the
rows were at the head in the database and in the stored block sequence, yet the
visible queue showed them wherever their totals fell. Reported as "dragging onto
the head band still adds nothing", with the app's own database proving the
placement was correct:

- the build's block sequence started with the newest 13-row head batch;
- the same build's `element_order` put those 13 ranks at ordinal 96..109 of 115.

The scenario had one enabled VM rule, which is why every previous isolated fix
looked right: without a group no permutation is stored at all.

## Decision

When the build is a block sequence (custom order), the permutation is confined to
the block a row already belongs to:

```
order key = (block index, base comparator on the displayed key, base rank)
```

`_elementOrderFor` receives `blockOfRank` (the accepted stream rank → block index,
placeholders in a trailing bucket of their own). Inside one block a merged row
still sorts by its totals, exactly as decision 0002/0009 want; across blocks it
never moves, so the head/middle/tail shape survives any number of groups.

A non-custom build keeps the historical whole-queue permutation (null
`blockOfRank`), which remains a no-op on an already sorted view and keeps the
existing generations byte-identical.

## Consequences

- A head or tail append now leads/trails the queue even when VM rules are enabled
  and the view is served from the persisted generation.
- `elementIndexOfRank` / `rankAtOrdinal` / `resolveItemAtIndex` describe the same
  order the page shows, so locate, next/prev and the tapped row stay coherent.
- The legacy walk still serves the block order WITHOUT the totals permutation
  (it never applied it). The two paths therefore agree on the block shape but can
  differ in where a merged row sits INSIDE its block. Recorded as an accepted gap
  in `tasks.md`; closing it means teaching `_materializeVm` the same key, which
  this decision deliberately does not do.

## Alternatives rejected

- **Return no permutation for the custom order.** Simplest and exactly the
  walk's order, but it would drop the VM totals rule for every custom queue —
  including the in-block case that motivated the rule in the first place.
- **Keep the global permutation and sort the blocks after it.** The block shape
  would have to be re-imposed on top of a permutation that no longer knows the
  boundaries, and the two sorts would disagree for a group whose totals differ
  from its anchor.
- **Sort by append recency inside the permutation.** Duplicates decision 0009's
  block order in a second place, and still leaves the middle block's groups
  unsorted by totals.
