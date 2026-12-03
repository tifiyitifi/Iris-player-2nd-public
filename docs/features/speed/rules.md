# Speed - rule register

The normative cases. `spec.md` owns the requirement; this file owns the case
that holds it. `design.md` holds the mechanism behind a rule.

Columns:

- **Case** - the situation, in one line.
- **Evidence** - what the row has to show for the behaviour to be allowed.
- **Behaviour** - what the feature must do. Normative.
- **Why** - the reason this is a rule.
- **Coverage** - `;`-separated tokens in one cell:
  - `F:<file>#<test name>` - a literal test in `test/<file>.dart`; it must fail
    when the rule breaks. `scripts/check-speed-rules.ps1` resolves every token.
  - `F:<file>` - a file-level fallback for parameterised or generated tests.
  - `D:<nnnn>` - the governing decision record.
  - `M:<step>` - a human device check named in `testing.md`.
  - `-:<reason>` - deliberately not held by an executable test.

A rule that stops being true is **superseded**, not deleted.

## DIAL - the ring dial speed corner

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SPD-1 | Custom rate active | Corner tap at 1.5x | THE SYSTEM SHALL set the rate to 1.0 | preserving quick return to normal is the point of the control | `F:speed_dial_toggle_test#a non-1.0 regular rate toggles back to 1.0`; `D:0001` |
| SPD-2 | Remembered regular rate | Corner tap at 1.0x, memory 1.5x | THE SYSTEM SHALL restore 1.5x | same semantics as the desktop Z key | `F:speed_dial_toggle_test#at 1.0 the last custom regular rate is restored`; `D:0001` |
| SPD-3 | Fresh install | Corner tap at 1.0x, memory 1.0x, transient 2.0x | THE SYSTEM SHALL apply 2.0x | a phone has no X/C keys, so Z alone would leave a dead control | `F:speed_dial_toggle_test#with no custom regular rate the transient speed is the fallback`; `D:0001` |
| SPD-4 | No memory write | Any corner tap | THE SYSTEM SHALL NOT rewrite `rateBeforeReset` | a temporary fallback must not become the regular speed | `F:speed_live_commit_test#transient speed changes never rewrite rateBeforeReset`; `F:phone_ring_dial_scrubber_test#ring dial: corners, center, blocks, outer drag, axis`; `D:0001`; `D:0002` |
| SPD-5 | Tradeoff is documented | In-app known issues | THE SYSTEM SHALL list the fallback rule in the known-issues dialog | users need to know why the corner can use the long-press speed | `F:known_issues_dialogs_test#the dial speed toggle fallback is listed as a known issue`; `D:0001` |
| SPD-6 | Corner hint | Long press on the corner | THE SYSTEM SHALL describe the target rate, not the current one | the tap's effect must be predictable before it fires | `F:phone_ring_dial_scrubber_test#ring dial: corners, center, blocks, outer drag, axis`; `D:0001` |

## TRANSIENT - top-region temporary speed

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SPD-7 | Hold activation | Top long press | THE SYSTEM SHALL apply the remembered transient rate immediately | the temporary override must be audible at once | `F:speed_live_commit_test#transient speed changes never rewrite rateBeforeReset`; `D:0002` |
| SPD-8 | Live adjust | Finger moves during the hold | THE SYSTEM SHALL apply each selected rate to playback without persisting per frame | the label and the playback must agree, and per-frame storage writes jank | `F:speed_live_commit_test#finishing a transient hold restores the base rate without rewriting memory`; `D:0002` |
| SPD-9 | Hold release | Finger lifts | THE SYSTEM SHALL restore the pre-hold rate and persist the final transient rate once | temporary means temporary, but the chosen value is remembered | `F:speed_live_commit_test#finishing a transient hold restores the base rate without rewriting memory`; `D:0002` |
| SPD-10 | Memory isolation | Whole hold cycle | THE SYSTEM SHALL NOT write `rateBeforeReset` | transient speed is not a regular speed choice | `F:speed_live_commit_test#transient speed changes never rewrite rateBeforeReset`; `D:0002` |

## BARS - the two horizontal adjustment bars

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SPD-11 | Session start | Any dual-axis speed window | THE SYSTEM SHALL activate the tenths bar | horizontal 0.1 is the established muscle memory | `F:speed_gesture_math_test#the tenths bar is active by default and horizontal steps are 0.1`; `D:0003` |
| SPD-12 | Whole bar | Upward slide then right | THE SYSTEM SHALL select the whole bar and step by 1.0 per horizontal step | both bars are side-to-side controls | `F:speed_gesture_math_test#swiping up selects the whole bar and horizontal steps are 1.0`; `D:0003` |
| SPD-13 | Switch back | Downward slide | THE SYSTEM SHALL select the tenths bar without changing the rate | switching is selection, not adjustment | `F:speed_gesture_math_test#swiping down returns to the tenths bar without changing the rate`; `D:0003` |
| SPD-14 | Tenths carry | 1.9 then one right step | THE SYSTEM SHALL produce 2.0 | one linear index keeps the bars consistent | `F:speed_gesture_math_test#a tenths step carries into the whole bar`; `D:0003` |
| SPD-15 | Whole digit | 1.9 then one whole step | THE SYSTEM SHALL produce 2.9 | the whole bar edits the integer, not the linear value | `F:speed_gesture_math_test#a whole bar step preserves the tenths digit`; `D:0003` |
| SPD-16 | Bounds | Long slide in either direction | THE SYSTEM SHALL clamp to 0.1..10.0 | no invalid playback rate may be produced | `F:speed_gesture_math_test#rates are clamped to 0.1..10.0`; `D:0003` |
| SPD-17 | Single axis | `speed.gestureMode = singleAxis` | THE SYSTEM SHALL ignore vertical travel and keep horizontal 0.1 steps | the legacy option must keep working | `F:speed_gesture_math_test#single axis ignores vertical travel and stays on tenths`; `D:0003` |
| SPD-18 | Window reveal | Deliberate vertical switch in a transient hold | THE SYSTEM SHALL open the two-bar window | the user cannot discover the bars before seeing them | `F:speed_gesture_math_test#the transient window opens after a deliberate vertical switch`; `D:0003` |
| SPD-19 | Both windows | Top and bottom speed long presses | THE SYSTEM SHALL use the same two bars in both windows | one gesture model for one feature | `M:speed bars on a phone`; `F:dual_axis_speed_selector_test#the tenths bar is active by default`; `D:0003` |
| SPD-20 | Rendered bars | Dual-axis selector under test | THE SYSTEM SHALL render one whole bar above one tenths bar and highlight the active one | the switch must be visible | `F:dual_axis_speed_selector_test#two horizontal bars render with the whole bar active`; `D:0003` |

## ANCHOR - the real rate and the acting axis

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SPD-23 | Only the speed axis acts | A custom layout: horizontal pan = seek, vertical pan = speed | WHILE a dual-axis speed session is active, THE SYSTEM SHALL drive it from the pan axis assigned a speed action and SHALL NOT dispatch a non-speed action from the other axis | a custom layout must not turn the speed gesture into a seek/volume gesture | `F:dual_axis_pan_intent_test#a non-speed horizontal action never steals the speed axis`; `F:dual_axis_pan_intent_test#a non-speed vertical action never claims the session`; `D:0004` |
| SPD-24 | Off-grid anchor | A 0.25x preset, finger held still or row switched | WHILE no horizontal step has moved the session, THE SYSTEM SHALL keep the real anchor rate and SHALL NOT write a snapped stop | snapping on the first dead-zone frame changed the playback rate under the finger and rewrote the restore memory | `F:speed_offgrid_anchor_test#an off-grid anchor survives a dead-zone frame`; `F:speed_offgrid_anchor_test#the first real step lands on the grid`; `F:speed_offgrid_anchor_test#a row switch alone keeps the off-grid anchor`; `D:0004`; `D:0005` |
| SPD-25 | Transient owns its writer | A custom layout: transient hold on one axis, regular selector on the other | WHILE a transient speed hold is active, THE SYSTEM SHALL drive it only through `updateTransientSpeed` and SHALL NOT write `rateBeforeReset` | borrowing the regular writer made a temporary speed the persisted Z-key restore memory | `F:dual_axis_pan_intent_test#a transient session ignores the regular selector action`; `D:0005` |
| SPD-26 | Regular window owns its writer | A custom layout: regular window open, transient action on the other axis | WHILE the regular speed window is open, THE SYSTEM SHALL drive it only through `updatePlaybackRateFromSelector` and SHALL NOT write the transient rate | the user's chosen regular rate must persist after the window closes | `F:dual_axis_pan_intent_test#a regular session ignores the transient action`; `D:0005` |
| SPD-27 | Regular window switches bars | A custom layout with a non-speed vertical axis | WHILE the regular speed window is open in dual-axis mode, THE SYSTEM SHALL route a vertical pan through the speed session, never through a seek/volume action | the two-bar model must stay reachable in custom layouts | `-:hook-level window flag; on-device SPD-22 covers the rendered bars`; `D:0005` |
| SPD-28 | Classic keeps the anchor | A preset rate used by the classic gesture engine | WHILE no horizontal step has moved a classic long-press session, THE SYSTEM SHALL keep the live rate as its anchor | the classic engine is still used by desktop and legacy profiles | `F:speed_offgrid_anchor_test#an off-grid anchor survives a dead-zone frame`; `-:classic hook wiring`; `D:0005` |

## DEVICE - checks that need a real phone

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| SPD-21 | Dial corner | Ring dial visible | WHEN the rate is 1.5x, a corner tap goes to 1.0x, and the next tap returns to 1.5x | on-device confirmation of the Z-equivalent toggle | `M:dial corner toggle on a phone` |
| SPD-22 | Two bars | Speed window open | WHEN the finger slides up, the whole bar highlights; right slide changes whole; down returns to tenths | on-device confirmation of the new gesture | `M:speed bars on a phone` |
