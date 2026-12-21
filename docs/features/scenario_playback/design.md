# Playback Scenario queue order - design

## Surface targeting

A scenario surface (queue / sources / browse / preview / search) addresses a
`ScenarioSurfaceTarget { foreground, background }` instead of reading the global
`activeScenarioId`. `resolveScenarioSurfaceId` maps the target to its workspace
(the foreground's active scenario, or the paired 副音 workspace) and
`ensureScenarioSurfaceId` lazily creates the background one. Every write a
surface makes is id-explicit (`...For(scenarioId, ...)`), so a 副音 panel can
never mutate the foreground's scenario. Temporary page state (override page,
browse seed, preview id/return mode, manager-entered flag) is stored per target
in `ScenarioBrowserStore`, so a concurrently mounted dock and popup do not
switch each other's page.

`ScenarioSurfacePolicy` carries the explicit CLOSED capability list of an
instance (parity when empty); `ScenarioQueueBinding` answers the rest of the
instance data a shared queue needs (page source, current row, tap transport,
row decoration, save workspace). See ADR 0017 and background-playback ADR 0034.

The target is read, not inferred: the order menu's mutation comes from the
addressed scenario's own order state (`planScenarioOrderChoice`), its
sort-value label and repeat wrap read the addressed scenario, playable rows on
a background-target surface route through `playBgResolvedItem`, and a
background preview's current-item highlight reads the 副音 store's current
file. A surface never consults the foreground's active scenario for any of
these. See ADR 0019.

## Data model

`scenario.keep_queue_order` (BOOLEAN, default 1) is a Definition preference. It
travels with save/load/override/import exactly like `sourceInternalFirst`.

`scenario_sources.placement` and `scenario_explicit_items.placement` are nullable
`ScenarioPlacement { head, tail }` text enums. NULL is the ordinary middle block.
They are written by the placement-aware append paths and copied with the rows.

`PlaybackOrder` gains `custom`. It is scenario-only; tag playback never writes
it and treats it exactly like `sequential`.

## Resolution

`_buildSegments` receives the effective order. Outside custom it leaves every
segment's placement null and builds one explicit segment (the pre-v55 shape).
Inside custom it builds one segment per explicit bucket and tags sources with
their stored placement.

`_collectBaseItems` collects each segment into its bucket, drops unavailable
items into the placeholder list, sorts each bucket with the existing
`ScenarioOrderComparator`, and concatenates `head + middle + tail`. A bucket that
consists of exactly one source segment is not re-sorted (its provider already
enumerates the shared order). Placeholders are still appended last, so a missing
pinned file cannot jump ahead of real media.

The custom base is the scenario's `sortField`/`sortDirection`. `setCustomOrder`
normalises the direction to ASC when leaving shuffle, mirroring
`baseDirectionOf`.

## Index publication

`buildQueueIndex` writes a generation only when the persisted shape reproduces
the walk exactly; otherwise it publishes nothing and the reads use the legacy
walk with its in-memory stream cache. `ensureQueueIndex` caches the zero answer
per signature, so a scenario the representation cannot express is not re-walked
on every page. The definition signature mixes the order flag, so leaving or
entering the custom mode invalidates the cached answer.

A generation is its blob PLUS the `scenario_queue_builds` meta row every read
resolves (`currentBuildId`). Both are committed in ONE transaction — blob, then
the meta row, then the eviction of the previous generations (decision 0012) — so
a reader either resolves a generation it can actually serve or resolves nothing.
A failed blob write rolls the publication back and drops the scenario's stale
generation together with its stored signature.

## Drop zones

`resolveDropZone` takes the local X/Y plus the target width/height. The vertical
split is `clamp(dropAppendPercent, 10, 90)`; the default is 35. Inside the strip
`x < 0.35` is head, `x < 0.65` is middle, otherwise tail. Unknown dimensions
degrade to override. `DragDropZone` carries the head/tail placement; the drop
handler passes it to `ScenarioAppendActions.appendToDefaultScenario`.

The append action switches to custom when it receives a placement, adds the
files and folders with that placement, and signals a re-resolve plus an in-place
queue re-fetch. The menu path sets `defaultToTailInCustom`, which only has an
effect when the scenario is already custom.

## Invariants

- A concrete sort field always means `order = sequential`.
- A head/tail block is a sequence of APPEND BLOCKS ordered by recency: newest
  first at the head, newest last at the tail. Rows inside one append block follow
  the base comparator (decision 0009).
- One append action is one block: a folder source, or one explicit batch keyed by
  `batch_id`; the `created_at` second is only the legacy fallback for rows
  written before a batch id was stamped (decision 0015).
- The middle block is one globally base-sorted block; placements never apply
  outside the custom order.
- Placeholders remain the final segment of the queue.
- A generation's blob and its build-meta row become visible together (decision
  0012): no read ever resolves a `currentBuildId` whose blob is missing.

## Persisted index shape

The derived queue index stores one of three shapes, chosen by the queue's
structure: a single storage's membership bitmap, a global interleave of several
streams, or (custom order) an ordered list of append blocks — a source bitmap, an
inline explicit batch, or the middle's merged interleave, concatenated in queue
order (decision 0011). The read side walks rank → accepted virtual slot → block →
local entry, so a page costs O(pageSize) once the generation exists. The custom
shape is only written when every block's rows can be expressed exactly; otherwise
the build refuses the blob and the reads fall back to the walk.

## Share rows

A row's DB identity is its storage-relative path; only the storage record knows
the base is a UNC share (`\\server\share`). `mediaNodePlayableUri` rebuilds the
address the path codec must drop: when the base is a share it emits
`//server/share/…`, matching the row against the base case-insensitively so an
absolute (base-inclusive) row keeps its spelling and a relative one is prefixed
with the base. A mapped drive base (`Z:`) is untouched, because it already
carries a root. The rewrite is derived at read time — no row and no canonical DB
path ever stores the `\\` head (decision 0006).

That address is not the last stop: `Player.open` sanitizes every local URI with
`safe_local_storage.addPrefix`, which adds `\\?\` for long-path support. The
prefix is only legal in front of a drive path; in front of a share it produces
the invalid `\\?\\\server\share\…` and libmpv reports "Invalid argument". The
sanitizer's share guard is therefore part of the contract: a `//server/share`
address must survive it as `\\server\share\…` (decision 0007). The drive path
keeps its `\\?\` head, which is what the sanitizer exists for.

## Append feedback

Both append entry points share one report: `appendToDefaultScenarioWithFeedback`
measures the resolved queue total of the TARGET workspace before and after the
append and shows `showAppendFeedbackDialog`. A drop band passes its
head/middle/tail placement through, and the drop's own scan gate is already
settled, so the report never re-prompts.

The report reads the queue, not the write: re-adding an explicit row is an
upsert on `UNIQUE(scenario_id, storage_id, path)`, so the total does not move.
That is the state the dialog has to name, because an unchanged counter with a
list of "new" names is exactly how a successful append gets reported as a
broken one (decision 0008).

## VM element order

The stored generation is the BASE order plus, when Virtual Media merged
anything, an `element_order` permutation on the element axis: a merged row is
one element and must sit where its TOTALS belong. `_elementOrderFor` sorts by
`(base comparator on the displayed key, base rank)`.

A custom queue is a block sequence, not a sort, so the build also derives
`blockOfRank` (accepted stream rank → append block, placeholders in a trailing
bucket) and the key becomes `(block index, comparator, base rank)`. Inside a
block a merged row still sorts by its totals; across blocks the pinned batches
keep the head/middle/tail shape (decision 0013). A non-custom build passes no
`blockOfRank` and keeps the historical whole-queue permutation, which is a
no-op on an already sorted view.

`rankAtOrdinal` / `elementIndexOfRank` / `resolveItemAtIndex` all read the same
permutation, so the page, the ordinal seek and the locate agree by construction.
The legacy walk keeps the block order without the totals permutation, which is
recorded as an accepted gap in `tasks.md`.
