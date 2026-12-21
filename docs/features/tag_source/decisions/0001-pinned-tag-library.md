# 0001 - The tag library is a pinned browser entry, not a library row

- Status: accepted

## Context

The MediaDb tab already lists one auto-maintained system library per storage.
Tags need an entry, but a tag is not a storage path and must not participate in
library selection, rename/delete or the library sort.

## Decision

Add one pinned tile at the top of the MediaDb list. It is a widget, not a
`media_libs` row. It opens a two-level browser: level 1 is the tag list, level 2
is the tag's active members. The browser reuses `PaginatedBrowserPage` and never
calls the player's tag view or binds a scenario.

## Consequences

- No new library type, no schema change for the entry.
- The tile is hidden when tag_play is unavailable and is excluded from the
  selection id list.
- Tag content ordering (default tag-added descending, asc/desc, ordinary media
  sorts) lives in this browser, separate from the tag view's ordering.
