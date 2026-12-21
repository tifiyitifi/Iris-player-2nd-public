# 0004 - The tag-source cache is keyed by the media epoch and the scope

- Status: accepted
- Superseded by: 0005 (the epoch is per storage)

## Context

`TagMembersSourceProvider` caches the resolved nodes per `(tagId, storageId)`
and invalidated only on `video_tags.membership_revision`. But a media rescan
can delete or move the nodes a tag still references without any membership
write, and the browse scope (video / audio / subtitles) can narrow the visible
types at runtime. Both left the cached list serving nodes the database no
longer has, or hiding ones the new scope would show.

## Decision

The cache key also carries the media-content epoch (`media_content_revision`,
bumped by a scan) and the scoped media-type set. The membership revision stays
in the key: a tag edit must invalidate even when no scan ran.

## Consequences

- A rescan or a scope change takes effect on the next resolution.
- A retention expiry that no sweep has deleted yet can still be served for the
  cached window; the background sweep bumps the revision when it removes rows.
- The cache stays a pure in-memory map; nothing is persisted.
