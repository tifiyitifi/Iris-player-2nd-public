# 0022 - A source row heals its tag identity pair

- Status: accepted
- Date: 2026-12-19
- Extends: tag_source 0003

## Context

A tag source row stores the portable `tag_uuid` and a local `tag_id` cache,
under the unique index `(scenario_id, tag_id)`. `addSource` matched rows by
`sourceIdentityKey` (uuid first) and only healed a missing uuid. Two failures
followed: a row holding the local id under an absent uuid made the next add
insert the same id and throw on the unique index; and a uuid match left a stale
local id behind after the tag row was re-created.

## Decision

The tag id is part of the row's identity, not just a payload: a row already
holding the requested local id is the same tag and is converged on instead of
inserted again. When a row is matched by uuid or id, the other half of the pair
is healed too - unless another row already owns that value (the unique indexes
forbid a duplicate), in which case the row is left untouched.
