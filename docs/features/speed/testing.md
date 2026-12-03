# Speed - testing

## Gate table

| Gate | Command | Device |
| --- | --- | --- |
| Pure dial target | `flutter test test/speed_dial_toggle_test.dart` | none |
| Rate memory / live commit | `flutter test test/speed_live_commit_test.dart` | none |
| Gesture session | `flutter test test/speed_gesture_math_test.dart` | none |
| Selector widget | `flutter test test/dual_axis_speed_selector_test.dart` | none |
| Ring dial widget | `flutter test test/phone_ring_dial_scrubber_test.dart` | none |
| Known issues | `flutter test test/known_issues_dialogs_test.dart` | none |
| Rule register | `pwsh -NoProfile -File scripts/check-speed-rules.ps1` | none |
| Analyzer | `flutter analyze` | none |
| Full suite | `flutter test` | none |

## What each gate proves

- `speed_dial_toggle_test` - the three dial target branches and the no-op.
- `speed_live_commit_test` - transient changes never touch `rateBeforeReset`;
  the release restores the base rate and persists once.
- `speed_gesture_math_test` - the two-bar session: default row, 0.1 / 1.0
  steps, up/down switching without value jumps, carry, bounds, single axis,
  and the window-open threshold.
- `dual_axis_speed_selector_test` - two horizontal bars render and the active
  row is highlighted.
- `phone_ring_dial_scrubber_test` - the corner's visible target and its tap.
- `known_issues_dialogs_test` - the dial fallback is disclosed to the user.

## Device checks (`M` rows)

| Step | What to do | Expected |
| --- | --- | --- |
| `M:dial corner toggle on a phone` | Set 1.5x with a bottom-region long-press slide, return to 1.0x, then tap the ring dial speed corner. | It goes to 1.5x, then back to 1.0x. A top long press at 2.0x does not change this target. |
| `M:speed bars on a phone` | Long-press the top region and slide right; then slide up and right; then slide down and right. Repeat the same sequence with a bottom-region long press. | In both windows: right slide changes tenths; up selects whole and right slide changes whole; down returns to tenths with no jump. |

Also verify: the transient playback rate follows the finger while held and
restores on release; the in-app Known issues dialog lists the dial fallback.
