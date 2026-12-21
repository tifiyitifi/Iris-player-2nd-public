# 0044 - The controls stay with the video when Sub Audio starts

- Date: 2026-12-17
- Status: accepted
- Private history: working tree (2026-12-17)
- Superseded by: none

## Context

`autoFocusControl` ("开启副音时先切换控制权") shipped defaulting ON: both
`BackgroundPlaybackState` and the meta `SettingDef` declared `true`, and
`enableWithQueue`/`openGate` retarget the shared controls to 副音 when it is on.
So merely starting Sub Audio moved the control bar, shortcuts and gestures onto
the secondary engine, and the video could not be controlled until the user
found the switch and turned it off. The user reported this as the wrong
default: starting Sub Audio is not an explicit request to hand over control.

## Decision

- The auto-focus preference defaults to OFF in both the runtime state
  (`@Default(false)`) and the meta `SettingDef` (`defaultValue: 'false'`).
- The preference itself stays: turning it on still hands the controls to 副音
  on start (and an explicit call-site `focusControl` override still wins).
- A stored `bg.autoFocusControl` AUX row keeps priority over the default. An
  install that deliberately turned the switch on keeps it; the new default
  only applies where no choice was saved.
- The "副音已接管控制权" one-time notice remains gated on the preference, so it
  appears only when the user asked for the hand-over.

## Consequences

- Starting 副音 now leaves the control target on the foreground by default;
  the pair still plays and the 副音 menu can retarget the controls on demand.
- Existing installs with a saved `true` behave as before until they turn the
  switch off; there is no silent rewrite of a user's saved choice.
- Tests that need the background control target now opt in explicitly
  (`focusControl: true` or `setAutoFocusControl(true)`), which makes the
  dependency visible instead of leaning on a default.

## Rejected alternatives

- Removing the preference and never retargeting on start: it would drop the
  deliberate opt-in hand-over that users asked for in the third round.
- A one-time reset of the stored AUX row: it would override an explicit user
  choice to fix a default.
- Changing only the `SettingDef` default: the runtime reads the state default
  when no AUX row exists, so the behaviour would not change.
