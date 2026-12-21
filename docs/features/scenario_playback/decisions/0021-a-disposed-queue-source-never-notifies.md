# 0021 - A disposed queue source never notifies

- Status: accepted
- Date: 2026-12-19

## Context

`PagedScenarioMediaDataSource.fetchPage` awaits a scenario resolve and a
redundant-explicit pass, then notifies. `dispose()` cancelled the
subscriptions but did not invalidate an in-flight fetch, so its continuation
called `notifyListeners()` on a disposed notifier - a debug assertion, and in
release a write to a dead page. Store events delivered between the cancel
request and its completion had the same hole.

## Decision

`dispose()` sets a `_disposed` flag and bumps the fetch generation. Every async
continuation (page fetch, store/tag/binding listeners, the tag-name lookup)
checks it before mutating state or notifying.

## Consequences

- A page that is gone is never touched again.
- The generation check keeps its existing job (a newer fetch owns the state).
