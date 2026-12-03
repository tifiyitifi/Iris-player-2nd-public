# 0001 - Keep the queue order across override playback

Status: accepted

## Context

Every override-style population (folder tap, multi-selection, drag to the play
zone) called `applyQueueGenerationRule`, which copied the source view's sort onto
the scenario, forced `order = sequential`, cleared the shuffle seed and
overwrote `originalSortField`. Dropping a new batch therefore reset the order the
user had chosen in the queue, and the drag path hardcoded Name ascending. The
reported symptom: "every new batch resets the sort".

## Decision

Add a per-scenario `keepQueueOrder` flag, default ON (including existing rows in
schema v55). While it is ON - or while the order is custom - an override still
records the source view's sort as `originalSortField`, but leaves the live
`sortField`, `sortDirection`, `order` and shuffle seed untouched. Turning the
flag OFF restores the old capture behaviour for that scenario.

The queue menu exposes the flag as "Keep order on override".

## Alternatives rejected

- Always keep the order with no switch: removes the deliberate "queue matches the
  page order" behaviour for users who rely on it.
- Keep only after a manual sort was picked: needs the same persisted flag plus a
  second hidden state, and makes the first override unpredictable.
- Default OFF: leaves the reported reset in place until the user finds the
  switch.
