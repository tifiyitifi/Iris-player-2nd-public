# 0010 - An append reveals the end it landed on

Status: accepted

## Context

Decision 0008 made an append report how the queue changed ("N → N+1, 1 new"), and
decision 0009 puts the batch at the visible end. Neither is enough on its own: a
queue view refreshes in place and keeps its page on purpose, because the same
`sourceScanRevision` signal is bumped by background scans and by the playback
duration backfill — jumping to page 0 for those snapped the list back to the
first page about a second after the user tapped a row on page 2.

So a head-pinned batch can still land outside the visible window, and the user
sees an unchanged viewport while the report says the queue grew. That reads as
"the drop did nothing".

## Decision

`PlaybackScenarioStore.notifyQueueRefetch` carries an optional, one-shot
`QueueReveal { none, head, tail }` next to the revision bump. A drop band sets it
from its zone (head band → `head`, tail band → `tail`, middle band → `none`); every
other caller keeps the default `none` and therefore the keep-the-viewport rule.

The queue data source consumes it on the revision bump, after the in-place
refresh has been resolved against the NEW total:

- `head` → page 0;
- `tail` → the page holding the last item (`(totalItems - 1) ~/ pageSize`, so an
  exact multiple does not open a trailing empty page);
- the current page already being the target is a no-op.

The hint is scoped to the scenario id it was raised for (several queue surfaces
can be mounted at once and none may eat another's hint) and expires after 20
seconds, so a reveal whose view never consumed it cannot move an unrelated later
refresh. If another navigation claimed the viewport while the refresh was in
flight, the reveal is dropped — an explicit navigation always wins.

## Consequences

- The viewport rule for ordinary content refreshes is untouched; only an append
  that asked for an end moves the list, and only once.
- The reveal is a page jump, not a row scroll: rows are dense inside a page and
  the batch starts at the page's first row at the head, so no list-controller
  work is needed.
- A reveal coming from a background drop while the user is reading another page
  will move the list. A drop is an explicit user gesture, so that is the intent.

## Alternatives rejected

- **Always jump to page 0 on a content refresh.** This is exactly the bug the
  keep-the-viewport rule fixed (the playback backfill bumps the same revision).
- **Return the appended positions from the action to the view.** The append runs
  from the drop handler, the storage browser and the library tiles; none of them
  holds the queue view's controller, and routing a position through them would
  duplicate the resolver's numbering.
- **Scroll to the first appended ROW.** Needs a list controller keyed on row
  identity, which the dense-page model and the VM merge both complicate; the
  page jump covers the reported case.
