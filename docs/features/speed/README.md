# Speed

Status: **shipped** (v2.1.3).

Speed is the playback-rate control surfaced in three places: the desktop Z/X/C
keys, the phone long-press speed selectors (transient top region, regular bottom
region), and the one-handed ring dial's top-right speed corner.

This change separates the two phone speeds cleanly and replaces the phone's
dual-axis wheel with two stacked horizontal adjustment bars.

This document says what the reader sees. `spec.md` says what must be true,
`design.md` says how it is built, `rules.md` names the cases that hold it.

## Scope

In scope:

- the ring dial speed corner toggle target and its transient fallback;
- transient speed applying live while the finger moves, without touching the
  regular-speed restore memory;
- the phone dual-axis speed selector becoming two horizontal bars (whole and
  tenths), switched by vertical movement and adjusted by horizontal movement;
- both the transient (top region) and regular (bottom region) speed windows;
- the known-issues note explaining the dial toggle tradeoff.

Out of scope:

- the desktop Z/X/C key bindings themselves (unchanged);
- the playback-rate picker dialogs (`speed.rateMode`: wheel / slider / list);
- Drift schema changes;
- adding a new persisted setting.

## Version facts

| Fact | Value |
| --- | --- |
| Shipped in | v2.1.3 |
| Platforms | Android (phone speed gestures), Windows (Z/X/C reference) |
| Backends | both (rate is applied through `AppState.rate`) |
| State lifetime | `rate`, `rateBeforeReset`, `transientRate` are persisted; gesture bars are runtime-only |
| Settings namespace | unchanged (`speed.gestureMode` stays `singleAxis`/`dualAxis`) |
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
| `lib/features/speed/model/speed_dial_toggle.dart` | pure resolver for the dial corner's target |
| `lib/features/speed/model/speed_gesture_math.dart` | row enum + session state machine for the two bars |
| `lib/store/use_app_store.dart` | one memory writer (`applyRateChange`) plus no-memory setters |
| `lib/hooks/use_region_gesture.dart` | region-engine speed activation/update/restore |
| `lib/hooks/use_gesture.dart` | classic-engine long-press speed |
| `lib/pages/player/overlays/dual_axis_speed_selector.dart` | the two horizontal bars |
| `lib/pages/player/overlays/gesture_overlay.dart` | passes active row + row offset to the selector |
| `lib/features/phone/one_handed_scrubber/view/phone_ring_dial_scrubber.dart` | the speed corner |
| `lib/widgets/dialogs/show_known_issues_dialog.dart` | the documented tradeoff |
