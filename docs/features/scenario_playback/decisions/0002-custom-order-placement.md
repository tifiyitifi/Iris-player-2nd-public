# 0002 - Custom order is a PlaybackOrder plus a per-row placement

Status: accepted

## Context

The append-style play actions only ever add rows; the resolver then sorts every
explicit item and source together by the scenario's field. There was no way to
say "this batch belongs at the front" or "at the back" while keeping the rest of
the queue in its old order.

## Decision

Add `PlaybackOrder.custom`. Its base order is the scenario's current
`sortField`/`sortDirection` at the moment custom is entered (entering from
shuffle normalises the base direction to ASC, the direction shuffle was built
on). The resolved queue is:

```
[head-pinned real items] + [middle real items] + [tail-pinned real items] + [placeholders]
```

Each block is globally sorted by the base comparator. A nullable
`ScenarioPlacement { head, tail }` is stored on `scenario_sources` and
`scenario_explicit_items`; NULL means the ordinary middle. Placements persist
when the order switches away, so returning to custom restores the same blocks.
Choosing a concrete field exits custom (the placements stay stored but inert).

## Alternatives rejected

- A boolean "custom" on the scenario: the mode is an order, and the order menus
  already key on `PlaybackOrder`; a separate flag would have to be threaded
  through every menu and the preview spec.
- Freezing the whole queue order: would need a persisted per-scenario sequence
  of every item, a much larger write path with no extra user benefit here.
- Reusing `uiSortKey` as a placement token: overloads a field whose meaning is
  the UI sort value at add time, and is invisible to the DB enum contract.

## Superseded by

Superseded by: 0009 - the head/tail blocks are ordered by append recency, not by
the base comparator. The placement model, the block order and the
persist-while-away rule above still stand; only the "each block is globally
sorted by the base comparator" clause is replaced.
