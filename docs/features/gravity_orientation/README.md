# Gravity orientation

Status: **shipped** (v2.1.3).

IRIS can follow the device's gravity sensor instead of the system rotation lock.
With it on, turning the phone the "other" way still shows the picture upright:
both landscape directions (and both portrait directions) become reachable even
when the user has locked the system rotation.

This is **window orientation**, not picture rotation. The controls rotate with
the picture; the video content is not re-encoded or re-oriented.

This document says what the reader sees. `spec.md` says what must be true,
`design.md` says how it is built, `rules.md` names the cases that hold it.

## Scope

In scope:

- one persisted switch, app-wide, default ON;
- the switch in Settings -> Play, next to "Screen orientation";
- the same switch in the player's More -> picture adjustment panel;
- Android sensor modes: full sensor / sensor landscape / sensor portrait;
- the legacy behaviour is unchanged when the switch is OFF.

Out of scope:

- rotating only the video picture (that is picture adjustment, not orientation);
- accelerometer polling in Dart;
- Windows/Linux/macOS (windows are resized, not rotated);
- changing the video backend or the saved frame;
- per-video or per-route scoping (the switch is global).

## Version facts

| Fact | Value |
| --- | --- |
| Shipped in | v2.1.3 |
| Platforms | Android |
| Backends | both (orientation is not a backend concern) |
| State lifetime | persisted app setting |
| Settings namespace | `app.followGravityOrientation` (meta settings) |
| Drift schema | unchanged |

## Reading order

1. `spec.md` - requirements.
2. `design.md` - mechanism and invariants.
3. `rules.md` - the case register.
4. `recurrences.md` - what keeps coming back.
5. `testing.md` - how to prove it.
6. `decisions/` - why, and what was rejected.

## Code map

| Path | Role |
| --- | --- |
| `lib/features/gravity_orientation/domain/app_orientation_request.dart` | pure mapping from the user mode + switch to a request |
| `lib/features/gravity_orientation/services/app_orientation_applier.dart` | the only writer: Android channel or `SystemChrome` |
| `lib/hooks/ui/use_orientation.dart` | reads `runtimeOrientation` + the switch and applies them |
| `lib/models/store/app_state.dart` | `followGravityOrientation` (persisted, default true) |
| `lib/features/meta_settings/contributions/app_settings_contribution.dart` | the Settings row |
| `lib/features/video_transform/view/video_transform_panel.dart` | the More -> picture adjustment row |
| `android/app/src/main/kotlin/nini22p/iris/MainActivity.kt` | `iris/orientation` channel -> `ActivityInfo.SCREEN_ORIENTATION_*` |

## Neighbouring behaviours

- The existing "Screen orientation" setting still picks the axis: `device`,
  `landscape`, `portrait`. Gravity only decides whether that axis follows the
  sensor or the system lock.
- Picture adjustment ("画面调整") owns the session-scoped mirror/rotation; the
  gravity row is global and is deliberately outside its reset.
- Remember-last-orientation (`reuseLastOrientation`) still records the chosen
  axis; the gravity switch is independent of it.
