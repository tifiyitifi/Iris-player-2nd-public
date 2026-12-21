# Playback Scenario queue order - requirements

One EARS sentence per requirement.

## Surface

- When a scenario surface is opened for a target, the system SHALL resolve that
  target's scenario and SHALL NOT write the foreground's active scenario for
  the background target.
- When two targets are active, the system SHALL keep their temporary page
  state (override page, browse seed, preview id and return mode) separate.
- When a queue action mutates its scenario, the system SHALL write the scenario
  the surface addresses, never the foreground's active one.
- When a surface applies an order-menu choice, the system SHALL compute the
  mutation (shuffle on / direction flip / sort field / original rule) from the
  addressed scenario's own state.
- When a playable row is activated on a background-target surface, the system
  SHALL land it on the 副音 runtime and SHALL NOT override the foreground
  workspace.
- When a preview addresses the background target, the system SHALL mark the
  file the 副音 runtime currently sounds as current.
- When a surface has no closed capability list, the system SHALL allow every
  capability; the 副音 surface SHALL close only the product's list.

## Keep order

- When a scenario's keep-order switch is ON, an override-style population SHALL
  replace the scope without changing the sort field, sort direction, order mode
  or shuffle seed.
- When a scenario's keep-order switch is ON, an override-style population SHALL
  still record the source view's sort as the scenario's `originalSortField`.
- When a scenario's order is custom, an override-style population SHALL keep the
  custom order even if the keep-order switch is OFF.
- When a scenario's keep-order switch is OFF, an override-style population SHALL
  apply the source view's sort and switch to the sequential order.

## Custom order

- WHILE a scenario's order is custom, the system SHALL resolve the queue as the
  head block, then the middle block, then the tail block, then the placeholders.
- WHILE a scenario's order is custom, the system SHALL order the head block's
  append blocks newest-first and the tail block's oldest-first.
- WHILE a scenario's order is custom, the system SHALL order the rows inside one
  append block, and every row of the middle block, by the scenario's base field
  and direction.
- WHILE a scenario's order is custom, a batch appended without a placement SHALL
  merge into the middle block.
- WHILE a scenario's order is custom, the system SHALL page its queue from the
  persisted generation once one exists, with the same rows the walk would serve.
- THE SYSTEM SHALL treat one append action (a folder source or one explicit
  batch) as one append block, using the stored `created_at` as its recency.
- WHEN a user selects a concrete sort field, the system SHALL switch the
  scenario out of the custom order.
- WHEN a scenario switches out of the custom order, the system SHALL keep the
  stored placements but SHALL NOT apply them.
- WHEN a placement-carrying row is added again with the other placement, the
  system SHALL move the stored row instead of ignoring the repeat.

## Drop zones

- WHEN a desktop drop lands in the top strip's left 35%, the system SHALL switch
  the scenario to the custom order and pin the batch to the head.
- WHEN a desktop drop lands in the top strip's middle 30%, the system SHALL keep
  the current order and merge the batch.
- WHEN a desktop drop lands in the top strip's right 35%, the system SHALL switch
  the scenario to the custom order and pin the batch to the tail.
- WHEN the drop width or height is unknown, the system SHALL treat the drop as
  an override.
- WHEN a menu "Add to queue" append lands in a scenario already in the custom
  order, the system SHALL pin the batch to the tail.

## Index

- WHILE a scenario's order is custom, the system SHALL persist its queue as an
  ordered sequence of append blocks and SHALL page it without walking the whole
  stream.
- WHEN a scenario's order changes, the system SHALL invalidate the index
  signature so the next read rebuilds it.
- WHEN a build publishes a derived queue index, the system SHALL commit the
  generation's blob and its build-meta row together.
- WHEN the walk is not representable or the blob cannot be written, the system
  SHALL publish no generation and SHALL serve the walk.

## Share rows

- WHEN a resolved row's storage base is a UNC share, the system SHALL hand the
  player a UNC address (`//server/share/…`), never a single-rooted
  `/server/…` path.
- WHEN that address reaches the player, the system SHALL keep it a real UNC path
  (`\\server\share\…`) and SHALL NOT let a `\\?\` head be prepended to it.

## Append feedback

- WHEN a drop append lands, the system SHALL report the queue count before and
  after it, on the same workspace the append targeted.
- WHEN a drop append adds no new queue entry (every item was already there), the
  system SHALL say so instead of listing those items as added.
- WHEN the browse media scope filters out everything a drop carried, the system
  SHALL report that nothing was added.

## VM element order

- WHILE a custom queue is served from its persisted generation, the system SHALL
  apply the Virtual Media totals permutation only inside each append block and
  SHALL NOT move a row across a block boundary.
- WHEN a VM view has a head block, the system SHALL serve that block as the
  first element ordinals, and the ordinal seek SHALL return the row the page
  shows.
