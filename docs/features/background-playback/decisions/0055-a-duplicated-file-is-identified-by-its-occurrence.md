# 0055 - A duplicated file is identified by its occurrence

- Status: accepted
- Date: 2026-12-19

## Context

The duplicate policy can put one file in a queue twice. The 副音 queue binding
identified the current row by media key alone (`rowOwnsCurrent`) and located it
with the pool's first match (`currentGlobalIndex`), and the preview highlight
compared a uri-aware queue key against a path-only row key. Two copies both
looked current, the follow position was the first copy, and a SAF row never
highlighted.

## Decision

The current row of the 副音 queue is the window slot (`queueWindowStart +
currentIndex`) when the runtime sounds its natural entry - the slot is what
tells copies apart; the pool lookup stays only for a mapped segment, which has
no stable slot. A resolved row's media key is computed in the same space as the
queue's (`backgroundResolvedMediaKey`, uri fallback included).

## Consequences

- Exactly one copy of a duplicated file is highlighted.
- The global follow position is the copy the runtime is actually on.
- A SAF single pick matches its queue entry.
