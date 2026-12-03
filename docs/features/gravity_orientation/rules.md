# Gravity orientation - rule register

The normative cases. `spec.md` owns the requirement; this file owns the case
that holds it. `design.md` holds the mechanism behind a rule.

Columns:

- **Case** - the situation, in one line.
- **Evidence** - what the row has to show for the behaviour to be allowed.
- **Behaviour** - what the feature must do. Normative.
- **Why** - the reason this is a rule.
- **Coverage** - `;`-separated tokens in one cell:
  - `F:<file>#<test name>` - a literal test in `test/<file>.dart`; it must fail
    when the rule breaks. `scripts/check-gravity_orientation-rules.ps1` resolves
    every token.
  - `F:<file>` - a file-level fallback for parameterised or generated tests.
  - `D:<nnnn>` - the governing decision record.
  - `M:<step>` - a human device check named in `testing.md`.
  - `-:<reason>` - deliberately not held by an executable test.

A rule that stops being true is **superseded**, not deleted.

## SWITCH - the persisted flag

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GO-1 | Settings row | Play tab, Android | THE SYSTEM SHALL offer `app.followGravityOrientation` in Settings -> Play on Android | the switch must be discoverable without a video open | `F:settings_parity_test#Play tab on android covers every legacy row`; `D:0001` |
| GO-2 | Default ON | A fresh state | WHEN the state is fresh, THE SYSTEM SHALL default `followGravityOrientation` to ON | the reported annoyance is the default experience, so the fix must be the default | `F:settings_parity_test#declared defaults match @Default values byte-for-byte` |
| GO-3 | Persisted setting | Meta rows | THE SYSTEM SHALL persist the switch through the metadata settings stack, not the picture-adjustment session | a window preference must survive a restart | `F:gravity_orientation_store_test#the store write flips only the gravity flag`; `D:0001` |

## MAPPING - mode plus switch

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GO-4 | Legacy path when OFF | Same requests as before | WHEN the switch is OFF, THE SYSTEM SHALL resolve to the pre-existing requests (`device` deferred, `landscape`/`portrait` via `SystemChrome`) | turning the feature off must restore the old behaviour exactly | `F:gravity_orientation_request_test#the switch off keeps the legacy orientation requests` |
| GO-5 | Sensor path when ON | Sensor variants | WHEN the switch is ON, THE SYSTEM SHALL resolve `device`/`landscape`/`portrait` to full-sensor/sensor-landscape/sensor-portrait | this is what makes the second landscape direction reachable under a rotation lock | `F:gravity_orientation_request_test#the switch on upgrades every mode to its sensor variant`; `D:0001` |

## APPLY - the single writer

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GO-6 | Sensor request uses the channel | `iris/orientation` | WHEN a sensor request is applied, THE SYSTEM SHALL send its wire name to the Android channel | Flutter cannot express `SENSOR_*` through `SystemChrome` | `F:gravity_orientation_channel_test#a sensor request sends the Android sensor mode` |
| GO-7 | Legacy request skips the channel | `SystemChrome` only | WHEN a legacy request is applied, THE SYSTEM SHALL use `SystemChrome` and SHALL NOT touch the channel | two writers would race and the last one would win | `F:gravity_orientation_channel_test#a legacy request uses SystemChrome and never the channel` |
| GO-8 | Best effort | Assignment fails | IF the Android activity cannot apply the request, THEN THE SYSTEM SHALL keep running with the current orientation | an orientation failure must never crash playback | `F:gravity_orientation_channel_test#a rejected assignment is swallowed as best effort`; `F:gravity_orientation_channel_test#a platform without the orientation channel is swallowed`; `M:rotation lock on a phone` |
| GO-17 | Editor force and restore | Gesture-region editor forcing landscape | WHEN the editor forces landscape, THE SYSTEM SHALL force and restore through `AppOrientationApplier`, restoring the resolved runtime/gravity request | a second writer would silently downgrade the sensor mode and the user's axis lock | `F:gesture_editor_orientation_test#forces landscape and restores through the single writer`; `F:gravity_orientation_request_test#forcing landscape keeps the gravity source`; `D:0002` |

## PANEL - the picture-adjustment entry

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GO-9 | Mobile only | Android panel | THE SYSTEM SHALL show the gravity row in the picture-adjustment panel on mobile and SHALL hide it on desktop | the control would be a no-op on desktops | `F:video_transform_panel_test#the gravity switch appears only on mobile` |
| GO-10 | Writes the same flag | One store field | WHEN the panel switch is tapped, THE SYSTEM SHALL write the same persisted flag as Settings | two write paths would drift | `F:video_transform_panel_test#the gravity switch writes the app setting` |
| GO-11 | Outside the session reset | Reset all | WHEN the picture adjustment resets all, THE SYSTEM SHALL leave the gravity switch unchanged | the row is global; the panel's other controls are session-only | `F:video_transform_panel_test#reset all leaves the gravity switch alone` |

## TRANSFER - settings export/import

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GO-12 | Mobile-only field | Desktop import | WHEN an Android file is imported on desktop, THE SYSTEM SHALL drop `followGravityOrientation` | the desktop has no gravity orientation | `F:transfer_platform_test#android file -> windows keeps common, skips mobile-only` |

## DEVICE - checks that need a real phone

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GO-13 | Rotation lock | Locked portrait | WITH the system rotation lock on portrait, WHEN playback is open and the phone is turned to landscape, THE SYSTEM SHALL rotate to landscape | this is the exact complaint the feature exists for | `M:rotation lock on a phone` |
| GO-14 | Both landscape directions | 180-degree flip | WITH the switch ON and the app in landscape, WHEN the phone is turned 180 degrees, THE SYSTEM SHALL flip the picture upright | the old `USER_LANDSCAPE` path could not do this | `M:rotation lock on a phone` |
| GO-15 | OFF restores the lock | Legacy behaviour | WHEN the switch is OFF, THE SYSTEM SHALL respect the system rotation lock again | the switch must be reversible | `M:switch off on a phone` |
| GO-16 | Large screens | Android 16 tablet | ON a display whose smallest width is at least 600dp, THE SYSTEM MAY ignore the request because Android 16 drops orientation restrictions there | document the gap instead of pretending it works | `-:accepted gap, see tasks.md` |
