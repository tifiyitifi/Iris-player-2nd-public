# Gesture regions - rule register

The normative cases. `spec.md` owns the requirement; this file owns the case
that holds it. `design.md` holds the mechanism behind a rule.

Columns:

- **Case** - the situation, in one line.
- **Evidence** - what the row has to show for the behaviour to be allowed.
- **Behaviour** - what the feature must do. Normative.
- **Why** - the reason this is a rule.
- **Coverage** - `;`-separated tokens in one cell:
  - `F:<file>#<test name>` - a literal test in `test/<file>.dart`; it must fail
    when the rule breaks. `scripts/check-gesture-regions-rules.ps1` resolves
    every token.
  - `F:<file>` - a file-level fallback for parameterised or generated tests.
  - `D:<nnnn>` - the governing decision record.
  - `M:<step>` - a human device check named in `testing.md`.
  - `-:<reason>` - deliberately not held by an executable test.

A rule that stops being true is **superseded**, not deleted.

## CONFIG - the per-region switch

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-1 | Region sheet | Double-tap region tapped | THE SYSTEM SHALL offer the region actions and the guard checkbox together | the setting belongs to the region, not to a global page | `F:gesture_region_settings_sheet_test#the double-tap region sheet shows the tap guard and its wheels` |
| GR-2 | Default window | Guard first switched on | THE SYSTEM SHALL default the window to ten seconds | short enough to swallow a late second tap without making the region feel dead | `F:gesture_region_settings_sheet_test#the guard defaults to ten seconds when enabled` |
| GR-3 | Non-zero window | Apply with 0:0:0 | THE SYSTEM SHALL refuse a fully zero window and keep Apply disabled | a zero window is a dead setting | `F:gesture_region_settings_sheet_test#zero duration is not confirmable`; `F:gesture_tap_guard_test#a zero window never arms` |
| GR-4 | Per-region storage | Two regions | THE SYSTEM SHALL store the switch and window per region beside its rect and action | different cells need different policies | `F:gesture_tap_guard_test#the guard fields survive a JSON round trip` |

## ARM - when the lock starts

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-5 | Confirmed double tap | Guard-enabled region | WHEN a confirmed double tap lands in a guard-enabled region, THE SYSTEM SHALL arm exactly that region's rect | the reported misfire is local to the double-tapped area | `F:gesture_tap_guard_test#a confirmed double tap arms only its own region`; `D:0001` |
| GR-6 | Cancelled second press | Second press preempted | WHEN the double tap is cancelled, THE SYSTEM SHALL NOT arm the lock | a 10-minute lock must not start from a gesture that did not happen | `F:gesture_tap_guard_test#a confirmed double tap arms only its own region`; `D:0002` |

## BLOCK - what the armed window swallows

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-7 | Inside the rect | Armed region | WHILE the window runs, THE SYSTEM SHALL ignore a single tap inside the armed rect | this is the accidental toggle to prevent | `F:gesture_region_tap_guard_runtime_test#a single tap inside an armed region does not toggle the panel` |
| GR-8 | Outside the rect | Neighbouring region | THE SYSTEM SHALL NOT ignore a single tap outside the armed rect | the control bar must stay reachable elsewhere | `F:gesture_region_tap_guard_runtime_test#a single tap outside the armed region still toggles` |
| GR-9 | Double tap keeps working | Armed region | THE SYSTEM SHALL keep double-tap recognition and its action working while the lock runs | the lock targets single taps only | `F:gesture_region_tap_guard_runtime_test#a single tap inside an armed region does not toggle the panel` |
| GR-10 | Re-arm | Repeated double taps | WHEN a confirmed double tap lands again, THE SYSTEM SHALL restart the window | rapid stepping must keep extending the protection | `F:gesture_tap_guard_test#re-arming restarts the window` |
| GR-11 | Expiry | Window elapsed | WHEN the window ends, THE SYSTEM SHALL allow single taps again | the lock must be temporary | `F:gesture_tap_guard_test#a tap inside an armed region is blocked until the window ends` |

## LIFETIME - runtime only

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-12 | No persistence | App restart | THE SYSTEM SHALL keep the armed window in memory only | a stale lock after a restart would strand the panel | `D:0003`; `-:no persistence path exists by construction` |

## GUIDE - the advertised lock

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-13 | Guard shown | Guide double-tap page | WHEN a double-tap region has an active guard, THE SYSTEM SHALL show its window on the region | the user must see why a tap does nothing | `F:gesture_guide_tap_guard_label_test#a guard-enabled double-tap region shows its lock window` |
| GR-14 | No false note | Guard off | WHEN a double-tap region has no active guard, THE SYSTEM SHALL show no note | silence is the signal | `F:gesture_guide_tap_guard_label_test#a double-tap region without the guard shows no lock note` |

## COMPAT - old data and line edits

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-15 | Old blob | JSON without the fields | THE SYSTEM SHALL load it with the guard off and the default window | upgrades must not change behaviour | `F:gesture_tap_guard_test#old region JSON loads with the guard disabled` |
| GR-16 | Line drag | Split line moved | THE SYSTEM SHALL keep the guard on the cell that inherits the old region | the editor round-trip must not erase configuration | `F:gesture_tap_guard_test#moving a split line keeps the guard on the inherited cell` |

## DEVICE - checks that need a real phone

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-17 | Repeated double tap | Phone, guard on | WITH the guard on, repeated double taps in the region SHALL never flash the control bar; a tap elsewhere SHALL still toggle it | the reported annoyance is a device gesture-timing problem | `M:rapid double taps on a phone` |

## DEFAULT - shipped defaults and the one-time migration

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-18 | Seek defaults | Fresh install | THE SYSTEM SHALL ship every default double-tap seek region with the guard on and the default window | late second taps during rapid stepping are the reported case | `F:gesture_tap_guard_defaults_test#seek regions ship with the single-tap guard on`; `D:0004` |
| GR-19 | Old installs | Stored layout without the guard | WHEN a stored layout predates the guard, THE SYSTEM SHALL arm its seek regions once and persist the migration marker | old users must get the same default without repeating it forever | `F:gesture_tap_guard_migration_test#a legacy blob arms seek cells once and flips the marker`; `D:0004` |
| GR-20 | User choice wins | Marker set, guard off | WHEN the marker is set, THE SYSTEM SHALL NOT re-arm a seek region the user turned off | a default must never override an explicit choice | `F:gesture_tap_guard_migration_test#a user-disabled seek cell survives the next load`; `D:0004` |

## COPY - how the window is written

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-21 | Window copy | Sheet hint, editor badge, guide label | THE SYSTEM SHALL write the window with its units (`10 秒`), never as a clock-style `10:00` | a colon duration reads as a time of day, not a length | `F:format_duration_human_test#ten minutes reads as a duration, not a clock`; `F:gesture_region_settings_sheet_test#the guard hint writes the window with units, not a clock`; `D:0005` |
| GR-22 | Old window default | Already-migrated layout holding 600 s | WHEN the window marker is unset, THE SYSTEM SHALL correct armed seek cells still at the old ten-minute default to ten seconds once | the shipped default changed and stored blobs keep the old value | `F:gesture_tap_guard_migration_test#the old ten-minute default is corrected to the new one`; `D:0006` |

## SIDE-PAN - the side profiles' vertical-pan strip

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| GR-23 | Filled default | Fresh install, side profiles | THE SYSTEM SHALL ship the side pan across the full width with no `none` region | the inner strip was unused space the user could already reach | `F:gesture_side_pan_layout_test#right side: the inner strip belongs to brightness`; `F:gesture_side_pan_layout_test#left side: the inner strip belongs to volume`; `M:side pan strips`; `D:0007` |
| GR-24 | Old default | Stored side pan equal to the first release | WHEN the side-pan marker is unset, THE SYSTEM SHALL replace exactly the old default once and persist the marker, leaving a customised layout untouched | a changed default never reaches stored layouts | `F:gesture_side_pan_layout_test#the old right-side default is replaced by the current one`; `F:gesture_side_pan_layout_test#a custom pan layout survives`; `D:0007` |
| GR-25 | Markers reach the rows | Metadata rows pre-dating the migration markers | WHEN the metadata rows are the source of truth, THE SYSTEM SHALL persist a migration marker with the next state write so a later load never re-runs that migration | the normalized snapshot was adopted as the write baseline, so the marker rows never landed | `F:gesture_tap_guard_migration_test#metadata rows persist the migration markers on the next write`; `F:gesture_tap_guard_migration_test#a disabled seek guard survives the next metadata load`; `F:gesture_tap_guard_migration_test#a portable seed keeps the migration markers diff-eligible`; `F:gesture_tap_guard_migration_test#an old ten-minute window is corrected once through the rows path`; `D:0008` |
| GR-26 | A stale lock never outlives its config | The guard is disabled (or the profile/layout changes) while a region is armed | WHEN the guard-relevant layout changes, THE SYSTEM SHALL drop every armed single-tap lock, and SHALL keep them across an ordinary rebuild | the armed rect kept swallowing taps for a guard the user had turned off | `F:gesture_region_tap_guard_runtime_test#changing the guard configuration drops an armed window`; `F:gesture_region_tap_guard_runtime_test#an unchanged rebuild keeps the armed window`; `D:0009` |
