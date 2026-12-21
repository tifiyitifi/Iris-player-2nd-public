# Gesture regions - testing

## Gate table

| Gate | Command | Device |
| --- | --- | --- |
| Model + window | `flutter test test/gesture_tap_guard_test.dart` | none |
| Defaults + migration | `flutter test test/gesture_tap_guard_defaults_test.dart test/gesture_tap_guard_migration_test.dart` | none |
| Window copy | `flutter test test/format_duration_human_test.dart test/gesture_region_settings_sheet_test.dart` | none |
| Editor sheet | `flutter test test/gesture_region_settings_sheet_test.dart` | none |
| Runtime wiring | `flutter test test/gesture_region_tap_guard_runtime_test.dart` | none |
| Guide note | `flutter test test/gesture_guide_tap_guard_label_test.dart` | none |
| Side pan layout + migration | `flutter test test/gesture_side_pan_layout_test.dart` | none |
| Gesture regression | `flutter test test/gesture_grid_topology_test.dart test/gesture_side_tap_toggle_test.dart test/gesture_dispatch_desktop_test.dart test/gesture_guide_overlay_test.dart test/gesture_editor_orientation_test.dart test/gesture_allowed_actions_test.dart` | none |
| Rule register | `pwsh -NoProfile -File scripts/check-gesture-regions-rules.ps1` | none |
| Analyzer | `flutter analyze` | none |
| Full suite | `flutter test` | none |

## What each gate proves

- `gesture_tap_guard_test` - old JSON defaults, guard predicate, per-region
  arming, expiry, re-arming, zero windows, and topology preservation.
- `gesture_tap_guard_defaults_test` - every default double-tap seek cell ships
  armed; non-seek cells and non-double-tap intents stay unarmed.
- `gesture_tap_guard_migration_test` - the pure migration arms stored seek
  cells once, normalizes a zero window, leaves non-seek cells alone, corrects
  the old ten-minute default exactly once while a custom window survives, and
  an AppStore load flips the markers while a user-disabled cell survives.
- `gesture_region_settings_sheet_test` - the double-tap sheet shows the action
  list, the checkbox and the three wheels only after enabling; the default is
  10 seconds; a zero window cannot be confirmed.
- `gesture_region_tap_guard_runtime_test` - a confirmed double tap keeps its
  action, the same rect then swallows a single tap, and the other rect still
  toggles.
- `gesture_guide_tap_guard_label_test` - an active guard draws the lock note;
  an unconfigured region draws nothing.
- `gesture_side_pan_layout_test` - the side pan partitions cover the full
  width with no `none` region (brightness inner on the right, volume inner on
  the left) and stay grid-conformant; the pure migration replaces exactly the
  old default (order-insensitive), keeps a custom layout, and an AppStore load
  flips the marker.

## Device checks (`M` rows)

| Step | What to do | Expected |
| --- | --- | --- |
| `M:rapid double taps on a phone` | Enable the guard on the left seek region (10 s). Open a video and double-tap the left region repeatedly, including deliberately late second taps. Then tap the right side. | No control-bar flash from the left region; the right side still shows / hides the bar. After the 10 s window, the left region toggles again. |
| `M:side pan strips` | Landscape, right-side profile. Hide the control panel, then swipe up / down in the strip nearest the screen centre and in the strip at the right edge. | The inner strip adjusts brightness, the right edge adjusts volume; no swipe on the strip is silent. |
