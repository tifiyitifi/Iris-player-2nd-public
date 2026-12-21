# Playback Scenario queue order

Status: **shipped** (v2.1.3; shared instance surfaces in v2.1.4).

## What the user sees

The playback queue has these order modes:

- **Shuffled** - a deterministic permutation of the base order.
- **Original** - restores the sort captured from the source view at the last
  override.
- **Custom** - the queue keeps its base order in the middle and lets explicitly
  appended batches sit at the head or the tail.
- Name / Modified / Duration / Size - the concrete base fields.

Two behaviours changed together:

1. **Keep order on override (default ON).** Playing a new folder, selection or
   dropped batch no longer rewrites the sort/shuffle the user chose in the
   queue. The "Original" action still learns the newest source-view sort.
   The queue menu exposes the switch per scenario.
2. **Head / tail dragging.** The desktop append strip is split horizontally
   35% / 30% / 35%: left pins the drop to the queue head, middle merges it in
   the current order, right pins it to the tail. Left/right switch the scenario
   to the custom order. The strip is the top 35% of the player by default
   (still configurable).

In the custom order a pinned batch is sorted by the pre-custom base order, not
by append time; folders are pinned as a whole source and their files are sorted
the same way. Missing files and empty sources stay at the very end.

A Virtual Media merged row sorts by the totals it displays, but only inside the
append block it already belongs to: enabling a merge rule can never move a
pinned batch back into the middle of the queue (decision 0013).

## Scope

In scope: keep-order switch, custom order, head/tail placement of sources and
explicit items, the three append drop bands, the queue/preview menus, import and
export of the new fields.

Out of scope: manually reordering individual rows, pinning a saved scenario's
"append to it" merge, and any change to the sequential/shuffled permutations.

## Version facts

| Fact | Value |
| --- | --- |
| Shipped in | v2.1.3; v2.1.4 adds shared Sub Audio surfaces |
| Platforms | Android, Windows |
| Backends | both (queue order is not a backend concern) |
| State lifetime | `keepQueueOrder` and per-row `placement` are persisted; the derived block index is rebuildable |
| Drift schema | 55; the feature owns v55 |
| Derived index | block order with its own format version; a generation publishes its blob and meta row in one transaction |

## Code map

- `lib/features/scenario_playback/model/enum/playback_order.dart` - order modes.
- `lib/features/scenario_playback/model/enum/scenario_placement.dart` -
  head/tail.
- `lib/features/scenario_playback/model/db/tables/` - `keep_queue_order`,
  `placement` columns.
- `lib/features/scenario_playback/store/use_playback_scenario_store.dart` -
  keep-order, custom mode, sort exits.
- `lib/features/scenario_playback/actions/scenario_append_actions.dart` -
  placement-aware append and the menu tail policy.
- `lib/features/scenario_playback/actions/drag_drop_play_handler.dart` -
  35/30/35 zone math.
- `lib/features/scenario_playback/resolver/scenario_resolver.dart` -
  head/middle/tail assembly, the persisted block index and its atomic
  publication.
- `lib/features/scenario_playback/model/db/dao/scenario_shared_index_dao.dart` /
  `scenario_queue_index_dao.dart` - the generation's blob and meta row.
- `lib/features/scenario_playback/view/queue/paged_scenario_media_data_source.dart`
  and `view/sources/paged_scenario_preview_data_source.dart` - order menus.
- `lib/pages/player/overlays/drop_zone_overlay.dart` - three-band overlay.
