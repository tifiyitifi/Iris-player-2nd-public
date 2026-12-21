# 0012 - A tag source's origin is read from its membership

- Status: accepted
- Date: 2026-12-19
- Extends: 0002

## Context

The derived queue index stores only a media node id per row, so a read-back
row reconstructs its `OriginReference` by re-reading the scenario sources and
matching the node's storage/path against each source. A tag source's parent
row has an empty storage and path by design: it could never match, so a row
that came from a tag lost its origin and the queue's "Skip from source"
action silently disappeared.

## Decision

The reconstruction treats a tag source's membership as its containment rule:
the tag's active member node ids are read once per page and a row whose node
id is a member gets that source's origin. The source loop keeps its order, so
a path source that precedes the tag still wins exactly like the legacy
segment order.

## Consequences

- Tag-sourced queue rows carry their origin again.
- The reconstruction costs one membership read per tag source per page (the
  resolver was already reading membership for the resolve itself).
