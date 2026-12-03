# Gravity orientation - testing

## Gate table

| Gate | Command | Device |
| --- | --- | --- |
| Unit + widget (feature) | `flutter test test/gravity_orientation_request_test.dart test/gravity_orientation_channel_test.dart test/gesture_editor_orientation_test.dart test/video_transform_panel_test.dart` | none |
| Settings parity | `flutter test test/settings_parity_test.dart test/settings_text_coverage_test.dart test/settings_binding_residue_test.dart` | none |
| Transfer policy | `flutter test test/transfer_platform_test.dart` | none |
| Rule register | `pwsh -NoProfile -File scripts/check-gravity_orientation-rules.ps1` | none |
| Analyzer | `flutter analyze` | none |
| Full suite | `flutter test` | none |

## What each gate proves

- `gravity_orientation_request_test` - the six mapping rows, and that the store
  write flips only the gravity flag.
- `gravity_orientation_channel_test` - a sensor request sends the exact Android
  wire name; a legacy request never touches the channel and still calls
  `SystemChrome`; a rejected assignment or a missing channel is swallowed.
- `gesture_editor_orientation_test` - the gesture-region editor forces
  landscape and restores through the same writer, keeping the sensor source
  (it does not fall back to `SystemChrome`/`FULL_USER`).
- `video_transform_panel_test` - the row is mobile-only, writes the app setting,
  and survives "Reset all".
- `settings_parity_test` - the Play/Android row list and the default parity
  (`followGravityOrientation` defaults to true).
- `transfer_platform_test` - the field is stripped from a desktop import.

## Device checks (`M` rows)

Run on an Android phone, once per backend (the backend does not matter, but the
release build must be checked).

| Step | What to do | Expected |
| --- | --- | --- |
| `M:rotation lock on a phone` | Lock the system rotation to portrait. Open a video. Turn the phone to landscape. Then turn it 180 degrees. | The app enters landscape and the picture stays upright in both landscape directions. |
| `M:switch off on a phone` | Turn the gravity switch off in Settings. Repeat the step above. | The app respects the portrait lock again. |
| `M:panel entry` | Open More -> picture adjustment. | The gravity row is present, reflects Settings, and "Reset all" does not change it. |

Also verify: with the switch on and the phone held portrait, opening the app
does not flicker between portrait and landscape; the rotate button in the player
still toggles portrait/landscape.
