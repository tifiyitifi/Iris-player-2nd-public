# 0003 - The dual-axis speed gesture becomes two horizontal bars

- Status: accepted
- Date: 2026-11-28

## Context

`DualAxisSpeedSelector` showed two wheels labelled V (whole, 1.0 per 120px) and
H (tenths, 0.1 per 64px). The gesture locked onto the dominant axis, so an
upward flick changed the value while a sideways flick changed a different
digit. Users read the two wheels as two adjustable bars and expected both to be
side-to-side, with up/down choosing which one is active.

## Decision

Replace the value-axis model with a selection model:

- Two horizontal bars: whole on top, tenths below.
- The tenths bar is active on entry.
- Vertical travel past a threshold selects the whole bar (up) or the tenths bar
  (down). Vertical travel never changes the value by itself.
- Horizontal travel adjusts the active bar: 64px = one step, 0.1 on the tenths
  bar and 1.0 on the whole bar, applied to the same linear `speedStops` index so
  tenths carry into whole and a whole step preserves the tenths digit.
- Switching bars re-anchors both axes, so the value does not jump.
- `singleAxis` keeps horizontal 0.1 only; no switching.
- Both the transient (top) and regular (bottom) windows use the same session and
  selector.

## Consequences

- A diagonal drift cannot silently change the meaning of the gesture; only a
  deliberate 48px vertical move switches rows.
- The selector must highlight the active bar, or the user cannot tell which
  horizontal slide will do what.
- The transient window must open on a deliberate vertical move too, or the
  user cannot see the bars they are switching.
- Axis-hysteresis code and its tests are retired; row switching uses a
  re-anchored threshold instead.

## Rejected

- **Keep V/H value axes and only relabel the UI**: the gesture would still
  contradict the picture.
- **Independent tenths wheel that clamps at 9**: breaks the established
  1.9 -> 2.0 continuation and would need a different index model.
- **Toggle rows on every vertical step without direction**: dragging up and
  back down would not reliably return to the intended row.
