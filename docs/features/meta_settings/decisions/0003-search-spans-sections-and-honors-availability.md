# 0003 - Search spans every settings section and honors availability

- Status: accepted
- Date: 2026-12-21

## Context

The first search prototype filtered only the active tab. A user who is on
Play and searches for "language" gets nothing, even though the row exists one
tab away - the query is about the setting, not about the current tab.

A settings search can also leak unavailable functionality if it matches the
catalog before the platform/feature gates run.

## Decision

While the query is non-empty, the page replaces the tab view with one flat,
grouped result list built from every settings section (Play and General). A
row matches when its localized title, subtitle, group label or def key
contains the query, case-insensitively. Results use the same visibility
predicate as the detail: current platform AND `DefVisibility`. Selecting a tab
clears the query.

## Consequences

- One query finds a row regardless of the active tab.
- Hidden features stay unsearchable (the rule "unavailable functionality is
  never displayed" applies to search too).
- Matching stays local and synchronous; no index or debounce is needed for a
  catalog of ~112 rows.

## Rejected

- Per-tab search - misses every row outside the active tab.
- Matching the raw catalog and filtering afterwards - would surface rows for
  features that are unavailable, even if only for a frame.
- Fuzzy matching in the first version - substring matching is predictable and
  testable; ranking can be added without changing the contract.
