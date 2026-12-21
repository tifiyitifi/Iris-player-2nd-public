# Gesture regions - requirements (EARS)

One requirement per sentence. The case register in `rules.md` holds the
observable behaviour; `design.md` holds the mechanism.

## Configuration

- GR-1: When the user opens a double-tap region in the region editor, the system
  shall offer the region's actions and a checkbox that enables the single-tap
  guard.
- GR-2: When the guard is switched on for the first time, the system shall
  default its window to ten seconds.
- GR-3: The system shall expose the window as three hour / minute / second
  wheels and shall refuse to save a fully zero 0 h 0 min 0 s window.
- GR-4: The system shall store the guard switch and window per region, beside
  the region's rect and action.

## Runtime

- GR-5: When Flutter confirms a double tap whose hit lands in a guard-enabled
  region, the system shall arm a single-tap lock for exactly that region's
  normalised rect and the configured window.
- GR-6: While the lock is active, the system shall ignore a single tap whose
  position falls inside the armed rect.
- GR-7: The system shall not ignore a single tap whose position falls outside
  the armed rect.
- GR-8: The system shall keep double-tap recognition and its action working
  while the lock is active.
- GR-9: When another confirmed double tap lands in the same region, the system
  shall restart the window from that moment.
- GR-10: The system shall keep the armed window in memory only; it shall not
  persist it across an app restart.

## Guide

- GR-11: When the gesture guide renders a double-tap region whose guard is
  active, the system shall show the guard window next to the region.
- GR-12: When a double-tap region has no active guard, the system shall show no
  guard note.

## Compatibility

- GR-13: When an older stored region has no guard fields, the system shall load
  it with the guard off and the default window.
- GR-14: When the user drags a split line, the system shall keep each region's
  guard configuration on the cell that inherits the old region.

## Defaults and migration

- GR-15: The system shall ship the double-tap seek regions with the guard on and
  the default window.
- GR-16: When a stored layout predates the guard, the system shall arm the guard
  on its seek regions once and persist a marker that the migration ran.
- GR-17: When the migration marker is set, the system shall never re-arm a seek
  region the user turned off.

## Copy

- GR-18: The system shall write the guard window with its units (for example
  `10 秒`), never as a clock-style `mm:ss`.
- GR-19: When an already-migrated layout still stores the previous ten-minute
  default, the system shall correct seek guard windows to ten seconds once and
  persist a marker, leaving any other stored window untouched.

## Side-pan partition

- GR-23: The system shall ship the side profiles' vertical-pan layout across
  the full screen width, giving the strip nearest the screen centre to the
  nearest function: brightness on the right profile, volume on the left.
- GR-24: When a stored side profile still carries the first release's
  dead-zone partition, the system shall replace it with the current one once
  and persist a marker; a customised layout shall survive.
