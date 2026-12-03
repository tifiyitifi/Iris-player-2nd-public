# Playback Scenario queue order - testing

## Automated gates

```bash
flutter test test/scenario_custom_order_test.dart
flutter test test/scenario_shared_index_atomicity_test.dart
flutter test test/scenario_shared_index_build_test.dart
flutter test test/scenario_append_actions_test.dart
flutter test test/drag_drop_zone_test.dart
flutter test test/v55_scenario_placement_migration_test.dart
flutter test test/playback_scenario_test.dart
flutter test test/scenario_queue_sort_menu_test.dart
flutter test test/scenario_order_choice_test.dart
flutter test test/media_uri_test.dart
flutter test test/media_node_relative_path_test.dart
flutter test test/player_open_address_test.dart
flutter test test/append_feedback_dialog_test.dart
flutter test test/drag_drop_scan_resume_test.dart
flutter test test/scenario_custom_order_index_test.dart
flutter test test/scenario_custom_vm_block_order_test.dart
flutter test test/scenario_vm_total_order_test.dart
pwsh -NoProfile -File scripts/check-scenario-playback-rules.ps1
```

All of the above must be green before a commit. `flutter analyze` must report no
new errors.

## What the unit tests hold

- `scenario_custom_order_test.dart` - head/middle/tail assembly, base-sort order
  inside a block, folder pinning, the inert placements outside custom, the
  placeholder tail and the block generation for the custom order.
- `scenario_custom_order_index_test.dart` - the block sequence the build persists
  and page-for-page equality with the walk.
- `scenario_custom_vm_block_order_test.dart` - the VM totals permutation stays
  inside each append block: a merged middle row cannot pass a head/tail block,
  and the head batch is row 1 of the indexed page.
- `scenario_append_actions_test.dart` - the head drop switches custom and pins
  files + folders, the menu append pins to the tail only in custom, the middle
  band adds no pin.
- `drag_drop_zone_test.dart` - the 35/30/35 boundaries, the vertical split and
  the unknown-geometry fallback.
- `v55_scenario_placement_migration_test.dart` - the three columns, the
  keep-order default, placement round-trips and re-pinning.
- `playback_scenario_test.dart` - keep-order ON/OFF, custom entry/exit, the
  switch toggle.
- `scenario_queue_sort_menu_test.dart` - the custom row and the keep-order
  checkbox.
- `media_uri_test.dart` - the DB-to-player address builder: a UNC storage base
  restores the share head, a relative row gains it once, a mapped drive keeps
  the drive-letter form.
- `media_node_relative_path_test.dart` - the relative-path codec; the UNC row
  case pins the whole chain (store relative, rebuild absolute, restore the
  share head).
- `player_open_address_test.dart` - the address libmpv finally receives: the
  real player chain (`mediaNodePlayableUri` -> `sanitizePlayableUri` ->
  `Media.normalizeURI` -> the player's path sanitizer) keeps a share a real UNC
  path and keeps the long-path prefix only on a drive path.
- `append_feedback_dialog_test.dart` - the append report: counters and new names
  when something landed, "the queue did not change" when the totals are equal.
- `scenario_custom_order_test.dart` - the custom blocks: a later append sits at
  the end it was dropped on even when its files are older than the rows already
  there, while the rows inside one append block still follow the base sort
  (decision 0009).
- `queue_reveal_test.dart` - the viewport a drop band's reveal hint lands on:
  head -> page 0, tail -> the last item's page, no hint -> keep the page; plus
  the hint ledger: every mounted surface for the scenario reveals the same
  append once, another scenario neither receives nor consumes it, an ordinary
  refresh does not repeat it, and a surface that mounts afterwards starts
  caught up (decision 0010).
- `scenario_custom_order_index_test.dart` - the custom queue's persisted block
  sequence: the indexed read and the walk serve the same rows page for page, a
  pinned source stores a bitmap block, and a custom order no longer refuses a
  generation (decision 0011).
- `scenario_shared_index_atomicity_test.dart` - the publication itself: a blob
  write that fails publishes nothing (and drops the stale generation with its
  signature), a meta insert that fails rolls the blob back, two builds racing
  leave a readable generation, and an unwired shared index keeps no meta row
  (decision 0012).
- `scenario_shared_index_build_test.dart` - the build gate: a reordered provider
  and an unwired shared index publish nothing at all, while a sparse order, an
  explicit item and an empty source stay representable.
- `drag_drop_scan_resume_test.dart` - the drop -> scan-gate -> playback leg; it
  also drives a real append-band drop through the handler and pins both report
  states (item appended, repeat append with an unchanged count).

## Device steps

`M:drop zones` - open a desktop window with a queue, drag a video onto the top
strip's left third (the batch appears at the head and the scenario switches to
Custom), the middle third (the batch merges in the current order and the mode
does not change) and the right third (the batch appears at the tail). Verify the
overlay's three labels match the drop that happens.

`M:head band with older files` - in a queue whose head already holds newer rows,
drop a folder of OLD files (mtime years in the past) on the left third: the
batch's rows must be rows 1..n, not sorted in below the newer rows (decision
0009).

`M:second batch` - pick a non-default sort in the queue, then play a different
folder from the media library. The queue keeps the picked sort; turning "Keep
order on override" off and repeating applies the page sort again.

`M:large custom queue` - switch a large folder queue to Custom and page through
it. After the first generation is built (the progress mask), every page turn must
be immediate and the log must not print `has no usable index ... legacy walk` for
that scenario (decision 0011).

`M:head band with VM rules` - enable a Virtual Media merge rule (e.g. a folder
rule with a count cap) and drop a batch on the head band of the playing queue.
The batch must be the first rows of the queue, not scattered by the merged row's
totals (decision 0013); the same for the tail band. Reopen the queue and page
through it: the batch must stay at its end.
