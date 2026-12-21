# 0053 - The transport hold follows the landed move

- Status: accepted
- Date: 2026-12-19

## Context

`BgTransportHold` hides a queue-move-induced pause from the fg/bg transport
mirror. `jumpTo` / `jumpToOccurrence` raised it before their guards, so a jump
that was refused (out of range, the foreground's own file, a row whose identity
moved) still armed it. The mirror then stayed suppressed until the next
explicit transport even though nothing had moved.

## Decision

A jump arms the hold only once it is certain to land: after every guard, right
before the state write.

## Consequences

- A refused or ignored jump leaves the mirror alone.
- A landing jump behaves exactly as before.
