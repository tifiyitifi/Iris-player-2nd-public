# Gravity orientation - open work

## Accepted gaps

- **Android 16 large screens**: apps targeting SDK 36 have their orientation
  restrictions ignored on displays with a smallest width of 600dp or more.
  Tablets and unfolded foldables therefore follow the system even with the
  switch on. Phones are unaffected. Revisit if a tablet-specific layout is
  shipped.
- **iOS**: IRIS does not ship iOS; the funnel keeps the existing mobile guard
  but no sensor path is implemented there.
- **Per-route scoping**: the switch is global. A player-only variant would need
  a restore-on-exit step and is not part of this feature.

## Follow-ups

- Consider surfacing the current effective mode (legacy vs sensor) in the
  "Screen orientation" dialog subtitle once users ask why the two settings
  interact.
- If Android ever exposes `SENSOR_*` through a Flutter API, retire the channel.
