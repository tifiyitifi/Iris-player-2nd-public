# 0030 - The control target splits into a UI target and a transport target

- Date: 2026-12-11
- Status: accepted
- Private history: working tree (2026-12-11)
- Superseded by: none

## Context

One predicate, `bgOwnsControls`, answered every "is 副音 the thing I am
controlling" question: the blue frame, the queue panel, shuffle, prev/next, the
slider's virtual-media marks, the keyboard target AND the play/pause routing.
It mixed two different permissions: the ability to ADDRESS the 副音 runtime
(operate its queue, show its panel, aim the slider) and the ability to make it
SOUND (start its transport).

That conflation blocked the projection slider (P5). Outside the 作用范围 the
pair hands everything back, so the user loses the queue buttons and the frame,
and a projection of "what 副音 would play here" could never be shown - the
whole point of the theoretical projection is that it is useful while parked.
But simply routing everything to 副音 out of range would let the play button
start an engine that the scope deliberately parked - the original "control bar
drives a dead engine" bug from the other direction.

## Decision

- Three predicates, one meaning each:
  - `bgPairInEffect` - the pair is on the air (unchanged: enabled, gate open,
    in scope, not exhausted, queue not ended). Its name is kept: a fake cut is
    not in it (`bgSuspendedByFakeCut`), so "audible" would over-promise.
  - `bgUiTarget` - the shared controls ADDRESS 副音: `bgAddressable` (enabled,
    gate open, not exhausted) AND the control target is the background. A
    scope miss or a queue end does NOT drop it.
  - `bgTransportTarget` - play/pause, step and save belong to 副音:
    `bgPairInEffect` AND the control target is the background. Exactly the old
    `bgOwnsControls`; the transport rule did not change.
- UI surfaces - blue frame, queue panel and dock, shuffle, repeat, prev/next,
  slider marks, the control-target routing rows and the OSD - follow
  `bgUiTarget`. Transport surfaces - `setActiveTransportFlag`,
  `resolveActivePlayer`, the executor's direct-play branch - follow
  `bgTransportTarget`.
- While the UI targets 副音 but the transport does not, the shared
  `MediaPlayer` view stays the foreground's: a parked engine's clock must not
  stand in for the playing video, and its play/seek must not reach the engine.
  P5 replaces the position/seek part of that view with the projection.
- The seek window is file-local to the engine's open file, so only sliders
  showing that engine apply it.
- The routing rows (menu, quick bar, Alt+;) are enabled by `bgAddressable`
  rather than "in effect": a parked pair must stay switchable back.
- The stopRestoreFg terminal state and a closed gate still hand everything
  back - `bgUiTarget` is not wider than the old rule in those two states.

## Consequences

- Outside 作用范围 the blue frame, the 副音 queue and shuffle stay usable,
  while play/pause and seek keep driving the video.
- GATE-4 ("ownership is a derived state ... otherwise hand them back") is
  superseded for the controls: the hand-back now applies to the transport and
  the picture only.
- `bgOwnsControls` no longer exists; every former consumer names which
  permission it needs.

## Rejected alternatives

- Keep one predicate and special-case the slider: the next consumer would
  repeat the same ambiguity.
- Include `bgExhausted` in `bgUiTarget`: the terminal run is parked for good
  and must keep handing the pair back until a row tap re-activates it.
- Rename `bgPairInEffect` to `bgAudible`: consumers still AND in the fake-cut
  suspension, so the name would claim a fact the getter does not hold.
- Rebase only play/pause onto the foreground while parked: a frame step or a
  progress save would still reach a silent engine.
