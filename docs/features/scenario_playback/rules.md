# Playback Scenario queue order - rule register

The normative cases. `spec.md` owns the requirement; this file owns the case
that holds it. `design.md` holds the mechanism behind a rule.

Columns:

- **Case** - the situation, in one line.
- **Evidence** - what the row has to show for the behaviour to be allowed.
- **Behaviour** - what the feature must do. Normative.
- **Why** - the reason this is a rule.
- **Coverage** - `;`-separated tokens in one cell.

A rule that stops being true is **superseded**, not deleted.

## KEEP - order survives a new batch

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-1 | Default policy | A fresh scenario keeps its order | THE SYSTEM SHALL default `keepQueueOrder` to ON for new and migrated scenarios | every new batch used to reset the user's sort | `F:v55_scenario_placement_migration_test#keepQueueOrder defaults ON for a new and an imported scenario`; `D:0001` |
| SCN-2 | Locked override | The sort and shuffle mode are unchanged | WHEN keep-order is ON, THE SYSTEM SHALL keep the live sort/direction/order/seed on an override | the reported "new batch resets the order" | `F:playback_scenario_test#applyQueueGenerationRule keeps the order while keep-order is ON`; `D:0001` |
| SCN-3 | Original still learns | The newest source sort is restorable | WHEN keep-order is ON, THE SYSTEM SHALL record the source view's sort as `originalSortField` | "Original" must not go stale | `F:playback_scenario_test#applyQueueGenerationRule keeps the order while keep-order is ON` |
| SCN-4 | Unlocked override | The legacy capture path still exists | WHEN keep-order is OFF, THE SYSTEM SHALL apply the source sort and leave shuffle | users who want the queue to match the page | `F:playback_scenario_test#applyQueueGenerationRule records original and exits shuffle (keep-order off)` |
| SCN-5 | Switch visibility | The queue menu owns the switch | THE SYSTEM SHALL expose the switch as "Keep order on override" | discoverability of the fix | `F:scenario_queue_sort_menu_test#the keep-order row is ON by default and toggles by row tap` |

## CUSTOM - head / middle / tail

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-6 | Assembly | Head, then middle, then tail | WHILE the order is custom, THE SYSTEM SHALL resolve the three real blocks in that order | the mode's whole shape | `F:scenario_custom_order_test#head + middle + tail, each block in place`; `D:0002` |
| SCN-7 | Old order inside a block | Pinned rows follow the base sort | WHILE the order is custom, THE SYSTEM SHALL sort every real block by the base field/direction (superseded for the head/tail blocks by SCN-30; the per-block row order it defines still governs) | pinned batches must not depend on append time | `-:superseded by SCN-30 (decision 0009)` |
| SCN-8 | Folder pinning | A dropped folder is one source block | WHILE the order is custom, THE SYSTEM SHALL apply a source's placement to its whole subtree | folders cannot be split across the queue ends | `F:scenario_custom_order_test#head + middle + tail, each block in place` |
| SCN-9 | Field selection exits | Choosing a field ends custom | WHEN the user selects a concrete field, THE SYSTEM SHALL set the order to sequential | avoids a menu that marks a field but still behaves custom | `F:playback_scenario_test#choosing a concrete field exits the custom order` |
| SCN-10 | Placements are inert outside custom | Switching back restores them | WHEN the order leaves custom, THE SYSTEM SHALL ignore the stored placements and SHALL keep them for the next custom entry | no destructive reorder on a mode switch | `F:scenario_custom_order_test#switching to a concrete field ignores placements` |
| SCN-11 | Missing pinned rows | Placeholders stay last | WHILE the order is custom, a missing pinned file SHALL remain in the placeholder tail | a broken row must not lead the queue | `F:scenario_custom_order_test#a missing pinned file still falls to the placeholder tail` |
| SCN-12 | Re-pin a row | The row moves, not duplicates | WHEN a stored row is added again with the other placement, THE SYSTEM SHALL update its placement | dropping the same file on the other side must move it | `F:v55_scenario_placement_migration_test#re-adding a stored row moves its placement instead of ignoring it` |
| SCN-13 | Shuffle to custom | The base direction is the shuffle base | WHEN custom is entered from shuffle, THE SYSTEM SHALL normalise the base direction to ASC | keeps the custom base equal to the order shuffle was built on | `F:playback_scenario_test#setCustomOrder keeps the field as the base and leaves shuffle` |

## DROP - the desktop append strip

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-14 | Horizontal split | 35 / 30 / 35 | WHILE a drop is inside the append strip, THE SYSTEM SHALL map x to head / middle / tail | the requested three-way choice | `F:drag_drop_zone_test#the top strip splits horizontally 35 / 30 / 35`; `D:0003` |
| SCN-15 | Vertical split | Top strip appends, the rest plays | WHEN the drop is at or below the split line, THE SYSTEM SHALL override | unchanged PotPlayer-style contract | `F:drag_drop_zone_test#on/after the split line overrides and plays, whatever x is` |
| SCN-16 | Unknown geometry | A bad size cannot pin | WHEN the width or height is unknown, THE SYSTEM SHALL choose override | the safe action is play, never a silent head/tail | `F:drag_drop_zone_test#unknown height or width degrades to override (play)` |
| SCN-17 | Placement travels with the zone | The zone knows its end | THE SYSTEM SHALL expose head/tail from the zone and pass it to the append action | one source of truth for the side | `F:drag_drop_zone_test#the zone carries its head/tail placement` |
| SCN-18 | Head drop | Files and folders both pin | WHEN the drop is in the left band, THE SYSTEM SHALL switch to custom and pin the batch to the head | the requested behaviour | `F:scenario_append_actions_test#a head drop switches to custom and pins files + folders` |
| SCN-19 | Middle drop | The current order wins | WHEN the drop is in the middle band, THE SYSTEM SHALL add no placement | "re-sort by the current order" | `F:scenario_append_actions_test#the drag middle band keeps the current order and adds no pin` |
| SCN-20 | Menu append | Custom means the tail | WHEN a menu append lands while the order is custom, THE SYSTEM SHALL pin it to the tail | no horizontal position exists there | `F:scenario_append_actions_test#the menu append lands on the tail only in the custom order` |
| SCN-21 | Default strip size | 35% of the player height | THE SYSTEM SHALL default the append strip to 35% | the requested bigger target | `F:drag_drop_zone_test#missing value degrades to the 35% default` |

## INDEX - the custom order is unindexed

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-22 | No persisted index | A custom queue walks | WHILE the order is custom, THE SYSTEM SHALL NOT build the derived index (superseded: the queue is a block sequence the index stores) | pinned blocks break the monotonic interleave | `-:superseded by SCN-34 (decision 0011)` |
| SCN-23 | Read cache | One walk per signature | WHILE the custom signature is unchanged, `ensureQueueIndex` SHALL reuse the zero answer (superseded: it reuses the generation) | a page read must not re-walk the library | `-:superseded by SCN-35 (decision 0011)` |
| SCN-24 | Stale generation is dropped | Switching to custom | WHEN the order changes, THE SYSTEM SHALL rebuild the generation for the new order, and every direct index reader SHALL refuse a generation whose shape (custom blocks vs ordered) does not match the scenario's current order | otherwise the tag view / VM search / occurrence recovery serve the pre-switch rows while the queue pages the new order | `F:scenario_custom_order_test#switching orders rebuilds the generation`; `F:tag_view_index_test#a custom order never serves the generation built for the old order`; `D:0011` |

## SHARE - a network share row keeps its UNC head

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-25 | UNC rows openable | The queue plays a row stored on a network shortcut | WHEN a DB-resolved row's storage base is a UNC share, THE SYSTEM SHALL hand the player the share head restored (`//server/share/...`) instead of the single-rooted `/server/...` | `canonicalDbPath` drops the `\\`, and the single-rooted form is a RELATIVE Windows path ffmpeg length-prefixes and fails to open ("Invalid argument") | `F:media_uri_test#rebuilds the UNC head a canonical db path drops`; `F:media_uri_test#rebuilds a deeper UNC base for a storage-relative row`; `F:media_uri_test#folds case when matching a row against its UNC base`; `F:media_node_relative_path_test#a UNC share row opens with the share head restored`; `D:0006` |
| SCN-26 | UNC survives the player | libmpv opens the address, not the DB path | WHEN the share address reaches the player, THE SYSTEM SHALL keep it a real UNC path (`\\server\share\a.mp4`) and SHALL NOT let an extended-path head be prepended to it | the player sanitizer adds that head for long paths, which on a share is invalid ("Invalid argument") | `F:player_open_address_test#stays a real UNC path without the extended-path head`; `F:player_open_address_test#a storage-relative row gains the share head once`; `F:player_open_address_test#a base split across segments still yields one share head`; `F:player_open_address_test#keeps the long-path prefix the sanitizer exists for`; `D:0007` |

## APPEND - an append reports how the queue changed

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-27 | Drop append reported | The top strip adds items | WHEN a drop lands in an append band, THE SYSTEM SHALL report the target queue count before and after the append, keeping the band's head/middle/tail placement | the drop path used to append silently, so a landing drop read as "nothing happened" | `F:drag_drop_scan_resume_test#an append-band drop reports the queue change and a repeat no-op`; `D:0008` |
| SCN-28 | Repeat append is stated | Dropping the same files twice | WHEN an append adds no new queue entry, THE SYSTEM SHALL say the queue did not change and SHALL NOT list those items as new | a repeat add is an upsert no-op (`UNIQUE(scenario_id, storage_id, path)`), and an unchanged counter is exactly how a working append was reported as broken | `F:drag_drop_scan_resume_test#an append-band drop reports the queue change and a repeat no-op`; `F:append_feedback_dialog_test#a repeat append says the queue did not change`; `D:0008` |
| SCN-29 | Scope filter is stated | Everything dropped is out of scope | WHEN the browse media scope filters out every dropped item, THE SYSTEM SHALL report that nothing was added instead of returning silently | the silent return was indistinguishable from a broken append | `-:the notice is one dialog call (`dragdrop_scope_empty_body`); the surviving-subset branch is covered by SCN-27` |

## CUSTOM - append recency (decision 0009)

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-30 | Newest head/tail batch at the end | A batch appended later has an older mtime | WHILE the order is custom, THE SYSTEM SHALL order the head block's append blocks newest-first and the tail block's oldest-first, and SHALL order rows INSIDE one block by the base field/direction | "add to head" must put the batch at row 1 even when its files are older than the rows already there; the base sort must not decide the block position | `F:scenario_custom_order_test#a newer head append lands above an older one`; `F:scenario_custom_order_test#a newer tail append lands below an older one`; `D:0009` |
| SCN-31 | A block keeps its base sort | One batch of two files added out of order | WHILE the order is custom, THE SYSTEM SHALL order the rows of one append block by the scenario's base field/direction | a dropped folder must still read in the chosen order, not in add order | `F:scenario_custom_order_test#rows inside one batch follow the base sort`; `D:0009` |
| SCN-32 | Middle band keeps the merge | A drop on the middle third | WHILE the order is custom, a batch appended with no placement SHALL merge into the ordinary middle block and be sorted by the base field/direction | the middle band means "merge into the current order", not "stack" | `F:scenario_custom_order_test#head + middle + tail, each block in place`; `D:0009` |

## APPEND - an append reveals its end (decision 0010)

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-33 | Head/tail drop is revealed | A batch appended to the head/tail of a long queue | WHEN a drop lands in the head or tail append band, THE SYSTEM SHALL move every open queue view for that scenario to the page holding that end ONCE, and SHALL keep the viewport for the middle band and for every non-append refresh | the append report says the queue grew, yet the batch can sit outside the visible page — the "nothing happened" report | `F:queue_reveal_test#a head reveal lands on the first page`; `F:queue_reveal_test#a tail reveal lands on the page that holds the last item`; `F:queue_reveal_test#a reveal that is already satisfied moves nothing`; `F:queue_reveal_test#no hint keeps the viewport`; `F:queue_reveal_test#every mounted surface reveals the same append once`; `F:queue_reveal_test#another scenario neither receives nor consumes the hint`; `F:queue_reveal_test#an ordinary refresh does not repeat a consumed reveal`; `F:queue_reveal_test#a surface that mounts after the drop starts caught up`; `D:0010` |

## REPIN - a re-drop starts a new append block (decision 0014)

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-39 | A re-pin is the newest block | A row or folder already in the queue is dropped on the head again | WHEN an already-stored row or source is dropped on the head or tail, THE SYSTEM SHALL give it a fresh append stamp even when its placement is unchanged, and SHALL keep the original stamp when a middle-band drop only unpins it | the old row kept its original recency, so "add to head" left it below every newer head block and read as a no-op | `F:scenario_custom_order_test#re-dropping a stored row onto the head makes it the newest block`; `F:scenario_custom_order_test#a batch re-drop refreshes the append stamp too`; `F:scenario_custom_order_test#a repeat head drop is still a new append action`; `F:scenario_custom_order_test#re-dropping a stored source onto the head moves its block`; `F:scenario_custom_order_test#a middle-band unpin keeps the original append recency`; `D:0014` |

## INDEX - the custom queue is a block sequence

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-34 | Custom queue is indexed | A custom queue with head blocks, a middle and a tail block | WHILE the order is custom, THE SYSTEM SHALL persist the queue as the ordered sequence of append blocks and SHALL page it in O(pageSize); every page SHALL serve exactly the rows the walk serves | the custom order used to walk the whole stream per page read, which made a very large queue unusable | `F:scenario_custom_order_index_test#the block index serves the same rows as the walk`; `F:scenario_custom_order_index_test#a single pinned source stores one slice block`; `D:0011` |
| SCN-35 | Block generation is reused | Re-opening the same custom queue | WHILE the custom definition and its media revision are unchanged, THE SYSTEM SHALL reuse the stored block generation instead of rebuilding it | a page read must not re-walk the library, and the signature covers the placement and append batch that shape the blocks | `F:scenario_custom_order_test#switching orders rebuilds the generation`; `D:0011` |
| SCN-36 | A generation is published whole | A page read lands while the build is still writing, or the blob write fails | WHEN a build publishes a derived queue index, THE SYSTEM SHALL commit its blob and its build-meta row in one transaction, and WHEN the walk is not representable or the blob cannot be written, THE SYSTEM SHALL publish no generation at all (build id 0, no meta row) | publishing the meta row first left `currentBuildId` pointing at a blob that did not exist yet, so every page read logged `shared index absent` and walked — a large custom queue stayed slow while looking correct | `F:scenario_shared_index_atomicity_test#a failed blob write publishes no generation`; `F:scenario_shared_index_atomicity_test#a rolled-back publication leaves neither a blob nor a meta row`; `F:scenario_shared_index_atomicity_test#two builds racing leave a generation whose blob is present`; `F:scenario_shared_index_build_test#a provider with a different ORDER is refused by the gate, not silently reordered`; `F:scenario_shared_index_build_test#without the shared tables wired no generation is published`; `D:0012` |

## VM - the element permutation stays inside a block (decision 0013)

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-37 | A merged row stays in its block | A head batch larger than a merged middle row's totals | WHILE a custom queue is served from its persisted generation, THE SYSTEM SHALL apply the VM totals permutation only INSIDE each append block, never across a block boundary | the global permutation re-sorted a head append back into the middle of the display, which read as "the head drop added nothing" | `F:scenario_custom_vm_block_order_test#a merged row never crosses a head/tail block`; `D:0013` |
| SCN-38 | A head batch leads the merged view | A custom queue with a VM group and a head append | WHEN a VM view has a head block, THE SYSTEM SHALL serve that block as the first element ordinals, and the ordinal seek SHALL return the row the page shows | a placement that only exists in the database is not a queue | `F:scenario_custom_vm_block_order_test#the pinned batch leads the indexed first page` |

## BATCH - one append stays one block (decision 0015)

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SCN-40 | One drop is one block across a second | A large head drop whose insert loop crosses a clock second | WHEN a head/tail drop writes an explicit batch, THE SYSTEM SHALL stamp every row with one batch id and order the whole batch as one append block | the second-precision fallback split the batch and newest-first rotated the head rows | `F:scenario_append_actions_test#a head drop stamps one batch id across the whole batch`; `F:scenario_custom_order_test#one batch id keeps a head batch in one block across seconds`; `D:0015` |
| SCN-41 | Transfer keeps the append stamps | A custom queue exported and imported | WHEN a scenario with head/tail blocks is restored, THE SYSTEM SHALL preserve each source/explicit item's `createdAt` and `batchId` (with `addOrder` re-derived per batch) | rebuilding the stamps with `now` reordered the restored blocks | `F:scenario_import_transaction_test#import preserves the append stamps that order a custom queue`; `D:0015` |

