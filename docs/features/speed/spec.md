# Speed - requirements

One EARS requirement per sentence. The register that holds them is `rules.md`.

## Ring dial speed corner

- WHEN the current rate is not 1.0, THE SYSTEM SHALL make a corner tap set the
  rate to 1.0.
- WHEN the current rate is 1.0 and a custom regular rate is remembered, THE
  SYSTEM SHALL make a corner tap restore that remembered rate.
- WHEN the current rate is 1.0 and no custom regular rate is remembered, THE
  SYSTEM SHALL make a corner tap apply the transient rate.
- THE SYSTEM SHALL NOT let a corner tap rewrite the remembered regular rate.
- THE SYSTEM SHALL describe the corner's target rate in its long-press hint.
- THE SYSTEM SHALL list the fallback rule in the in-app known-issues dialog.

## Transient speed

- WHEN a top-region long press activates transient speed, THE SYSTEM SHALL
  apply the transient rate to playback immediately.
- WHILE the transient speed gesture moves, THE SYSTEM SHALL apply the selected
  rate to playback on every step.
- WHEN the transient speed gesture ends, THE SYSTEM SHALL restore the rate that
  was active before the hold and persist the remembered transient rate once.
- THE SYSTEM SHALL NOT write the remembered regular rate during any part of a
  transient speed hold.

## Two-bar speed gesture

- WHEN a dual-axis speed session starts, THE SYSTEM SHALL activate the tenths
  bar.
- WHILE the tenths bar is active, THE SYSTEM SHALL change the rate by 0.1 for
  each horizontal step.
- WHILE the whole bar is active, THE SYSTEM SHALL change the rate by 1.0 for
  each horizontal step.
- WHEN the finger moves up past the switch threshold, THE SYSTEM SHALL activate
  the whole bar.
- WHEN the finger moves down past the switch threshold, THE SYSTEM SHALL
  activate the tenths bar.
- WHEN the active bar changes, THE SYSTEM SHALL keep the current rate unchanged.
- WHEN a tenths step crosses a whole boundary, THE SYSTEM SHALL carry into the
  whole bar.
- THE SYSTEM SHALL keep every rate within 0.1..10.0.
- THE SYSTEM SHALL drive both the transient and the regular speed window with
  the same two-bar gesture.
- WHEN the gesture mode is singleAxis, THE SYSTEM SHALL keep horizontal 0.1
  steps only and SHALL NOT switch bars.
