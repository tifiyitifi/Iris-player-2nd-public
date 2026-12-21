# Gesture regions - single-tap guard

## What the user sees

Region gestures split the player surface into double-tap regions (seek, play /
pause, tag strip, ...). On a phone, a rapid double tap can be misread as two
single taps when the second tap lands too late for the double-tap recogniser.
The single tap then toggles the control bar, which is exactly the flash the user
does not want while stepping through a video.

The region editor now offers, on every **double-tap** region, an opt-in guard:

- checkbox: "Ignore single taps after a double tap";
- an hours / minutes / seconds wheel, default 10 seconds;
- the window must be at least one second.

The window is always written with its units (`10 秒`, `1 小时 5 分`), never as
a clock-style `10:00`, in the sheet hint, the editor cell badge and the guide.

Seek regions (`seekForward` / `seekBackward`) ship with the guard already on in
the default layouts, and a stored layout from an older build is migrated once:
its seek cells are armed on the first load after the update. Anything the user
turns off afterwards stays off.

Once enabled, a **confirmed** double tap in that region makes the same
normalised rect swallow single taps for the configured window. Only that rect
is locked: taps elsewhere keep summoning / hiding the control bar. The lock is
runtime-only and re-arms on every confirmed double tap.

The gesture guide advertises the setting on the double-tap page: a guard-enabled
region shows a small note such as "Double tap: taps off for 10:00". A region
without the guard shows nothing.

The side profiles' vertical-pan strip follows the same default-plus-migration
policy, for a different reason: the first side default left the 40% strip
nearest the screen centre as a `none` dead zone. It now belongs to the nearest
function - brightness on the right profile (60%), volume on the left (60%) - so
a vertical swipe anywhere on the strip answers. A stored layout that still
equals the old default is migrated once; a customised one survives.

## Scope

In scope:

- per-region guard configuration in the full-screen region editor (both the
  settings dialog entry and the guide's pencil entry);
- runtime single-tap suppression in the region engine;
- the guide note;
- persistence of the configuration inside the existing layout JSON;
- the side profiles' vertical-pan default and its one-time migration.

Out of scope:

- the classic gesture engine (no regions to arm);
- a persisted countdown across app restarts;
- whole-screen suppression (see `decisions/0001`);
- any change to double-tap recognition or its action dispatch;
- the tap intent's `none` cells under the holding thumb (deliberate dead
  zones, see `decisions/0007`);
- the portrait / landscape `region` profiles and the one-handed panel geometry.

## Status

Status: **shipped** (v2.1.4).

## Code map

| Concern | Path |
| --- | --- |
| Region model + guard fields | `lib/models/store/gesture_region.dart` |
| Runtime window | `lib/models/store/gesture/tap_suppression_window.dart` |
| Runtime wiring | `lib/hooks/use_region_gesture.dart` |
| Default layouts (seek armed) | `lib/models/store/gesture/gesture_layouts_default.dart`, `gesture_layouts_left.dart`, `gesture_layouts_right.dart` |
| One-time migration | `lib/pages/player/overlays/gesture_region_editor/gesture_editor_models.dart` (`migrateTapGuardDefaults`, `migrateSidePanPartitions`), `lib/store/use_app_store.dart` (`_normalizeLoaded`) |
| Editor sheet | `lib/pages/player/overlays/gesture_region_editor/gesture_region_settings_sheet.dart` |
| Editor host | `lib/pages/player/overlays/gesture_region_editor/gesture_editor_view.dart` |
| Topology preservation | `lib/pages/player/overlays/gesture_region_editor/gesture_editor_models.dart` |
| Guide projection + note | `lib/features/phone/gesture_guide/controller/gesture_guide_presenter.dart`, `lib/features/phone/gesture_guide/view/gesture_guide_overlay.dart` |
| Strings | `lib/l10n/app_en.arb`, `lib/l10n/app_zh.arb` |
