# 0008 - A tag update takes only the definition fields

- Status: accepted
- Date: 2026-12-18

## Context

`video_tags.membership_revision` is a monotonic counter bumped in the same
transaction as every membership write. The persisted scenario queue generation
includes it in its signature, so a bump invalidates a cached queue.

The tag edit dialog saves `tag.copyWith(...)` on a tag object captured when the
dialog opened. The DAO wrote the WHOLE row, so that save also wrote the old
counter back - a decrease. A membership write in between (another window, a
tag command, a retention sweep) was then invisible to the signature, and the
old generation could be served again. The same full-row write could roll back
a uuid changed by a concurrent import.

## Decision

A tag UPDATE writes only the definition columns (name, description,
retention, resume window, system kind, uuid, created at). The
`membership_revision` column is never part of an update - only
`bumpMembershipRevision` writes it - and the repository keeps the stored uuid
unless the caller explicitly asks to adopt one (a transfer import restoring an
identity).

## Consequences

- A stale dialog snapshot cannot move the counter backwards or revert an
  imported identity.
- Import code that must restore a uuid passes `adoptUuid: true` explicitly.
- Inserts still carry the full row (a new row starts at revision 0).
