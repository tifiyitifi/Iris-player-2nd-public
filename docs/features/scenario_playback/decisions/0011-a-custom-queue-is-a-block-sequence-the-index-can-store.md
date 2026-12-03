# 0011 - A custom queue is a block sequence the index can store

Status: accepted

## Context

Decision 0004 made the custom order refuse the persisted derived index. The
reason was structural: a `SingleBaseOrder`/`MultiBaseOrder` blob stores one
sequence whose per-storage ranks must increase monotonically, and the custom
order interleaves whole append blocks whose ranks restart at the next block
(block A's rows can sort after block B's inside the same storage). With no blob,
`resolvePage` served every page with the legacy walk: `_collectBaseItems`
resolves EVERY row (500 000 rows = ~2 500 window queries) and materializes 2-3
copies of the stream, on the UI isolate. That is why a very large custom queue
could not page.

Decision 0009 turned the custom order into an explicit block sequence (one block
per append action, newest first at the head / newest last at the tail, base sort
INSIDE a block). That shape is exactly representable: a block is either a
source's membership bitmap over that storage's shared order, a small explicit
batch, or the ordinary middle's merged interleave. Concatenating the blocks gives
the virtual space the `accepted` bitmap already indexes.

## Decision

The custom order builds and reads the persisted index like every other order, as
a sequence of blocks (`SharedIndexCodec.kindBlocks`, decision 0010's codec version
stays 4 and gains a kind):

```
blocks := [
  [slice]  orderKey, mediaRev, bitmap     // a source block (positions ascending)
  [inline] nodeId…                        // one explicit batch
  [merged] the middle interleave          // the ordinary middle
]
accepted bitmap over (blocks concatenated + placeholder tail)
```

- `buildQueueIndex` no longer refuses `PlaybackOrder.custom`; it passes the
  collected blocks to the writer.
- The read side (`_loadSharedIndex`) builds a `BlockSequenceBaseOrder`: rank →
  virtual index (`accepted` select) → block (binary search over cumulative
  counts) → local entry. A page is O(pageSize); occurrence recovery is the only
  full pass, as it already is for a merged order.
- Every shape validates before it is written: a source block must enumerate its
  storage order ASCENDING, a node must exist in it, the blocks must cover every
  real row, and the accepted bitmap must match the walk exactly. Any violation
  refuses the blob and the read falls back to the walk (never a wrong page).
- The signature (`indexFormatVersion` 6) now also mixes each row's `placement`,
  `batch_id` and `created_at`, because they decide the block order: a re-pin or a
  re-append must rebuild the generation. Bumping the version also forces one
  rebuild per scenario for the pre-existing shapes, lazily on first open.
- A blob written by this build carries a kind an older build does not know: its
  decoder throws, `_loadSharedIndex` logs and returns null, and the older build
  serves the walk. A downgrade is therefore slow, never wrong.

## Consequences

- A custom queue pages in O(pageSize) once its generation exists. The BUILD is
  still a full walk (one pass, off the hot path behind the progress mask); making
  the build avoid the walk is separate work (tasks.md).
- The middle block can mix storages, so it is stored as a merged interleave; its
  size stays ~1-2 bytes per row instead of the 4 bytes an inline list would cost.
- The custom index is only as fresh as its signature: placement/append edits are
  now part of it, so the "re-pin a row" action invalidates the generation.
- `tasks.md` no longer lists "custom queues have no persisted index" as a gap.

## Alternatives rejected

- **Keep the refusal and batch the walk instead.** Windowed fetching makes the
  walk cheaper but still O(total) per page and still materializes the stream;
  it cannot reach O(pageSize).
- **Store the custom queue as an inline node-id list.** Correct but 4 bytes per
  row for the whole queue (~2 MB at 500k), and it throws away the shared bitmap
  that already exists for a source.
- **Store one merged order per block and concatenate at read time.** Equivalent to
  the chosen shape; the extra structure buys nothing over a block list with three
  block kinds.
- **Freeze the resolved custom queue into its own table.** A per-scenario sequence
  of every row is the write amplification decision 0002 already rejected, and it
  would duplicate `media_nodes` identity.
