# 0004 - Desktop keyboard exact stepping belongs to the window feature

- Status: superseded by 0005
- Date: 2026-12-01
- Superseded by: 0005

## Context

The PotPlayer-aligned keyboard gained two strict tiers on top of the keyframe
arrows: Alt+Left/Right (exactly one second) and Alt+Shift+Left/Right (the
configured base step). The behaviour lives in
`lib/features/windows/desktop_keyboard/` and is only reachable on desktop, but
it had no register row and no decision record.

A strict step is not the same seek as the keyframe tier: it must land on the
requested time, it must keep its burst accumulator while a held key repeats,
and its landing is authoritative for the persisted position (the exact target
was on screen, unlike a keyframe landing).

## Decision

The window feature owns the desktop keyboard register (`KEY-*`). A strict step:

- binds Alt+arrow to a fixed one-second tier and Alt+Shift+arrow to the
  configured base step, both repeatable while held;
- stays exact on both backends (`step-exact` on fvp/media_kit) and therefore
  persists the requested target, not the pre-seek sample;
- keeps the accumulator across a rewind, and the Sub Audio control target gets
  the same accumulator (a view rebuilt per control event must not lose it).

## Consequences

- `KEY-1..4` in `rules.md` pin the bindings, the fixed tier, the held-key
  accumulation (foreground and Sub Audio) and the tail persistence.
- A future keymap or seek change must update those rows.
- `scripts/check-window-rules.ps1` resolves the new tokens; it stays the gate.
