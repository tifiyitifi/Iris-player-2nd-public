# 0025 - The Sub Audio workspace owns scenario sources

- Date: 2026-12-10
- Status: accepted
- Private history: working tree (2026-12-10)
- Superseded by: 0033 (the source set is now an explicit mode; the "no user-defined 副音 source set this round" scope is lifted)

## Context

副音 was pinned to the reserved 「副音备选」tag's VIEW: the background
workspace carried only position/repeat state, and the candidate pool called
`TagViewResolver` with `ignoreScenario: true`. That made the tag the whole
content model: a foreground source that is not a tag view (a folder, a single
file, another tag) could never reach 副音, and the workspace could not describe
its own queue.

The product now treats 副音 as a second instance of the SAME scenario
mechanism as the foreground. It needs a real source set, with the reserved tag
as one default source instead of a bypass, while the UI stays unchanged (no
per-副音 source editor this round).

## Decision

- The 副音 workspace OWNS source rows. Its default set is:
  1. the reserved `TagSystemKind.backgroundVoiceCandidate` tag, and
  2. a SOURCE-LEVEL mirror of the paired foreground workspace's source rows.
- "Copy the foreground" copies ROWS: path sources keep `(storageId, path,
  recursive)`, tag sources keep their tag identity, and head/tail placement is
  mirrored too. The mirror is resolved on the 副音 side by the normal scenario
  resolver; it never reads the foreground's resolved items or its tag view.
- Reconciliation is keep-tag/rebuild-mirror: the reserved tag row survives,
  the other rows are deleted and the mirror is re-added, and nothing is written
  when the ordered row identities already match. No new column, no schema bump
  (`scenario_sources` already stores tag identity since v56).
- An unresolved foreground workspace (legacy install, first boot) degrades to
  the tag row only; a foreground workspace with zero sources leaves exactly
  the tag row.
- A tag row identical to the reserved tag is mirrored at most once.
- There is no user-defined 副音 source set this round.
- `withVmOverlay: false` stays: the 副音 queue is real single files.

## Consequences

- `ScenarioKind.background`'s content contract changes: its CONTENT is a
  scenario source set, and the reserved tag is one source among others rather
  than a hard-wired view. `ScenarioKind.background`'s doc comment is updated.
- The 副音 queue gains the foreground's source vocabulary: folder, single
  file and tag membership.
- The pool cutover (resolving the queue through this source set instead of the
  tag view) is the next step of `tasks.md`; until it lands the pool still
  reads the tag view, so both descriptions agree on the reserved tag.
- `POOL-1` is superseded once the cutover lands. ADR 0002's tag-view-only
  premise is superseded by this record; its no-VM-merge rule stands.

## Rejected alternatives

- Reading the foreground's tag view for the 副音 queue. It couples 副音 to the
  foreground's view state and cannot express folder sources at all.
- Copying resolved items instead of source rows. A snapshot goes stale on the
  next scan or tag edit and loses paging.
- A `mirrored` flag column on `scenario_sources`. A schema bump for
  information the identity diff already reconstructs.
- A user-facing 副音 source editor this round. The default set is the whole
  requirement; the editor is a later product decision.
