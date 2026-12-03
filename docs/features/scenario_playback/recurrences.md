# Playback Scenario queue order - recurrences

Symptoms and couplings that keep coming back.

## "Every new batch resets my sort"

The override path used to be a single write that copied the source view's sort,
forced sequential and cleared the shuffle seed. Every new entry point (folder
tap, multi-selection, drag to the play zone) went through it, and the drag path
hardcoded Name ascending. Any change to an override path must go through
`applyQueueGenerationRule` so the keep-order rule is applied in one place.

## "Appended files ignore the ends I chose"

The append path only added rows and the resolver sorted the whole stream. The
custom order is the only place where placement is read. If a new append surface
is added, it must pass a placement (or `defaultToTailInCustom` for a menu that
has no drop side); adding rows without one silently merges them into the middle.

## "The queue is correct but the index is stale"

The persisted base order cannot express pinned blocks. `buildQueueIndex` refuses
custom early; the read side falls back to the walk and its stream cache. Do not
make the custom order write a generation "for speed": the reader would then
serve the base order instead of the visible one. When leaving custom, the
definition signature must change (it mixes the flag) so the old generation is
not reused.

## "The drop overlay and the drop action disagree"

The overlay labels are decorative. The real decision is `resolveDropZone`, which
uses the local coordinates and the target size captured by the player. Keep the
overlay's 35/30/35 flex weights and the resolver's fraction constants in sync;
the zone test pins both boundaries.

## "A page read got slower after switching to custom"

Expected only until the first generation exists: the custom queue is persisted as
a block sequence (decision 0011), so its pages are O(pageSize) once built. A
content change moves the signature and rebuilds; a very large queue still pays
the first walk (tasks.md).

## "The log says the shared index is absent on every read"

`shared index absent for build=<id>: no persisted blob` with a queue that looks
perfect means the index is not being SERVED, not that it is wrong: the read fell
back to the legacy walk, which is correct but O(total) per page. Before decision
0012 the writer published the meta row first and the blob afterwards, so a page
read during a build (an append plus its re-fetch is enough) resolved a
`currentBuildId` whose blob did not exist yet, and a failed blob write left that
state behind for good. Check `scenario_queue_builds` for the scenario and
`scenario_shared_index` for that build id: a row in the first without a row in the
second is the broken pair. Never "fix" it by rebuilding the whole library by hand
or by clearing the database — the publication is now one transaction (decision
0012), so a generation that exists can always be read.

Do not confuse it with the benign one-off: switching the order (or any definition
edit) evicts the previous generation, so a read that resolved the OLD build id can
still find it collected and walk once. That line names a build id that is no
longer current; the next read resolves the new one.

## "Only the items I added to the scenario cannot play"

Those items live on a network share while the source rows live on a local disk,
so the queue mixes two path roots. `canonicalDbPath` drops the share's `\\`
head, and the bare path form turns the row into `/server/...`, which Windows
opens as a relative path: the player error is `Cannot open file
'\\?\\server\share\...': Invalid argument`, and the queue itself looks healthy
(located, current item, probe/metadata all fine). Never "fix" this by writing an
absolute path or a `\\` head into a DB row or into `canonicalDbPath`; the head is
restored from the storage record at address-build time (`mediaNodePlayableUri`,
decision 0006). A live listing playing fine while a scenario row fails is the
signature of this coupling.

Two layers, two different manglings — check the backslash count before choosing
the fix:

- `/server/share/...` is the DB-path layer (decision 0006) and its error path is
  `\\?\\server\share\...` (one backslash after the prefix);
- `\\?\\\server\share\...` (two) means the address was ALREADY a correct
  `//server/share/...` and the player's `\\?\` prefix broke it. That is the
  dependency layer (decision 0007): a `safe_local_storage` older than 2.0.6
  only recognises a backslash network head, so a forward-slash share is treated
  as a local path.

## "Adding to the head does nothing"

The append lands and the report says `N → N+1`, but the new row is nowhere near
the top. This is ordering, not a lost write: until decision 0009 every pinned
block was globally sorted by the base field, so a head drop whose files were
OLDER than the rows already at the head landed tens of positions down (the live
report was four share clips from one month ago vs. an anime library from
2020-2024 under `modifiedAt desc`; the four clips stayed at rows 1-4 and the
dropped batch could not be found). Check the database: the resolved total grew by
the dropped count and the persisted `created_at` of the batch is newer than every
other block. Never "fix" this by re-adding the files or by pinning them again;
fix the block order (decision 0009) and reveal the block (decision 0010).

## "Adding files to the queue does nothing"

Check the database before believing it: `scenario_explicit_items` rows plus a
resolved queue total that grew by exactly the dropped count mean the append
landed. What the user sees is the missing report: an append-band drop used to
append silently, the new rows land at the head/tail (custom order) and the queue
refreshes in place without moving the viewport, so nothing visible changes. A
repeat drop is an upsert no-op on `UNIQUE(scenario_id, storage_id, path)` and the
count cannot move either. The fix is the report, never "insert harder" — see
decision 0008; `test/drag_drop_scan_resume_test.dart` pins both states.

## "The head batch is in the database but not at the top"

The rows, the placement and the stored block sequence can all be right while the
queue still shows the batch in the middle. The generation also stores an
`element_order` permutation for Virtual Media (a merged row sits where its
totals belong), and it used to be computed over the WHOLE queue: on a custom
queue that re-sorts the head/middle/tail blocks back into the base order. Two
tells:

- only VM users see it (without a merged group no permutation is stored);
- the database proves the placement: `scenario_explicit_items.placement = 'head'`
  and the build's block sequence starts with the batch, while decoding the same
  build's `element_order` puts those ranks near the end
  (`SharedIndexCodec.decodeElementOrder`).

Fix the permutation's key (decision 0013), never the placement and never the
blocks.

