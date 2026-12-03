# Playback Scenario queue order - open work and accepted gaps

## Accepted gaps

- **Custom index build still walks once.** The READ side of a custom queue is now
  O(pageSize) (decision 0011), but building its generation still materializes the
  stream once (one pass, behind the progress mask). Producing the block bitmaps
  straight from the sources and the explicit batches would skip that walk.
  Reproduced for the record (2026-12-01): a custom build over a copy of the live
  database does persist a `BlocksBaseOrder` blob (9 blocks, 163/163 rows equal to
  the walk), so the "custom index never persists" reading was the publication
  order, not the block codec (decision 0012).
- **A custom queue with only explicit items still walks.** Its middle block is
  stored as a merged interleave, which needs at least one storage stream; a
  scenario whose sources are all gone (or were never present) therefore refuses
  the block generation and pages through the legacy walk. Head/tail-only
  explicit queues do persist. Revisit if an explicit-only middle becomes a
  common large-queue shape.
- **No per-row manual reorder.** The custom order pins whole appended batches,
  not individual rows. Dragging a row inside the queue to a new index is not a
  feature.
- **The legacy walk has no VM totals permutation.** The persisted generation
  sorts a merged row by its totals (inside its block for a custom queue, decision
  0013); the walk that serves a scenario the index cannot express keeps the base
  order and folds the group at its anchor. Both agree on the block shape, but a
  merged row can sit at a different row inside its block until the walk learns
  the same key.
- **Saved-scenario append.** The save dialog's "Append to it" merges sources and
  explicit items into a saved scenario without a head/tail placement. It is a
  definition merge, not a live drop, and keeps the target's order untouched.
- **Non-drag append outside custom.** Search / media library appends in a
  non-custom scenario keep the pre-v55 merge behaviour; they do not switch the
  scenario to custom.

## Open questions

- Should a future release let the user pick the custom base field without
  leaving custom (a "base order" submenu)? Today the base is whatever field was
  active when custom was entered, and changing it requires leaving custom.
- Should "Original" restore the base direction too? The scenario stores only the
  captured field today; the menu restores asc or toggles from the current
  direction.
