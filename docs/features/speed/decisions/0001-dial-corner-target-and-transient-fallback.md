# 0001 - The ring dial corner follows Z semantics with a transient fallback

- Status: accepted
- Date: 2026-11-28

## Context

The ring dial's top-right speed corner toggled between 1.0x and
`state.transientRate`, the value set by the top-region long press. On desktop,
the Z key toggles between 1.0x and `rateBeforeReset`, the last explicitly chosen
regular rate. A phone has no X/C keys, but its bottom-region long-press gesture
still writes the regular rate, so the two values are genuinely different.

Options considered:

1. Keep reading `transientRate` (status quo).
2. Use `rateBeforeReset` only (strict Z parity).
3. Use Z semantics when a regular rate is remembered, and fall back to the
   transient rate on a fresh install.

## Decision

Use option 3, in this order:

```
rate != 1.0                  -> 1.0
rateBeforeReset != 1.0       -> rateBeforeReset
otherwise                    -> transientRate
```

The corner applies its target with a no-memory setter: a tap must never copy the
transient fallback into `rateBeforeReset`, or a temporary speed would be served
back as a regular choice (and a later long press would stop affecting the
fallback).

The tradeoff is disclosed in the in-app known-issues dialog. The reason for the
fallback is that option 2 leaves a dead control on a fresh install, while the
control's primary job is a one-tap return to 1.0x.

## Consequences

- The corner is Z-equivalent for every user who has ever set a regular rate.
- A fresh install can still use the corner as a quick 1.0x / 2.0x toggle.
- The corner hint describes the target, not the current rate.
- The resolver is pure and unit-tested; the widget only wires it to the store.

## Rejected

- **Strict Z parity**: a fresh install has nothing to restore, making the
  control inert.
- **Status quo**: conflates two different speeds and makes the bottom-region
  gesture's custom rate unreachable from the dial.
- **Promoting the fallback into `rateBeforeReset`**: would permanently change
  the regular memory from a temporary speed and break the isolation rule.
