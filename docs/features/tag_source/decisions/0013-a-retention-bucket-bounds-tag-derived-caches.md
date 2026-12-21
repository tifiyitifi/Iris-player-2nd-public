# 0013 - A retention bucket bounds tag-derived caches

- Status: accepted
- Date: 2026-12-19
- Extends: 0004, 0005

## Context

The tag member cache and the persisted queue generation were keyed on the
membership revision, the per-storage media epoch and the browse scope. A
member can also EXPIRE by the tag's retention window with none of those
moving: an idle app kept serving the expired member until a restart or a
sweep.

## Decision

Both keys include a coarse wall-clock bucket (one minute,
`tagExpiryBucketOf`). After it rolls, the next read re-resolves and drops the
expired rows. The clock is injectable in the provider and the resolver so the
roll is testable without waiting.

## Consequences

- Expiry is honoured within one bucket without any new write.
- A scenario with a tag source may rebuild its queue at most once per bucket
  - the price of correctness without tracking every member's expiry instant.
