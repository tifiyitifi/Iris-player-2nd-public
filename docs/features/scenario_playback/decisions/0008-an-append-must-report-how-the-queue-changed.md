# 0008 - An append must report how the queue changed

Status: accepted

## Context

A drop in the top strip's append bands added its files and told the user
nothing: `appendToDefaultScenario` bumps the definition and the queue refetch
signal, but only the menu/library variant showed the before/after dialog. The
appended explicit rows land at the queue head or tail (custom order), so the
page the user was reading did not visibly change either, and re-dropping the
same selection is an upsert no-op on `UNIQUE(scenario_id, storage_id, path)`.
The observable result of a successful append, a repeat append and a filtered-out
drop was identical: an unchanged list. It was reported as "adding does not
work", while the database, the media nodes and the queue had all accepted the
items.

## Decision

`appendToDefaultScenarioWithFeedback` is the only append entry that reaches a
user, and both entry points use it:

- the drop bands pass their head/middle/tail placement through (and their own
  scan gate is already settled, so the report never re-prompts);
- the menu/library path keeps its tail policy.

The dialog reports the resolved queue total of the target workspace before and
after the append. When the totals are equal it states that the queue did not
change ("already in the queue") and does not list the items under "new items" —
the dialog must never claim work the queue refused. A drop whose content was
entirely filtered out by the browse media scope reports that nothing was added
instead of returning silently.

## Consequences

- Every append produces exactly one dialog, on the workspace it actually
  targeted.
- A repeat append is still an upsert no-op (no duplicate row), but it is now
  legible: the count stands still and the dialog says why.
- The queue view itself still refreshes in place without moving the viewport, so
  an appended block outside the visible page is only communicated by the report
  (scrolling to it remains an accepted gap, see tasks.md).

## Alternatives rejected

- A transient snack bar: the project forbids SnackBar for feedback; a dialog is
  the established pattern for append results.
- Only reporting when something new landed: silence then means both "already
  there" and "the drop was dropped", which is the ambiguity being removed.
- Jumping the queue to the appended block on every append: it fights the
  keeping-the-viewport rule for content refreshes and needs list-controller
  work; it is tracked as open work instead.
